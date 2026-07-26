import AppKit
import CoreGraphics
import DisplayTuneCameraProtocol
import DisplayTuneColorProfiles
import DisplayTuneCore
import Foundation

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()

    DispatchQueue.main.async {
        manager.handleDisplayChange(displayID: display, flags: flags)
    }
}

private enum HardwareApplyScope: Equatable {
    case all
    case brightnessOnly
}

@MainActor
final class DisplayManager: ObservableObject {
    @Published private(set) var displays: [DisplayDevice] = []
    @Published var selectedDisplayID: CGDirectDisplayID = 0
    @Published var activeProfile: DisplayProfile = .default
    @Published var automationSettings: AutomationSettings
    @Published private(set) var statusMessage = "正在检测显示器…"
    @Published private(set) var isApplying = false
    @Published private(set) var isApplyingHardware = false
    @Published private(set) var ddcStatus: DDCConnectionStatus = .checking
    @Published private(set) var ddcMappingStatus: DDCMappingStatus = .checking
    @Published private(set) var ddcReadout: DDCReadout?
    @Published private(set) var macColorRecommendation: MacColorRecommendation?
    @Published private(set) var isGeneratingColorRecommendation = false
    @Published private(set) var availableColorProfiles: [ColorProfileDescriptor] = []
    @Published private(set) var activeColorProfile: ColorProfileDescriptor?
    @Published private(set) var colorProfileStatusMessage = "正在读取 ColorSync 配置…"
    @Published private(set) var rollbackSecondsRemaining: Int?
    @Published var visualMatchCalibration: VisualMatchCalibration = .neutral
    @Published var visualMatchPatch: VisualMatchPatch = .middleGray
    @Published private(set) var isVisualMatchActive = false
    @Published private(set) var visualMatchStatusMessage = "尚未开始视觉匹配"
    @Published var automaticVisualTuningPass: AutomaticVisualTuningPass = .coarse
    @Published var automaticVisualTuningSpeed = 1.0
    @Published private(set) var isAutomaticVisualTuning = false
    @Published private(set) var automaticVisualTuningStatusMessage =
        "开始后会同时平滑扫描 RGB、亮度与 Gamma"
    @Published private(set) var isTestingSoftwareColor = false
    @Published private(set) var virtualDisplayWarning: String?
    @Published private(set) var isCameraCalibrationSessionActive = false
    @Published private(set) var cameraCalibrationRollbackSecondsRemaining: Int?

    private let profileStore = ProfileStore()
    private let automationStore = AutomationStore()
    private let ddcController = DDCController.shared
    private let ddcWorkQueue = DispatchQueue(
        label: "DisplayTune.DDC.operations",
        qos: .userInitiated
    )
    private let displayTransferController = DisplayTransferController.shared
    private var hasRegisteredCallback = false
    private var knownDisplayIDs = Set<CGDirectDisplayID>()
    private var shouldSeedProfileFromDDC = false
    private var scheduleTimer: Timer?
    private var rollbackTimer: Timer?
    private var rollbackMode: DisplayModeDescriptor?
    private var rollbackDisplayID: CGDirectDisplayID?
    private var lastSchedulePhase: SchedulePhase?
    private var launchTask: Task<Void, Never>?
    private let visualMatchOverlay = VisualMatchOverlayController()
    private var visualMatchPreviousProfile: DisplayProfile?
    private var visualMatchProfileBackup: Data?
    private var visualMatchProfileURL: URL?
    private var visualMatchProfileKind: ColorProfileDescriptor.Kind?
    private var automaticVisualTuningTimer: Timer?
    private var automaticVisualTuningStartedAt: Date?
    private var automaticVisualTuningAnchor: VisualMatchCalibration = .neutral
    private var automaticVisualTuningRunningPass: AutomaticVisualTuningPass?
    private var terminationObserver: NSObjectProtocol?
    private var cameraCalibrationPreviousProfile: DisplayProfile?
    private var cameraCalibrationProfileBackup: Data?
    private var cameraCalibrationProfileURL: URL?
    private var cameraCalibrationProfileKind: ColorProfileDescriptor.Kind?
    private var cameraCalibrationRollbackTimer: Timer?
    private var cameraCalibrationDisplayID: CGDirectDisplayID?
    private var cameraCalibrationDisplayProfileKey: String?
    private var cameraCalibrationPreviousHardwareBrightness: Double?

    init() {
        automationSettings = automationStore.load()
        refreshDisplays()
        registerForDisplayChanges()
        startScheduleTimer()
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                if self?.isVisualMatchActive == true {
                    self?.cancelVisualMatchSession()
                }
                if self?.cameraCalibrationRollbackSecondsRemaining != nil {
                    self?.rollbackCameraCalibration()
                } else if self?.isCameraCalibrationSessionActive == true {
                    self?.cancelCameraCalibrationSession()
                }
            }
        }
        launchTask = Task { @MainActor [weak self] in
            await self?.runLaunchSequence()
        }
    }

    deinit {
        launchTask?.cancel()
        scheduleTimer?.invalidate()
        rollbackTimer?.invalidate()
        automaticVisualTuningTimer?.invalidate()
        cameraCalibrationRollbackTimer?.invalidate()
        ddcController.invalidateAll()
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
        }
        Task { @MainActor [visualMatchOverlay] in
            visualMatchOverlay.close()
        }
        if hasRegisteredCallback {
            CGDisplayRemoveReconfigurationCallback(
                displayReconfigurationCallback,
                Unmanaged.passUnretained(self).toOpaque()
            )
        }
    }

    var selectedDisplay: DisplayDevice? {
        displays.first(where: { $0.id == selectedDisplayID })
    }

    var selectedModes: [DisplayModeDescriptor] {
        selectedDisplay?.modes ?? []
    }

    var hasDDCSupport: Bool {
        ddcStatus == .supported
    }

    var hasBuiltInReferenceDisplay: Bool {
        builtInReferenceDisplayID != nil
    }

    var builtInReferenceDisplayID: CGDirectDisplayID? {
        NSScreen.screens.compactMap { screen -> CGDirectDisplayID? in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else {
                return nil
            }
            let id = CGDirectDisplayID(number.uint32Value)
            return CGDisplayIsBuiltin(id) != 0 ? id : nil
        }.first
    }

    var cameraCalibrationColorTarget: VisualMatchColorTarget {
        switch activeProfile.colorGamutTarget {
        case .displayP3: return .appleDisplayP3
        case .sRGB: return .sRGB
        case .native: return .panelAccurate
        }
    }

    var canWriteDDC: Bool {
        hasDDCSupport &&
            ddcMappingStatus.isWriteSafe &&
            !(ddcReadout?.capabilities.isEmpty ?? true)
    }

    var ddcCapabilities: DDCCapabilities {
        ddcReadout?.capabilities ?? DDCCapabilities()
    }

    func canWriteDDCFeature(_ feature: DDCFeature) -> Bool {
        canWriteDDC && ddcCapabilities.supports(feature)
    }

    var selectedTuningPolicy: MonitorTuningPolicy? {
        selectedDisplay.map(MonitorTuningPolicy.policy)
    }

    var selectedColorProfileID: String {
        if let activeColorProfile {
            return activeColorProfile.id
        }
        return ColorProfileManager.selectionID(
            mode: activeProfile.colorProfileMode,
            customProfilePath: activeProfile.customColorProfilePath
        )
    }

    var selectedDisplayLUTSummary: String {
        guard let display = selectedDisplay else { return "无显示器 LUT" }
        let capacity = CGDisplayGammaTableCapacity(display.id)
        return capacity > 0
            ? "GPU LUT \(capacity) 点 · 写后回读验证已开启"
            : "该显示链路未暴露 GPU LUT"
    }

    var hasPendingResolutionChange: Bool {
        rollbackSecondsRemaining != nil
    }

    func selectDisplay(_ id: CGDirectDisplayID) {
        guard id != selectedDisplayID else { return }
        if cameraCalibrationRollbackSecondsRemaining != nil {
            rollbackCameraCalibration()
        } else if isCameraCalibrationSessionActive {
            cancelCameraCalibrationSession()
        }
        if isVisualMatchActive {
            cancelVisualMatchSession()
        }
        selectedDisplayID = id
        ddcStatus = .checking
        ddcMappingStatus = .checking
        ddcReadout = nil
        macColorRecommendation = nil
        loadProfileForSelection()
        refreshColorProfiles()
        probeDDC()
    }

    func refreshDisplays() {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success else {
            statusMessage = "无法读取显示器列表"
            return
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &ids, &displayCount) == .success else {
            statusMessage = "无法读取显示器列表"
            return
        }

        let activeIDs = Array(ids.prefix(Int(displayCount)))
        let allDisplays = activeIDs.map { id in
            makeDisplayDevice(id, isBuiltIn: CGDisplayIsBuiltin(id) != 0)
        }

        let externalDisplays = allDisplays.filter { !$0.isBuiltIn }
        let physicalExternalDisplays = externalDisplays.filter { !$0.isVirtualDisplay }
        let virtualDisplays = externalDisplays.filter(\.isVirtualDisplay)
        if !physicalExternalDisplays.isEmpty {
            displays = physicalExternalDisplays
            virtualDisplayWarning = nil
        } else {
            let builtInDisplays = allDisplays.filter { $0.isBuiltIn && !$0.isVirtualDisplay }
            displays = builtInDisplays
            virtualDisplayWarning = virtualDisplays.isEmpty
                ? nil
                : "只检测到虚拟显示器（unkn/virt）。外接显示器的 EDID 和物理显示链路当前不可用。"
        }
        ddcController.invalidateDisconnectedDisplays(activeDisplayIDs: Set(displays.map(\.id)))
        for display in displays {
            _ = displayTransferController.captureBaseline(for: display.id)
        }

        let availableIDs = Set(displays.map(\.id))
        var didCancelDisconnectedCameraCalibration = false
        if isVisualMatchActive, !availableIDs.contains(selectedDisplayID) {
            restoreVisualMatchProfileBackup()
            finishVisualMatchSession()
            visualMatchStatusMessage = "目标显示器已断开，视觉匹配已取消"
        }
        if
            let cameraDisplayID = cameraCalibrationDisplayID,
            !availableIDs.contains(cameraDisplayID),
            isCameraCalibrationSessionActive
                || cameraCalibrationRollbackSecondsRemaining != nil
        {
            restoreCameraCalibrationBackup()
            if
                let previous = cameraCalibrationPreviousProfile,
                let profileKey = cameraCalibrationDisplayProfileKey
            {
                profileStore.save(previous, for: profileKey)
            }
            finishCameraCalibrationSession()
            didCancelDisconnectedCameraCalibration = true
        }
        if !availableIDs.contains(selectedDisplayID) {
            selectedDisplayID =
                displays.first(where: \.isTargetMonitor)?.id ??
                displays.first?.id ??
                0
            loadProfileForSelection()
            refreshColorProfiles()
            probeDDC()
        }

        knownDisplayIDs = Set(activeIDs)
        if let selectedDisplay {
            refreshColorProfiles()
            statusMessage = didCancelDisconnectedCameraCalibration
                ? "相机校准目标已断开，ICC 备份和每屏配置已恢复"
                : "已连接 \(selectedDisplay.name) · \(selectedDisplay.characteristics.displayClass.title)"
        } else {
            statusMessage = virtualDisplayWarning ?? "未发现外接显示器"
            ddcStatus = .unsupported
            ddcMappingStatus = .unavailable("没有可匹配的外接显示器。")
            ddcReadout = nil
        }
    }

    func chooseRecommendedMode() {
        guard let display = selectedDisplay else { return }
        activeProfile.preferredMode = ModeSelection.recommendedMode(
            from: display.modes,
            current: display.currentMode,
            characteristics: display.characteristics,
            preferredLogicalResolution: display.strategy.preferredLogicalResolution
        )
        statusMessage = activeProfile.preferredMode.map {
            "推荐：\($0.resolutionLabel) · \($0.refreshRateLabel) · \(display.characteristics.displayClass.title)"
        } ?? "没有找到合适的模式"
    }

    func applyMacRecommendedConfiguration() {
        guard let display = selectedDisplay else { return }

        chooseRecommendedMode()
        let policy = MonitorTuningPolicy.policy(for: display)
        activeProfile.colorPreset = .standard
        activeProfile.softwareBrightness = 1
        activeProfile.colorTemperature = 6500
        activeProfile.hardwareBrightness = policy.recommendedBrightness(
            for: currentSchedulePhase()
        )
        activeProfile.applyHardwareControls = canWriteDDC
        selectBestMacColorProfile()

        applyAll(hardwareScope: .brightnessOnly)
        let canUseHardwareBrightness = canWriteDDCFeature(.brightness)
        let profileLabel: String
        switch configuredProfileKind {
        case .measured:
            profileLabel = "实测 ICC"
        case .appleDisplayP3:
            profileLabel = "Apple Display P3"
        case .sRGBTarget:
            profileLabel = "sRGB 视觉目标"
        case .macMatched:
            profileLabel = "面板准确 Mac Match"
        case .calibrated:
            profileLabel = "自定义校准 ICC"
        case .factory, .sRGB, .none:
            profileLabel = "显示器 ICC"
        }
        statusMessage = canUseHardwareBrightness
            ? "Mac 推荐配置已应用：\(profileLabel)、D65 与安全背光"
            : "Mac 推荐色彩已应用：\(profileLabel) 与 D65"
    }

    func applyAutomaticMacColorRecommendation() {
        guard let display = selectedDisplay else { return }

        let displayID = display.id
        let controller = ddcController
        isGeneratingColorRecommendation = true
        ddcStatus = .checking
        ddcMappingStatus = .checking
        statusMessage = "正在读取显示器并生成 Mac 色彩建议…"

        ddcWorkQueue.async { [weak self] in
            guard let self else { return }
            let readout = controller.readAll(displayID: displayID)
            let mappingStatus = controller.mappingStatus(for: displayID)

            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectedDisplayID == displayID else { return }
                self.isGeneratingColorRecommendation = false
                self.ddcReadout = readout
                self.ddcMappingStatus = mappingStatus
                self.ddcStatus = readout?.isSupported == true ? .supported : .unsupported
                self.applyAutomaticMacColorRecommendation(
                    to: display,
                    readout: readout,
                    mappingStatus: mappingStatus
                )
            }
        }
    }

    func selectColorProfile(_ selectionID: String) {
        guard
            let display = selectedDisplay,
            let descriptor = availableColorProfiles.first(where: { $0.id == selectionID })
        else {
            return
        }

        activeProfile.colorProfileMode = descriptor.mode
        activeProfile.customColorProfilePath = descriptor.mode == .custom
            ? descriptor.url?.path
            : nil
        switch descriptor.kind {
        case .appleDisplayP3:
            activeProfile.colorGamutTarget = .displayP3
        case .sRGBTarget, .sRGB:
            activeProfile.colorGamutTarget = .sRGB
        case .macMatched, .measured, .factory, .calibrated:
            activeProfile.colorGamutTarget = .native
        }

        let result = applyColorProfile(activeProfile, to: display)
        if result.success {
            _ = applySoftwareColor(to: display.id, profile: activeProfile)
        }
        persistProfile()
        statusMessage = result.success
            ? result.message
            : "ICC 应用失败：\(result.message)"
    }

    func selectColorGamutTarget(_ target: ColorGamutTarget) {
        guard let display = selectedDisplay else { return }
        if isVisualMatchActive {
            cancelVisualMatchSession()
        }

        do {
            let descriptor: ColorProfileDescriptor
            switch target {
            case .native:
                descriptor = try ColorProfileManager.ensureMacMatchedProfile(
                    displayID: display.id,
                    displayName: display.name
                )
            case .sRGB:
                descriptor = try ColorProfileManager.ensureSRGBTargetProfile(
                    displayName: display.name
                )
            case .displayP3:
                descriptor = try ColorProfileManager.ensureAppleDisplayP3Profile(
                    displayName: display.name
                )
            }

            activeProfile.colorGamutTarget = target
            activeProfile.colorProfileMode = descriptor.mode
            activeProfile.customColorProfilePath = descriptor.url?.path
            let result = applyColorProfile(activeProfile, to: display)
            _ = applySoftwareColor(to: display.id, profile: activeProfile)
            persistProfile()
            statusMessage = result.success
                ? "色域目标已切换到 \(target.title)"
                : "色域目标切换失败：\(result.message)"
        } catch {
            if target == .native {
                activeProfile.colorGamutTarget = .native
                activeProfile.colorProfileMode = .displayDefault
                activeProfile.customColorProfilePath = nil
                let result = applyColorProfile(activeProfile, to: display)
                persistProfile()
                statusMessage = result.success
                    ? "无法生成 Mac Match，已使用显示器原厂 ICC"
                    : "原生色域目标应用失败：\(error.localizedDescription)"
            } else {
                statusMessage = "\(target.title) 目标创建失败：\(error.localizedDescription)"
            }
        }
    }

    func applyPreset(_ preset: ColorPreset) {
        activeProfile.colorPreset = preset
        activeProfile.softwareBrightness = usesHardwareBacklightControls ? 1 : preset.brightness
        activeProfile.colorTemperature = preset.temperature

        switch preset {
        case .standard:
            activeProfile.hardwareBrightness = 0.68
        case .night:
            activeProfile.hardwareBrightness = 0.32
        case .design:
            activeProfile.hardwareBrightness = 0.50
        }

        _ = applySoftwareColor()
        applyHardwareControls(brightnessOnly: true)
        persistProfile()
    }

    func startVisualMatchSession() {
        guard let display = selectedDisplay, !display.isBuiltIn else {
            visualMatchStatusMessage = "请选择外接显示器"
            return
        }
        guard !isVisualMatchActive else { return }

        do {
            let descriptor: ColorProfileDescriptor
            switch activeProfile.colorGamutTarget {
            case .displayP3:
                descriptor = try ColorProfileManager.ensureAppleDisplayP3Profile(
                    displayName: display.name
                )
            case .sRGB:
                descriptor = try ColorProfileManager.ensureSRGBTargetProfile(
                    displayName: display.name
                )
            case .native:
                descriptor = try ColorProfileManager.ensureMacMatchedProfile(
                    displayID: display.id,
                    displayName: display.name
                )
            }
            guard let profileURL = descriptor.url else {
                visualMatchStatusMessage = "无法创建视觉匹配 ICC"
                return
            }

            visualMatchPreviousProfile = activeProfile
            visualMatchProfileBackup = try Data(contentsOf: profileURL)
            visualMatchProfileURL = profileURL
            visualMatchProfileKind = descriptor.kind
            try ColorProfileManager.resetVisualCalibration(for: descriptor)

            activeProfile.colorProfileMode = .custom
            activeProfile.customColorProfilePath = profileURL.path
            activeProfile.softwareBrightness = 1
            activeProfile.colorTemperature = 6500
            activeProfile.colorPreset = .standard

            let result = applyColorProfile(activeProfile, to: display)
            guard result.success else {
                restoreVisualMatchProfileBackup()
                if let previous = visualMatchPreviousProfile {
                    activeProfile = previous
                    _ = applyColorProfile(previous, to: display)
                    _ = applySoftwareColor(to: display.id, profile: previous)
                }
                finishVisualMatchSession()
                visualMatchStatusMessage = "无法加载视觉匹配基准：\(result.message)"
                return
            }

            displayTransferController.invalidate(displayID: display.id)
            _ = displayTransferController.captureBaseline(
                for: display.id,
                force: true
            )
            let overlayColorTarget: VisualMatchColorTarget
            switch descriptor.kind {
            case .appleDisplayP3:
                overlayColorTarget = .appleDisplayP3
            case .sRGBTarget:
                overlayColorTarget = .sRGB
            default:
                overlayColorTarget = .panelAccurate
            }
            guard let presentationMode = visualMatchOverlay.show(
                externalDisplayID: display.id,
                displayName: display.name,
                colorTarget: overlayColorTarget
            ) else {
                restoreVisualMatchProfileBackup()
                if let previous = visualMatchPreviousProfile {
                    activeProfile = previous
                    _ = applyColorProfile(previous, to: display)
                    _ = applySoftwareColor(to: display.id, profile: previous)
                }
                finishVisualMatchSession()
                visualMatchStatusMessage = "无法在目标显示器上创建比较色块"
                return
            }

            visualMatchCalibration = .neutral
            visualMatchPatch = .middleGray
            visualMatchOverlay.selectPatch(.middleGray)
            automaticVisualTuningPass = .coarse
            automaticVisualTuningStatusMessage =
                "先用粗调自动扫描；看到合适效果时立即停止"
            isVisualMatchActive = true
            let targetTitle = activeProfile.colorGamutTarget.title
            switch presentationMode {
            case .macBuiltInReference:
                visualMatchStatusMessage =
                    "已加载 \(targetTitle) 目标；先匹配 Mac 内建屏高光白，再检查灰阶"
            case .externalReferenceRequired:
                visualMatchStatusMessage =
                    "已加载 \(targetTitle) 目标；请用旁边的已校准显示器作为参考"
            }
        } catch {
            restoreVisualMatchProfileBackup()
            if let display = selectedDisplay,
               let previous = visualMatchPreviousProfile
            {
                activeProfile = previous
                _ = applyColorProfile(previous, to: display)
                _ = applySoftwareColor(to: display.id, profile: previous)
            }
            finishVisualMatchSession()
            visualMatchStatusMessage = "视觉匹配启动失败：\(error.localizedDescription)"
        }
    }

    func previewVisualMatch() {
        guard isVisualMatchActive, let display = selectedDisplay else { return }
        if isAutomaticVisualTuning {
            stopAutomaticVisualTuning(advancePass: false)
        }
        let success = displayTransferController.applyVisualCalibration(
            to: display.id,
            calibration: visualMatchCalibration
        )
        visualMatchStatusMessage = success
            ? "正在实时预览；高光偏色用 RGB，明暗层次用 Gamma"
            : "系统拒绝了实时 LUT 预览"
    }

    func startAutomaticVisualTuning() {
        guard
            isVisualMatchActive,
            !isAutomaticVisualTuning,
            selectedDisplay != nil
        else {
            return
        }

        automaticVisualTuningTimer?.invalidate()
        automaticVisualTuningAnchor = visualMatchCalibration
        automaticVisualTuningStartedAt = Date()
        automaticVisualTuningRunningPass = automaticVisualTuningPass
        isAutomaticVisualTuning = true
        automaticVisualTuningStatusMessage =
            "\(automaticVisualTuningPass.title)运行中：看到合适颜色时点击“停在当前效果”"
        visualMatchStatusMessage =
            "自动寻色正在同时扫描 RGB、亮度和 Gamma；不会写入 DDC"

        let timer = Timer(
            timeInterval: 0.10,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateAutomaticVisualTuning()
            }
        }
        automaticVisualTuningTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        updateAutomaticVisualTuning()
    }

    func stopAutomaticVisualTuning(advancePass: Bool = true) {
        guard isAutomaticVisualTuning else { return }
        let completedPass = automaticVisualTuningRunningPass
            ?? automaticVisualTuningPass
        invalidateAutomaticVisualTuning()
        if advancePass {
            automaticVisualTuningPass = completedPass.next
        }

        automaticVisualTuningStatusMessage = String(
            format: "已停在当前效果：R %.3f · G %.3f · B %.3f · 亮度 %.3f · Gamma %.3f",
            visualMatchCalibration.red,
            visualMatchCalibration.green,
            visualMatchCalibration.blue,
            visualMatchCalibration.luminance,
            visualMatchCalibration.gamma
        )
        visualMatchStatusMessage =
            advancePass && completedPass != .fine
                ? "当前参数已冻结；可保存，或用更小范围继续自动微调"
                : "当前参数已冻结；确认合适后保存到 ICC"
    }

    func resetVisualMatchCalibration() {
        if isAutomaticVisualTuning {
            stopAutomaticVisualTuning(advancePass: false)
        }
        visualMatchCalibration = .neutral
        automaticVisualTuningPass = .coarse
        automaticVisualTuningStatusMessage =
            "已恢复中性参数，可重新开始粗调自动寻色"
        previewVisualMatch()
    }

    func previewSoftwareColor() {
        guard let display = selectedDisplay else { return }
        let success = applySoftwareColor(to: display.id, profile: activeProfile)
        statusMessage = success
            ? "外接屏 LUT 实时预览已写入并回读"
            : "外接屏 LUT 写入或回读失败"
    }

    func runSoftwareColorDiagnostic() {
        guard
            !isTestingSoftwareColor,
            !isVisualMatchActive,
            let display = selectedDisplay
        else {
            return
        }
        isTestingSoftwareColor = true
        statusMessage = "色彩通道测试：屏幕应明显偏红约 2 秒"
        let diagnostic = VisualMatchCalibration(
            red: 1.4,
            green: 0.75,
            blue: 0.55,
            luminance: 0.9,
            gamma: 1
        )
        let success = displayTransferController.applyVisualCalibration(
            to: display.id,
            calibration: diagnostic
        )
        guard success else {
            isTestingSoftwareColor = false
            statusMessage = "色彩通道测试写入或回读失败"
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            _ = self.applySoftwareColor(to: display.id, profile: self.activeProfile)
            self.isTestingSoftwareColor = false
            self.statusMessage = "色彩通道测试完成，已恢复当前设置"
        }
    }

    func selectVisualMatchPatch(_ patch: VisualMatchPatch) {
        visualMatchPatch = patch
        visualMatchOverlay.selectPatch(patch)
    }

    func saveVisualMatchSession() {
        guard
            isVisualMatchActive,
            let display = selectedDisplay,
            let targetKind = visualMatchProfileKind
        else {
            return
        }
        if isAutomaticVisualTuning {
            stopAutomaticVisualTuning()
        }
        do {
            let descriptor = try ColorProfileManager.saveVisualCalibration(
                visualMatchCalibration,
                displayID: display.id,
                displayName: display.name,
                targetKind: targetKind
            )
            activeProfile.colorProfileMode = .custom
            activeProfile.customColorProfilePath = descriptor.url?.path
            activeProfile.softwareBrightness = 1
            activeProfile.colorTemperature = 6500
            let result = applyColorProfile(activeProfile, to: display)
            guard result.success else {
                throw CocoaError(.fileWriteUnknown)
            }
            _ = applySoftwareColor(to: display.id, profile: activeProfile)
            persistProfile()
            finishVisualMatchSession()
            switch descriptor.kind {
            case .appleDisplayP3:
                visualMatchStatusMessage = "视觉校正曲线已写入 Apple Display P3 ICC"
                statusMessage = "Apple Display P3 已保存视觉白点、RGB 与 Gamma 校正"
            case .sRGBTarget:
                visualMatchStatusMessage = "视觉校正曲线已写入 sRGB 目标 ICC"
                statusMessage = "sRGB 目标已保存视觉白点、RGB 与 Gamma 校正"
            default:
                visualMatchStatusMessage = "视觉校正曲线已写入面板准确 Mac Match ICC"
                statusMessage = "Mac Match ICC 已保存视觉白点、RGB 与 Gamma 校正"
            }
        } catch {
            visualMatchStatusMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    func cancelVisualMatchSession() {
        guard isVisualMatchActive, let display = selectedDisplay else {
            visualMatchOverlay.close()
            return
        }
        restoreVisualMatchProfileBackup()
        if let previous = visualMatchPreviousProfile {
            activeProfile = previous
            _ = applyColorProfile(previous, to: display)
            _ = applySoftwareColor(to: display.id, profile: previous)
        } else {
            _ = displayTransferController.restoreBaseline(for: display.id)
        }
        finishVisualMatchSession()
        visualMatchStatusMessage = "已取消并恢复开始前的 ICC 与 LUT"
    }

    @discardableResult
    func beginCameraCalibrationSession() -> Bool {
        guard
            let display = selectedDisplay,
            !display.isBuiltIn,
            !isVisualMatchActive,
            !isCameraCalibrationSessionActive
        else {
            statusMessage = "当前无法开始 iPhone 摄像头匹配"
            return false
        }
        if cameraCalibrationRollbackSecondsRemaining != nil {
            rollbackCameraCalibration()
        }

        do {
            let descriptor = try cameraCalibrationDescriptor(for: display)
            guard let profileURL = descriptor.url else {
                statusMessage = "无法创建相机匹配 ICC"
                return false
            }
            cameraCalibrationPreviousProfile = activeProfile
            cameraCalibrationProfileBackup = try Data(contentsOf: profileURL)
            cameraCalibrationProfileURL = profileURL
            cameraCalibrationProfileKind = descriptor.kind
            cameraCalibrationDisplayID = display.id
            cameraCalibrationDisplayProfileKey = display.profileKey
            cameraCalibrationPreviousHardwareBrightness =
                ddcReadout?.brightness?.percentage
            try ColorProfileManager.resetVisualCalibration(for: descriptor)

            activeProfile.colorProfileMode = .custom
            activeProfile.customColorProfilePath = profileURL.path
            activeProfile.softwareBrightness = 1
            activeProfile.colorTemperature = 6500
            activeProfile.colorPreset = .standard
            let result = applyColorProfile(activeProfile, to: display)
            guard result.success else {
                restoreCameraCalibrationBackup()
                finishCameraCalibrationSession()
                statusMessage = "无法加载相机校准基准：\(result.message)"
                return false
            }
            _ = applySoftwareColor(to: display.id, profile: activeProfile)
            isCameraCalibrationSessionActive = true
            statusMessage = "相机校准基准已加载，尚未修改硬件参数"
            return true
        } catch {
            restoreCameraCalibrationBackup()
            finishCameraCalibrationSession()
            statusMessage = "相机校准准备失败：\(error.localizedDescription)"
            return false
        }
    }

    func previewCameraCalibration(
        _ solution: CameraCalibrationSolution
    ) {
        guard
            isCameraCalibrationSessionActive,
            let displayID = cameraCalibrationDisplayID,
            let display = displays.first(where: { $0.id == displayID })
        else {
            return
        }
        let visual = VisualMatchCalibration(
            camera: solution.visualCalibration
        )
        let success = displayTransferController.applyVisualCalibration(
            to: display.id,
            calibration: visual
        )
        statusMessage = success
            ? "正在预览相机白点与灰阶；多色矩阵会在保存 ICC 后生效"
            : "系统拒绝相机校准 LUT 预览"
    }

    func saveCameraCalibration(
        _ solution: CameraCalibrationSolution,
        applyHardwareBrightness: Bool
    ) {
        guard
            isCameraCalibrationSessionActive,
            let displayID = cameraCalibrationDisplayID,
            let display = displays.first(where: { $0.id == displayID }),
            let targetKind = cameraCalibrationProfileKind
        else {
            return
        }
        do {
            let descriptor = try ColorProfileManager.saveCameraCalibration(
                solution,
                displayID: display.id,
                displayName: display.name,
                targetKind: targetKind
            )
            activeProfile.colorProfileMode = .custom
            activeProfile.customColorProfilePath = descriptor.url?.path
            activeProfile.softwareBrightness = 1
            activeProfile.colorTemperature = 6500
            let result = applyColorProfile(activeProfile, to: display)
            guard result.success else {
                throw CocoaError(.fileWriteUnknown)
            }
            _ = applySoftwareColor(to: display.id, profile: activeProfile)

            if
                applyHardwareBrightness,
                canWriteDDCFeature(.brightness)
            {
                let policy = MonitorTuningPolicy.policy(for: display)
                activeProfile.hardwareBrightness = min(
                    max(
                        activeProfile.hardwareBrightness
                            * solution.luminanceRatio,
                        policy.automaticBrightnessRange.lowerBound
                    ),
                    policy.automaticBrightnessRange.upperBound
                )
                activeProfile.applyHardwareControls = true
                applyHardwareControls(
                    for: display.id,
                    profile: activeProfile,
                    features: [.brightness]
                )
            }
            persistProfile()
            isCameraCalibrationSessionActive = false
            startCameraCalibrationRollback()
            statusMessage =
                "iPhone 相机矩阵、白点与灰阶已应用；请在倒计时结束前确认保留"
        } catch {
            restoreCameraCalibrationBackup()
            if let previous = cameraCalibrationPreviousProfile {
                activeProfile = previous
                _ = applyColorProfile(previous, to: display)
                _ = applySoftwareColor(to: display.id, profile: previous)
            }
            finishCameraCalibrationSession()
            statusMessage = "相机校准保存失败：\(error.localizedDescription)"
        }
    }

    func keepCameraCalibration() {
        guard cameraCalibrationRollbackSecondsRemaining != nil else { return }
        cameraCalibrationRollbackTimer?.invalidate()
        cameraCalibrationRollbackTimer = nil
        cameraCalibrationRollbackSecondsRemaining = nil
        cameraCalibrationPreviousProfile = nil
        cameraCalibrationProfileBackup = nil
        cameraCalibrationProfileURL = nil
        cameraCalibrationProfileKind = nil
        cameraCalibrationDisplayID = nil
        cameraCalibrationDisplayProfileKey = nil
        cameraCalibrationPreviousHardwareBrightness = nil
        statusMessage = "已保留 iPhone 摄像头匹配结果"
    }

    func rollbackCameraCalibration() {
        guard
            let displayID = cameraCalibrationDisplayID,
            let display = displays.first(where: { $0.id == displayID })
        else {
            restoreCameraCalibrationBackup()
            if
                let previous = cameraCalibrationPreviousProfile,
                let profileKey = cameraCalibrationDisplayProfileKey
            {
                profileStore.save(previous, for: profileKey)
            }
            finishCameraCalibrationSession()
            return
        }
        cameraCalibrationRollbackTimer?.invalidate()
        restoreCameraCalibrationBackup()
        if let previous = cameraCalibrationPreviousProfile {
            activeProfile = previous
            _ = applyColorProfile(previous, to: display)
            _ = applySoftwareColor(to: display.id, profile: previous)
            profileStore.save(previous, for: display.profileKey)
            if canWriteDDCFeature(.brightness) {
                var hardwareRestoreProfile = previous
                hardwareRestoreProfile.hardwareBrightness =
                    cameraCalibrationPreviousHardwareBrightness
                    ?? previous.hardwareBrightness
                hardwareRestoreProfile.applyHardwareControls = true
                applyHardwareControls(
                    for: display.id,
                    profile: hardwareRestoreProfile,
                    features: [.brightness]
                )
            }
        }
        finishCameraCalibrationSession()
        statusMessage = "已回滚 iPhone 摄像头匹配 ICC、LUT 与亮度配置"
    }

    func cancelCameraCalibrationSession() {
        guard
            isCameraCalibrationSessionActive
                || cameraCalibrationRollbackSecondsRemaining != nil
        else {
            return
        }
        rollbackCameraCalibration()
    }

    func installAndApplyMeasuredProfile(from sourceURL: URL) {
        guard let display = selectedDisplay else { return }
        do {
            let descriptor = try ColorProfileManager.installMeasuredProfile(
                from: sourceURL,
                displayName: display.name
            )
            activeProfile.colorProfileMode = .custom
            activeProfile.customColorProfilePath = descriptor.url?.path
            activeProfile.colorGamutTarget = .native
            activeProfile.softwareBrightness = 1
            activeProfile.colorTemperature = 6500
            activeProfile.colorPreset = .standard
            let result = applyColorProfile(activeProfile, to: display)
            guard result.success else {
                statusMessage = "测量 ICC 已安装，但 ColorSync 应用失败"
                return
            }
            _ = applySoftwareColor(to: display.id, profile: activeProfile)
            persistProfile()
            statusMessage = "校色仪实测 ICC 已安装并应用"
        } catch {
            statusMessage = "测量 ICC 安装失败：\(error.localizedDescription)"
        }
    }

    func persistProfile() {
        guard let display = selectedDisplay else { return }
        profileStore.save(activeProfile, for: display.profileKey)
    }

    func applyAll() {
        applyAll(hardwareScope: .all)
    }

    private func applyAll(hardwareScope: HardwareApplyScope) {
        Task { @MainActor [weak self] in
            await self?.performApplyAll(hardwareScope: hardwareScope)
        }
    }

    @discardableResult
    func applySoftwareColor() -> Bool {
        guard let display = selectedDisplay else { return false }
        let success = applySoftwareColor(to: display.id, profile: activeProfile)
        if success {
            persistProfile()
            statusMessage = "软件亮度与色温已更新"
        } else {
            statusMessage = "系统拒绝了色彩调整"
        }
        return success
    }

    func restoreSystemColor() {
        guard let display = selectedDisplay else { return }
        activeProfile.softwareBrightness = 1
        activeProfile.colorTemperature = 6500
        activeProfile.colorPreset = .standard
        activeProfile.colorProfileMode = .displayDefault
        activeProfile.customColorProfilePath = nil
        activeProfile.colorGamutTarget = .native
        let result = applyColorProfile(activeProfile, to: display)
        _ = applySoftwareColor(to: display.id, profile: activeProfile)
        persistProfile()
        statusMessage = result.success
            ? "已恢复原厂 ICC 和 ColorSync 校准曲线"
            : "恢复 ICC 失败：\(result.message)"
    }

    func setAutoApply(_ enabled: Bool) {
        activeProfile.autoApply = enabled
        persistProfile()
        statusMessage = enabled ? "自动恢复已开启" : "自动恢复已关闭"
    }

    func setScheduleEnabled(_ enabled: Bool) {
        automationSettings.scheduleEnabled = enabled
        automationStore.save(automationSettings)
        lastSchedulePhase = nil
        statusMessage = enabled ? "日夜定时已开启" : "日夜定时已关闭"
        if enabled {
            evaluateSchedule(force: true)
        }
    }

    func setDayStartHour(_ hour: Int) {
        automationSettings.dayStartMinutes = min(max(hour, 0), 23) * 60
        automationStore.save(automationSettings)
        lastSchedulePhase = nil
        evaluateSchedule(force: true)
    }

    func setNightStartHour(_ hour: Int) {
        automationSettings.nightStartMinutes = min(max(hour, 0), 23) * 60
        automationStore.save(automationSettings)
        lastSchedulePhase = nil
        evaluateSchedule(force: true)
    }

    func probeDDC(adoptCurrentValues: Bool = false) {
        guard let display = selectedDisplay else {
            ddcStatus = .unsupported
            ddcMappingStatus = .unavailable("没有可匹配的外接显示器。")
            ddcReadout = nil
            return
        }
        guard ddcController.isRuntimeAvailable else {
            ddcStatus = .failed("当前系统没有可用的 DDC 运行时")
            ddcMappingStatus = .unavailable("当前系统没有可用的 DDC 运行时。")
            ddcReadout = nil
            return
        }

        let displayID = display.id
        let shouldAdopt = adoptCurrentValues || shouldSeedProfileFromDDC
        let controller = ddcController
        ddcStatus = .checking
        ddcMappingStatus = .checking

        ddcWorkQueue.async { [weak self] in
            guard let self else { return }
            let readout = controller.readAll(displayID: displayID)
            let mappingStatus = controller.mappingStatus(for: displayID)

            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectedDisplayID == displayID else { return }
                self.ddcReadout = readout
                self.ddcMappingStatus = mappingStatus

                guard let readout, readout.isSupported else {
                    self.ddcStatus = .unsupported
                    self.statusMessage = mappingStatus.isWriteSafe
                        ? "\(display.name) 未响应 DDC/CI"
                        : mappingStatus.detail
                    return
                }

                self.ddcStatus = .supported
                if shouldAdopt {
                    if let value = readout.brightness {
                        self.activeProfile.hardwareBrightness = value.percentage
                    }
                    if let value = readout.contrast {
                        self.activeProfile.hardwareContrast = value.percentage
                    }
                    if let value = readout.redGain {
                        self.activeProfile.redGain = value.percentage
                    }
                    if let value = readout.greenGain {
                        self.activeProfile.greenGain = value.percentage
                    }
                    if let value = readout.blueGain {
                        self.activeProfile.blueGain = value.percentage
                    }
                    self.persistProfile()
                    self.shouldSeedProfileFromDDC = false
                }

                self.statusMessage =
                    "DDC/CI 已连接：\(readout.capabilities.summary)"
            }
        }
    }

    func applyHardwareControls(brightnessOnly: Bool) {
        applyHardwareControls(
            features: brightnessOnly
                ? [.brightness]
                : Set(DDCFeature.allCases)
        )
    }

    func applyHardwareControls(features: Set<DDCFeature>) {
        guard let display = selectedDisplay else { return }
        applyHardwareControls(
            for: display.id,
            profile: activeProfile,
            features: features
        )
    }

    func confirmResolutionChange() {
        guard hasPendingResolutionChange else { return }
        clearResolutionRollback()
        persistProfile()
        statusMessage = "已保留新的分辨率"
    }

    func rollbackResolutionChange() {
        guard
            let mode = rollbackMode,
            let displayID = rollbackDisplayID
        else {
            clearResolutionRollback()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let success = await self.apply(mode: mode, to: displayID)
            if success {
                if let display = self.displays.first(where: { $0.id == displayID }) {
                    self.activeProfile.preferredMode = mode
                    self.profileStore.save(self.activeProfile, for: display.profileKey)
                }
                self.statusMessage = "已恢复原分辨率"
            } else {
                self.statusMessage = "原分辨率恢复失败"
            }
            self.clearResolutionRollback()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.refreshDisplays()
            }
        }
    }

    func handleDisplayChange(
        displayID: CGDirectDisplayID,
        flags: CGDisplayChangeSummaryFlags
    ) {
        ddcController.invalidateAll()
        displayTransferController.invalidateAll()
        let wasKnown = knownDisplayIDs.contains(displayID)
        refreshDisplays()

        guard flags.contains(.addFlag) || !wasKnown else { return }
        guard
            let addedDisplay = displays.first(where: { $0.id == displayID }),
            let profile = profileStore.load(for: addedDisplay.profileKey),
            profile.autoApply
        else {
            return
        }

        selectedDisplayID = displayID
        loadProfileForSelection()
        activeProfile = mergedProfileWithCurrentSchedule(profile)
        statusMessage = "检测到 \(addedDisplay.name)，即将恢复配置…"

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self?.applyAll()
        }
    }

    private func registerForDisplayChanges() {
        let result = CGDisplayRegisterReconfigurationCallback(
            displayReconfigurationCallback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        hasRegisteredCallback = result == .success
    }

    private func loadProfileForSelection() {
        guard let display = selectedDisplay else {
            activeProfile = .default
            return
        }

        if let stored = profileStore.load(for: display.profileKey) {
            activeProfile = stored
            if
                activeProfile.colorProfileMode == .custom,
                activeProfile.customColorProfilePath == nil
            {
                activeProfile.colorProfileMode = .displayDefault
            }
            if
                activeProfile.colorGamutTarget == .native,
                activeProfile.customColorProfilePath?.contains(
                    "DisplayTune Apple Display P3 -"
                ) == true
            {
                activeProfile.colorGamutTarget = .displayP3
            } else if activeProfile.colorProfileMode == .sRGB {
                activeProfile.colorGamutTarget = .sRGB
            }
            shouldSeedProfileFromDDC = false
        } else {
            activeProfile = DisplayProfile(
                preferredMode: display.currentMode,
                softwareBrightness: 1,
                colorTemperature: 6500,
                autoApply: false,
                colorPreset: .standard,
                colorGamutTarget: display.strategy.defaultGamutTarget
            )
            shouldSeedProfileFromDDC = true
        }
    }

    private func runLaunchSequence() async {
        guard selectedDisplay != nil else { return }

        if
            let display = selectedDisplay,
            let profile = profileStore.load(for: display.profileKey),
            profile.autoApply
        {
            activeProfile = mergedProfileWithCurrentSchedule(profile)
            statusMessage = "正在恢复 \(display.name) 的已保存配置…"
            await performApplyAll(hardwareScope: .all)
            return
        }

        if automationSettings.scheduleEnabled {
            evaluateSchedule(force: true)
        }
    }

    private func startScheduleTimer() {
        scheduleTimer?.invalidate()
        scheduleTimer = Timer.scheduledTimer(
            withTimeInterval: 30,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateSchedule(force: false)
            }
        }
    }

    private func evaluateSchedule(force: Bool) {
        guard automationSettings.scheduleEnabled, selectedDisplay != nil else {
            return
        }

        let phase = currentSchedulePhase()
        guard force || phase != lastSchedulePhase else { return }
        lastSchedulePhase = phase

        applySchedule(phase: phase)
        _ = applySoftwareColor()
        applyHardwareControls(brightnessOnly: true)
        persistProfile()
        statusMessage = phase == .day ? "已切换到日间模式" : "已切换到夜间模式"
    }

    private func currentSchedulePhase() -> SchedulePhase {
        let components = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return ScheduleEvaluator.phase(
            minuteOfDay: minuteOfDay,
            dayStartMinutes: automationSettings.dayStartMinutes,
            nightStartMinutes: automationSettings.nightStartMinutes
        )
    }

    private func restoreVisualMatchProfileBackup() {
        guard let data = visualMatchProfileBackup, let url = visualMatchProfileURL else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    private func finishVisualMatchSession() {
        invalidateAutomaticVisualTuning()
        visualMatchOverlay.close()
        isVisualMatchActive = false
        visualMatchPreviousProfile = nil
        visualMatchProfileBackup = nil
        visualMatchProfileURL = nil
        visualMatchProfileKind = nil
    }

    private func updateAutomaticVisualTuning() {
        guard
            isAutomaticVisualTuning,
            isVisualMatchActive,
            let display = selectedDisplay,
            let startedAt = automaticVisualTuningStartedAt,
            let pass = automaticVisualTuningRunningPass
        else {
            invalidateAutomaticVisualTuning()
            return
        }

        let speed = min(max(automaticVisualTuningSpeed, 0.25), 2)
        let elapsed = Date().timeIntervalSince(startedAt) * speed
        visualMatchCalibration = AutomaticVisualTuningEngine.calibration(
            around: automaticVisualTuningAnchor,
            elapsed: elapsed,
            pass: pass
        )
        let success = displayTransferController.applyVisualCalibration(
            to: display.id,
            calibration: visualMatchCalibration
        )
        guard success else {
            invalidateAutomaticVisualTuning()
            automaticVisualTuningStatusMessage =
                "自动寻色已停止：系统拒绝了 LUT 写入或回读"
            visualMatchStatusMessage = "自动寻色 LUT 写入失败，当前参数未保存"
            return
        }
    }

    private func invalidateAutomaticVisualTuning() {
        automaticVisualTuningTimer?.invalidate()
        automaticVisualTuningTimer = nil
        automaticVisualTuningStartedAt = nil
        automaticVisualTuningRunningPass = nil
        isAutomaticVisualTuning = false
    }

    private func applySchedule(phase: SchedulePhase) {
        let preset: ColorPreset = phase == .day ? .standard : .night
        activeProfile.colorPreset = preset
        activeProfile.colorTemperature = preset.temperature
        activeProfile.softwareBrightness = usesHardwareBacklightControls ? 1 : preset.brightness
        if let policy = selectedTuningPolicy {
            activeProfile.hardwareBrightness = policy.recommendedBrightness(for: phase)
        }
    }

    private func mergedProfileWithCurrentSchedule(
        _ profile: DisplayProfile
    ) -> DisplayProfile {
        guard automationSettings.scheduleEnabled else { return profile }
        var merged = profile
        let phase = currentSchedulePhase()
        let preset: ColorPreset = phase == .day ? .standard : .night
        merged.colorPreset = preset
        merged.colorTemperature = preset.temperature
        merged.softwareBrightness = (merged.applyHardwareControls || hasDDCSupport) ? 1 : preset.brightness
        if let policy = selectedTuningPolicy {
            merged.hardwareBrightness = policy.recommendedBrightness(for: phase)
        }
        lastSchedulePhase = phase
        return merged
    }

    private func startResolutionRollback(
        previousMode: DisplayModeDescriptor,
        displayID: CGDirectDisplayID
    ) {
        rollbackTimer?.invalidate()
        rollbackMode = previousMode
        rollbackDisplayID = displayID
        rollbackSecondsRemaining = 15

        rollbackTimer = Timer.scheduledTimer(
            withTimeInterval: 1,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let remaining = self.rollbackSecondsRemaining else {
                    return
                }
                if remaining <= 1 {
                    self.rollbackResolutionChange()
                } else {
                    self.rollbackSecondsRemaining = remaining - 1
                }
            }
        }
    }

    private func clearResolutionRollback() {
        rollbackTimer?.invalidate()
        rollbackTimer = nil
        rollbackMode = nil
        rollbackDisplayID = nil
        rollbackSecondsRemaining = nil
    }

    private func refreshColorProfiles() {
        guard let display = selectedDisplay else {
            availableColorProfiles = []
            activeColorProfile = nil
            colorProfileStatusMessage = "没有可读取的显示器 ICC"
            return
        }

        let profiles = ColorProfileManager.availableProfiles(
            displayID: display.id,
            displayName: display.name,
            includeAppleDisplayP3Target: true
        )
        let activeURL = ColorProfileManager.currentProfileURL(displayID: display.id)
        availableColorProfiles = profiles

        if let activeURL {
            activeColorProfile = profiles.first(where: {
                $0.url?.standardizedFileURL.path == activeURL.standardizedFileURL.path
            }) ?? ColorProfileDescriptor(
                id: "active:\(activeURL.standardizedFileURL.path)",
                title: ColorProfileManager.profileDescription(at: activeURL)
                    ?? activeURL.deletingPathExtension().lastPathComponent,
                detail: activeURL.path,
                url: activeURL,
                mode: .custom,
                kind: .calibrated
            )
            colorProfileStatusMessage = "ColorSync 当前使用：\(activeColorProfile?.title ?? activeURL.lastPathComponent)"
        } else {
            activeColorProfile = nil
            colorProfileStatusMessage = "ColorSync 没有返回当前 ICC"
        }
    }

    private func cameraCalibrationDescriptor(
        for display: DisplayDevice
    ) throws -> ColorProfileDescriptor {
        switch activeProfile.colorGamutTarget {
        case .displayP3:
            return try ColorProfileManager.ensureAppleDisplayP3Profile(
                displayName: display.name
            )
        case .sRGB:
            return try ColorProfileManager.ensureSRGBTargetProfile(
                displayName: display.name
            )
        case .native:
            return try ColorProfileManager.ensureMacMatchedProfile(
                displayID: display.id,
                displayName: display.name
            )
        }
    }

    private func restoreCameraCalibrationBackup() {
        guard
            let url = cameraCalibrationProfileURL,
            let data = cameraCalibrationProfileBackup
        else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    private func startCameraCalibrationRollback() {
        cameraCalibrationRollbackTimer?.invalidate()
        cameraCalibrationRollbackSecondsRemaining = 20
        cameraCalibrationRollbackTimer = Timer.scheduledTimer(
            withTimeInterval: 1,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard
                    let self,
                    let remaining = self.cameraCalibrationRollbackSecondsRemaining
                else {
                    return
                }
                if remaining <= 1 {
                    self.rollbackCameraCalibration()
                } else {
                    self.cameraCalibrationRollbackSecondsRemaining = remaining - 1
                }
            }
        }
    }

    private func finishCameraCalibrationSession() {
        cameraCalibrationRollbackTimer?.invalidate()
        cameraCalibrationRollbackTimer = nil
        cameraCalibrationRollbackSecondsRemaining = nil
        isCameraCalibrationSessionActive = false
        cameraCalibrationPreviousProfile = nil
        cameraCalibrationProfileBackup = nil
        cameraCalibrationProfileURL = nil
        cameraCalibrationProfileKind = nil
        cameraCalibrationDisplayID = nil
        cameraCalibrationDisplayProfileKey = nil
        cameraCalibrationPreviousHardwareBrightness = nil
    }

    private func selectBestMacColorProfile() {
        let preferred: ColorProfileDescriptor?
        switch activeProfile.colorGamutTarget {
        case .displayP3:
            preferred = availableColorProfiles.first(where: {
                $0.kind == .appleDisplayP3 && $0.url != nil
            }) ?? availableColorProfiles.first(where: {
                $0.kind == .macMatched && $0.url != nil
            })
        case .sRGB:
            preferred = availableColorProfiles.first(where: {
                $0.kind == .sRGBTarget && $0.url != nil
            }) ?? availableColorProfiles.first(where: {
                $0.kind == .sRGB
            })
        case .native:
            preferred = availableColorProfiles.first(where: {
                $0.kind == .measured && $0.url != nil
            }) ?? availableColorProfiles.first(where: {
                $0.kind == .macMatched && $0.url != nil
            }) ?? availableColorProfiles.first(where: {
                $0.kind == .factory
            })
        }

        activeProfile.colorProfileMode = preferred?.mode ?? .displayDefault
        activeProfile.customColorProfilePath = preferred?.mode == .custom
            ? preferred?.url?.path
            : nil
    }

    private var configuredProfileKind: ColorProfileDescriptor.Kind? {
        let configuredID = ColorProfileManager.selectionID(
            mode: activeProfile.colorProfileMode,
            customProfilePath: activeProfile.customColorProfilePath
        )
        return availableColorProfiles.first(where: {
            $0.id == configuredID
        })?.kind
    }

    @discardableResult
    private func applyColorProfile(
        _ profile: DisplayProfile,
        to display: DisplayDevice
    ) -> ColorProfileApplyResult {
        let result = ColorProfileManager.apply(
            profile.colorProfileMode,
            customProfilePath: profile.customColorProfilePath,
            to: display.id
        )

        if result.success {
            // ColorSync restore affects the hardware LUT. Discard all previously
            // captured baselines and capture the newly loaded profile curve.
            displayTransferController.invalidateAll()
            _ = displayTransferController.captureBaseline(
                for: display.id,
                force: true
            )
        }
        refreshColorProfiles()
        colorProfileStatusMessage = result.message
        return result
    }

    private func applyAutomaticMacColorRecommendation(
        to display: DisplayDevice,
        readout: DDCReadout?,
        mappingStatus: DDCMappingStatus
    ) {
        let policy = MonitorTuningPolicy.policy(for: display)
        let phase = currentSchedulePhase()
        let canUseHardware =
            mappingStatus.isWriteSafe &&
            readout?.capabilities.supports(.brightness) == true
        let recommendedBrightness = policy.recommendedBrightness(for: phase)

        activeProfile.colorPreset = .standard
        activeProfile.colorTemperature = 6500
        activeProfile.softwareBrightness = 1
        selectBestMacColorProfile()
        activeProfile.applyHardwareControls = canUseHardware

        if canUseHardware {
            activeProfile.hardwareBrightness = recommendedBrightness
        }
        if let contrast = readout?.contrast {
            activeProfile.hardwareContrast = contrast.percentage
        }
        if let redGain = readout?.redGain {
            activeProfile.redGain = redGain.percentage
        }
        if let greenGain = readout?.greenGain {
            activeProfile.greenGain = greenGain.percentage
        }
        if let blueGain = readout?.blueGain {
            activeProfile.blueGain = blueGain.percentage
        }

        let colorProfileResult = applyColorProfile(activeProfile, to: display)
        _ = applySoftwareColor(to: display.id, profile: activeProfile)
        profileStore.save(activeProfile, for: display.profileKey)

        let selectedProfileLabel: String
        switch activeColorProfile?.kind {
        case .appleDisplayP3:
            selectedProfileLabel = "Apple Display P3 视觉目标已加载"
        case .sRGBTarget:
            selectedProfileLabel = "sRGB 视觉目标已加载"
        case .macMatched:
            selectedProfileLabel = "面板准确 Mac Match ICC 已加载"
        case .measured:
            selectedProfileLabel = "校色仪实测 ICC 已加载"
        case .calibrated:
            selectedProfileLabel = "自定义校准 ICC 已加载"
        case .sRGB:
            selectedProfileLabel = "系统 sRGB ICC 已加载"
        case .factory, .none:
            selectedProfileLabel = "原厂 ICC 已加载"
        }
        var detailParts = [
            colorProfileResult.success ? selectedProfileLabel : "ICC 回读失败",
            "D65 6500K"
        ]
        if canUseHardware {
            let brightnessPercent = Int((recommendedBrightness * 100).rounded())
            detailParts.append("硬件背光 \(brightnessPercent)%")
        } else {
            detailParts.append("仅应用软件色彩")
        }

        if let contrast = readout?.contrast {
            detailParts.append("保留对比度 \(Int((contrast.percentage * 100).rounded()))%")
        } else {
            detailParts.append("不改对比度")
        }

        let gains = [
            readout?.redGain?.percentage,
            readout?.greenGain?.percentage,
            readout?.blueGain?.percentage
        ].compactMap { $0 }
        if gains.count == 3, let minimum = gains.min(), let maximum = gains.max() {
            detailParts.append(
                maximum - minimum > 0.05
                    ? "检测到 RGB 差异，未自动校正"
                    : "保留当前 RGB Gain"
            )
        } else {
            detailParts.append("不改 RGB Gain")
        }

        macColorRecommendation = MacColorRecommendation(
            title: canUseHardware ? "Mac 色彩建议已应用" : "Mac 软件色彩建议已应用",
            detail: detailParts.joined(separator: " · "),
            policyTitle: policy.title,
            hardwareBrightness: canUseHardware ? recommendedBrightness : nil,
            preservesContrastAndGains: true
        )

        if canUseHardware {
            applyHardwareControls(
                for: display.id,
                profile: activeProfile,
                features: [.brightness]
            )
        }

        statusMessage = canUseHardware
            ? "\(policy.title)：已应用 D65 与安全背光"
            : activeColorProfile?.kind == .measured
                ? "已应用校色仪实测 ICC；DDC 写入未启用"
                : activeColorProfile?.kind == .appleDisplayP3
                    ? "已应用 Apple Display P3 视觉目标；DDC 写入未启用"
                    : activeColorProfile?.kind == .sRGBTarget
                        ? "已应用 sRGB 视觉目标；DDC 写入未启用"
                        : "已应用面板准确 Mac Match ICC 和 D65；DDC 写入未启用"
    }

    private func performApplyAll(hardwareScope: HardwareApplyScope) async {
        guard let display = selectedDisplay else {
            statusMessage = "没有可配置的显示器"
            return
        }

        let displayID = display.id
        let profile = activeProfile
        let previousMode = display.currentMode

        isApplying = true
        defer { isApplying = false }

        var messages: [String] = []

        if let preferred = profile.preferredMode {
            let modeWillChange = !modesAreEquivalent(previousMode, preferred)
            if await apply(mode: preferred, to: displayID) {
                messages.append("分辨率已应用")
                if modeWillChange, let previousMode {
                    startResolutionRollback(
                        previousMode: previousMode,
                        displayID: displayID
                    )
                }
            } else {
                messages.append("分辨率应用失败")
            }
        }

        let colorProfileResult = applyColorProfile(profile, to: display)
        if colorProfileResult.success {
            switch profile.colorProfileMode {
            case .displayDefault:
                messages.append("原厂 ICC 已加载")
            case .custom:
                messages.append("校准 ICC 已加载")
            case .sRGB:
                messages.append("sRGB 已启用")
            }
        } else {
            messages.append("ICC 配置失败")
        }

        if applySoftwareColor(to: displayID, profile: profile) {
            messages.append("色温已应用")
        }

        profileStore.save(profile, for: display.profileKey)
        statusMessage = messages.joined(separator: " · ")
        applyHardwareControls(
            for: displayID,
            profile: profile,
            features: hardwareScope == .brightnessOnly
                ? [.brightness]
                : Set(DDCFeature.allCases)
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshDisplays()
        }
    }

    private func applySoftwareColor(
        to displayID: CGDirectDisplayID,
        profile: DisplayProfile
    ) -> Bool {
        let brightness = min(max(profile.softwareBrightness, 0.2), 1.0)
        let rgb = ColorTemperature.rgbMultipliers(
            kelvin: profile.colorTemperature
        )

        return displayTransferController.apply(
            to: displayID,
            brightness: brightness,
            redMultiplier: rgb.red,
            greenMultiplier: rgb.green,
            blueMultiplier: rgb.blue
        )
    }

    private func applyHardwareControls(
        for displayID: CGDirectDisplayID,
        profile: DisplayProfile,
        features: Set<DDCFeature>
    ) {
        guard profile.applyHardwareControls else {
            return
        }

        let policy = displays
            .first(where: { $0.id == displayID })
            .map(MonitorTuningPolicy.policy)
        let commandDelay = policy?.ddcCommandDelayMicroseconds ?? 55_000
        let capabilities = ddcReadout?.capabilities ?? DDCCapabilities()
        let request = DDCWriteRequest(
            brightness: features.contains(.brightness) &&
                capabilities.supports(.brightness)
                ? profile.hardwareBrightness
                : nil,
            contrast: features.contains(.contrast) &&
                capabilities.supports(.contrast)
                ? profile.hardwareContrast
                : nil,
            redGain: features.contains(.redGain) &&
                capabilities.supports(.redGain)
                ? profile.redGain
                : nil,
            greenGain: features.contains(.greenGain) &&
                capabilities.supports(.greenGain)
                ? profile.greenGain
                : nil,
            blueGain: features.contains(.blueGain) &&
                capabilities.supports(.blueGain)
                ? profile.blueGain
                : nil
        )
        let expectedCount = [
            request.brightness,
            request.contrast,
            request.redGain,
            request.greenGain,
            request.blueGain
        ].compactMap { $0 }.count
        guard expectedCount > 0 else {
            return
        }
        let controller = ddcController
        isApplyingHardware = true

        ddcWorkQueue.async { [weak self] in
            guard let self else { return }
            let successCount = controller.write(
                request,
                displayID: displayID,
                commandDelayMicroseconds: commandDelay
            )
            let mappingStatus = controller.mappingStatus(for: displayID)

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isApplyingHardware = false
                guard self.selectedDisplayID == displayID else { return }
                self.ddcMappingStatus = mappingStatus

                if successCount > 0 {
                    self.ddcStatus = .supported
                    self.statusMessage = successCount == expectedCount
                        ? "DDC/CI 硬件参数已写入"
                        : "DDC/CI 已写入 \(successCount)/\(expectedCount) 项"
                    self.persistProfile()
                    self.probeDDC()
                } else {
                    if mappingStatus.isWriteSafe {
                        self.ddcStatus = .failed("DDC/CI 写入失败")
                        self.statusMessage = "硬件参数写入失败，请检查显示器 DDC/CI"
                    } else {
                        self.ddcStatus = .unsupported
                        self.statusMessage = mappingStatus.detail
                    }
                }
            }
        }
    }

    private var usesHardwareBacklightControls: Bool {
        (activeProfile.applyHardwareControls || hasDDCSupport) &&
            ddcCapabilities.supports(.brightness)
    }

    private func apply(
        mode preferred: DisplayModeDescriptor,
        to displayID: CGDirectDisplayID
    ) async -> Bool {
        guard
            let allModes = CGDisplayCopyAllDisplayModes(
                displayID,
                [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
            ) as? [CGDisplayMode]
        else {
            return false
        }

        let descriptors = allModes.map(descriptor)
        guard
            let matched = ModeSelection.matching(preferred, in: descriptors),
            let index = descriptors.firstIndex(of: matched)
        else {
            return false
        }

        let cgMode = allModes[index]
        let didApply = await Self.runWithTimeout(seconds: 10, fallback: false) {
            await Task.detached(priority: .userInitiated) {
                Self.applyModeSynchronously(cgMode, to: displayID)
            }.value
        }

        guard didApply else { return false }
        return await verifyActiveMode(preferred, for: displayID)
    }

    private func verifyActiveMode(
        _ preferred: DisplayModeDescriptor,
        for displayID: CGDirectDisplayID
    ) async -> Bool {
        for _ in 0..<16 {
            if let currentMode = CGDisplayCopyDisplayMode(displayID).map(descriptor) {
                if modesAreEquivalent(currentMode, preferred) ||
                    currentMode.ioDisplayModeID == preferred.ioDisplayModeID
                {
                    return true
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    nonisolated private static func applyModeSynchronously(
        _ mode: CGDisplayMode,
        to displayID: CGDirectDisplayID
    ) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            return false
        }

        let configureResult = CGConfigureDisplayWithDisplayMode(
            config,
            displayID,
            mode,
            nil
        )
        guard configureResult == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }

        return CGCompleteDisplayConfiguration(config, .forSession) == .success
    }

    nonisolated private static func runWithTimeout<T: Sendable>(
        seconds: Double,
        fallback: T,
        operation: @escaping @Sendable () async -> T
    ) async -> T {
        await withTaskGroup(of: T.self) { group in
            group.addTask {
                await operation()
            }
            group.addTask {
                let duration = UInt64(max(seconds, 0) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: duration)
                return fallback
            }

            let result = await group.next() ?? fallback
            group.cancelAll()
            return result
        }
    }

    private func modesAreEquivalent(
        _ lhs: DisplayModeDescriptor?,
        _ rhs: DisplayModeDescriptor
    ) -> Bool {
        guard let lhs else { return false }
        return lhs.width == rhs.width &&
            lhs.height == rhs.height &&
            lhs.pixelWidth == rhs.pixelWidth &&
            lhs.pixelHeight == rhs.pixelHeight &&
            abs(lhs.refreshRate - rhs.refreshRate) < 0.1
    }

    private func makeDisplayDevice(
        _ id: CGDirectDisplayID,
        isBuiltIn: Bool
    ) -> DisplayDevice {
        let name = NSScreen.screens.first(where: {
            ($0.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber)?.uint32Value == id
        })?.localizedName ?? "显示器 \(id)"

        let modes =
            (CGDisplayCopyAllDisplayModes(
                id,
                [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
            ) as? [CGDisplayMode] ?? [])
            .map(descriptor)
            .reduce(into: [String: DisplayModeDescriptor]()) { result, item in
                result[item.id] = item
            }
            .values
            .sorted {
                if $0.width != $1.width { return $0.width > $1.width }
                if $0.height != $1.height { return $0.height > $1.height }
                return $0.refreshRate > $1.refreshRate
            }

        let currentMode = CGDisplayCopyDisplayMode(id).map(descriptor)

        return DisplayDevice(
            id: id,
            name: name,
            vendorID: CGDisplayVendorNumber(id),
            modelID: CGDisplayModelNumber(id),
            serialNumber: CGDisplaySerialNumber(id),
            isBuiltIn: isBuiltIn,
            bounds: CGDisplayBounds(id),
            modes: modes,
            currentMode: currentMode
        )
    }

    private func descriptor(_ mode: CGDisplayMode) -> DisplayModeDescriptor {
        DisplayModeDescriptor(
            ioDisplayModeID: mode.ioDisplayModeID,
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate
        )
    }
}
