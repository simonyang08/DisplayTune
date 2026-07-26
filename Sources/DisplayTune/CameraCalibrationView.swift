import DisplayTuneCameraProtocol
import SwiftUI

struct CameraCalibrationView: View {
    @EnvironmentObject private var displayManager: DisplayManager
    @EnvironmentObject private var cameraCalibration: CameraCalibrationManager
    @EnvironmentObject private var continuityCamera: ContinuityCameraManager
    @EnvironmentObject private var cameraPeer: CameraPeerReceiver

    @State private var applyHardwareBrightness = false
    @State private var hasPreviewed = false
    @State private var isAwaitingSaveDecision = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                preparationNotice
                sourcePicker
                sourceSetup
                workflowPanel

                if let solution = cameraCalibration.solution {
                    solutionPanel(solution)
                }

                if let seconds = displayManager.cameraCalibrationRollbackSecondsRemaining {
                    rollbackPanel(seconds: seconds)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            if !displayManager.hasBuiltInReferenceDisplay {
                cameraCalibration.referenceMode = .expectedTarget
            }
        }
        .onChange(
            of: displayManager.cameraCalibrationRollbackSecondsRemaining
        ) { seconds in
            guard
                seconds == nil,
                isAwaitingSaveDecision,
                !displayManager.isCameraCalibrationSessionActive
            else {
                return
            }
            isAwaitingSaveDecision = false
            cameraCalibration.finishAfterDecision(saved: false)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                Text("iPhone 摄像头辅助匹配")
                    .font(.system(size: 20, weight: .bold))
                Text("Beta")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.orange.opacity(0.9))
                    .clipShape(Capsule())
            }
            Text(
                "测量白点、灰阶与 6 个彩色色块，生成 VCGT 和 3 × 3 ICC 色彩修正矩阵。"
            )
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }

    private var preparationNotice: some View {
        GroupBox("测量前准备") {
            VStack(alignment: .leading, spacing: 6) {
                Label("关闭 Night Shift、True Tone、HDR、低蓝光和动态对比。", systemImage: "1.circle")
                Label("固定环境光，让两块屏幕预热，并清洁 iPhone 镜头。", systemImage: "2.circle")
                Label("两次测量保持相同距离和角度，避免屏幕反光及相机过曝。", systemImage: "3.circle")
                Text(
                    "这是相对视觉匹配，不是分光光度计。相机光谱响应、环境光和面板视角都会影响结果。"
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.top, 2)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
        }
    }

    private var sourcePicker: some View {
        VStack(alignment: .leading, spacing: 11) {
            Picker("摄像头来源", selection: $cameraCalibration.inputSource) {
                ForEach(CameraCalibrationInputSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .disabled(isWorkflowLocked)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("参考目标")
                        .font(.system(size: 12, weight: .semibold))
                    Text(referenceDetail)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("参考目标", selection: $cameraCalibration.referenceMode) {
                    ForEach(CameraCalibrationReferenceMode.allCases) { mode in
                        Text(mode.title)
                            .tag(mode)
                            .disabled(
                                mode == .macBuiltIn
                                    && !displayManager.hasBuiltInReferenceDisplay
                            )
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(isWorkflowLocked)
            }
        }
    }

    @ViewBuilder
    private var sourceSetup: some View {
        switch cameraCalibration.inputSource {
        case .continuityCamera:
            continuityCameraPanel
        case .iphoneCompanion:
            iphoneCompanionPanel
        }
    }

    private var continuityCameraPanel: some View {
        GroupBox("阶段 1 · Continuity Camera") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        CameraPreviewView(session: continuityCamera.captureSession)
                        CameraPreviewReticle()
                    }
                    .frame(width: 300, height: 188)
                    .background(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 9) {
                        Picker(
                            "摄像头",
                            selection: Binding(
                                get: { continuityCamera.selectedDeviceID },
                                set: { continuityCamera.selectedDeviceID = $0 }
                            )
                        ) {
                            ForEach(continuityCamera.devices) { device in
                                VStack(alignment: .leading) {
                                    Text(device.title)
                                    Text(device.detail)
                                }
                                .tag(Optional(device.id))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(
                            continuityCamera.captureSession.isRunning
                                || isWorkflowLocked
                        )

                        Text(continuityCamera.status.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(
                                continuityCamera.captureSession.isRunning
                                    ? .mint
                                    : .secondary
                            )
                            .fixedSize(horizontal: false, vertical: true)

                        HStack {
                            Button("刷新设备") {
                                continuityCamera.refreshDevices()
                            }
                            .disabled(isWorkflowLocked)

                            if continuityCamera.captureSession.isRunning {
                                Button("停止") {
                                    continuityCamera.stop()
                                }
                                .disabled(isWorkflowLocked)
                            } else {
                                Button("授权并启动") {
                                    continuityCamera.requestPermissionAndStart()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(isWorkflowLocked)
                            }
                        }

                        if continuityCamera.automaticControlsLocked {
                            Label("曝光、白平衡和焦点已锁定", systemImage: "lock.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.mint)
                        }
                    }
                }

                sampleSummary(continuityCamera.latestSample)

                Text(
                    "无需安装 iPhone 配套应用。先在 iPhone 控制中心选择“连续互通相机”，再从上方设备列表选择 iPhone。"
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 5)
        }
    }

    private var iphoneCompanionPanel: some View {
        GroupBox("阶段 3 · iPhone TrueDepth 配套应用") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Mac 配对码")
                            .font(.system(size: 11, weight: .semibold))
                        Text(cameraPeer.pairingCode)
                            .font(.system(size: 30, weight: .bold, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        Text(cameraPeer.status.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(cameraPeer.status.isPaired ? .mint : .secondary)
                            .multilineTextAlignment(.trailing)

                        HStack {
                            Button("换配对码") {
                                cameraPeer.regeneratePairingCode()
                            }
                            .disabled(isWorkflowLocked)
                            if cameraPeer.status == .idle {
                                Button("开始等待 iPhone") {
                                    cameraPeer.startAdvertising()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(isWorkflowLocked)
                            } else {
                                Button("停止连接") {
                                    cameraPeer.stopAdvertising()
                                }
                                .disabled(isWorkflowLocked)
                            }
                        }
                    }
                }

                sampleSummary(cameraPeer.latestSample)

                VStack(alignment: .leading, spacing: 5) {
                    Text("iPhone 操作")
                        .font(.system(size: 11, weight: .bold))
                    Text("1. 用 Xcode 打开仓库中的 iOSCompanion/DisplayTuneCamera.xcodeproj。")
                    Text("2. 安装到 iPhone，选择这台 Mac，输入上方六位配对码。")
                    Text("3. 前置 TrueDepth 会同时传输中心色块 RGB、画面质量与距离。")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 5)
        }
    }

    private var workflowPanel: some View {
        GroupBox("自动测量流程") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: workflowIcon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.mint)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cameraCalibration.state.title)
                            .font(.system(size: 13, weight: .bold))
                        Text(cameraCalibration.statusMessage)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let patch = cameraCalibration.currentPatch {
                        Text(patch.title)
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.mint.opacity(0.16))
                            .clipShape(Capsule())
                    }
                }

                ProgressView(value: cameraCalibration.progress)
                    .tint(.mint)

                HStack {
                    switch cameraCalibration.state {
                    case .idle, .failed:
                        Button("开始自动测量") {
                            startMeasurement()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            displayManager.selectedDisplay == nil
                                || displayManager.cameraCalibrationRollbackSecondsRemaining != nil
                        )
                    case .measuringReference, .measuringTarget:
                        Button("停止并恢复") {
                            cancelAndRestore()
                        }
                    case .awaitingTarget:
                        Button("取消并恢复") {
                            cancelAndRestore()
                        }
                        Spacer()
                        Button("已移动到外接屏，继续") {
                            cameraCalibration.continueWithTarget()
                        }
                        .buttonStyle(.borderedProminent)
                    case .review:
                        Button("放弃并恢复") {
                            cancelAndRestore()
                        }
                    }
                }
            }
            .padding(.vertical, 5)
        }
    }

    private func solutionPanel(
        _ solution: CameraCalibrationSolution
    ) -> some View {
        GroupBox("阶段 2 · ICC 多色矩阵结果") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 18) {
                    metric(
                        title: "置信度",
                        value: String(format: "%.0f%%", solution.confidence * 100)
                    )
                    metric(
                        title: "拟合误差",
                        value: String(format: "%.4f", solution.residualError)
                    )
                    metric(
                        title: "亮度比",
                        value: String(format: "%.3f", solution.luminanceRatio)
                    )
                    metric(
                        title: "色块",
                        value: "\(solution.measurementCount)"
                    )
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("3 × 3 RGB 修正矩阵")
                        .font(.system(size: 11, weight: .bold))
                    Text(matrixText(solution.colorMatrix))
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }

                let visual = solution.visualCalibration
                Text(
                    String(
                        format:
                            "VCGT：R %.3f · G %.3f · B %.3f · 亮度 %.3f · Gamma %.3f",
                        visual.red,
                        visual.green,
                        visual.blue,
                        visual.luminance,
                        visual.gamma
                    )
                )
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)

                Toggle(
                    "同时用 DDC 调整硬件亮度（只写亮度，不写对比度和 RGB Gain）",
                    isOn: $applyHardwareBrightness
                )
                .disabled(!displayManager.canWriteDDCFeature(.brightness))

                if !displayManager.canWriteDDCFeature(.brightness) {
                    Text("当前显示链路没有通过亮度 VCP 安全探测，将只保存 ICC 和 LUT。")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button(hasPreviewed ? "重新预览白点与灰阶" : "预览白点与灰阶") {
                        displayManager.previewCameraCalibration(solution)
                        hasPreviewed = true
                    }
                    Spacer()
                    Button("写入 ICC 并应用") {
                        displayManager.saveCameraCalibration(
                            solution,
                            applyHardwareBrightness: applyHardwareBrightness
                        )
                        isAwaitingSaveDecision =
                            displayManager.cameraCalibrationRollbackSecondsRemaining
                                != nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        !displayManager.isCameraCalibrationSessionActive
                            || displayManager.cameraCalibrationRollbackSecondsRemaining != nil
                    )
                }

                Text(
                    "预览只写 GPU LUT；保存后才会把彩色矩阵写入 ICC 的 rXYZ/gXYZ/bXYZ，并启动 20 秒回滚。"
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 5)
        }
    }

    private func rollbackPanel(seconds: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text("是否保留相机匹配结果？")
                    .font(.system(size: 13, weight: .bold))
                Text("\(seconds) 秒后自动恢复之前的 ICC、LUT 和硬件亮度。")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("立即恢复") {
                isAwaitingSaveDecision = false
                displayManager.rollbackCameraCalibration()
                cameraCalibration.finishAfterDecision(saved: false)
            }
            Button("保留") {
                isAwaitingSaveDecision = false
                displayManager.keepCameraCalibration()
                cameraCalibration.finishAfterDecision(saved: true)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(13)
        .background(.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(.orange.opacity(0.35), lineWidth: 1)
        }
    }

    private var referenceDetail: String {
        switch cameraCalibration.referenceMode {
        case .macBuiltIn:
            return "先测 Mac 内建屏，再用相同相机设置测外接屏"
        case .expectedTarget:
            return "没有参考屏时按标准色块拟合；准确度较低"
        }
    }

    private var isWorkflowLocked: Bool {
        switch cameraCalibration.state {
        case .idle, .failed:
            return false
        case .measuringReference, .awaitingTarget, .measuringTarget, .review:
            return true
        }
    }

    private var workflowIcon: String {
        switch cameraCalibration.state {
        case .idle: return "camera.metering.center.weighted"
        case .measuringReference, .measuringTarget: return "camera.fill"
        case .awaitingTarget: return "iphone.and.arrow.forward"
        case .review: return "checkmark.seal.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func startMeasurement() {
        guard
            let display = displayManager.selectedDisplay,
            displayManager.beginCameraCalibrationSession()
        else {
            return
        }
        hasPreviewed = false
        isAwaitingSaveDecision = false
        let started = cameraCalibration.start(
            externalDisplayID: display.id,
            externalDisplayName: display.name,
            builtInDisplayID: displayManager.builtInReferenceDisplayID,
            colorTarget: displayManager.cameraCalibrationColorTarget,
            continuityCamera: continuityCamera,
            peerReceiver: cameraPeer
        )
        if !started {
            displayManager.cancelCameraCalibrationSession()
        }
    }

    private func cancelAndRestore() {
        cameraCalibration.cancel(clearResult: true)
        displayManager.cancelCameraCalibrationSession()
        hasPreviewed = false
        isAwaitingSaveDecision = false
    }

    @ViewBuilder
    private func sampleSummary(_ sample: CameraFrameSample?) -> some View {
        if let sample {
            HStack(spacing: 16) {
                metric(
                    title: "RGB",
                    value: String(
                        format: "%.3f / %.3f / %.3f",
                        sample.rgb.red,
                        sample.rgb.green,
                        sample.rgb.blue
                    )
                )
                metric(
                    title: "质量",
                    value: "\(qualityTitle(sample.quality.level)) \(Int(sample.quality.score * 100))%"
                )
                metric(
                    title: "裁切",
                    value: String(format: "%.1f%%", sample.clippedFraction * 100)
                )
                if let depth = sample.depthMeters {
                    metric(
                        title: "距离",
                        value: String(format: "%.0f cm", depth * 100)
                    )
                }
            }
        } else {
            Text("等待摄像头中心区域测量数据…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
    }

    private func matrixText(_ matrix: CameraColorMatrix) -> String {
        String(
            format:
                "[% .4f  % .4f  % .4f]\n[% .4f  % .4f  % .4f]\n[% .4f  % .4f  % .4f]",
            matrix.m11,
            matrix.m12,
            matrix.m13,
            matrix.m21,
            matrix.m22,
            matrix.m23,
            matrix.m31,
            matrix.m32,
            matrix.m33
        )
    }

    private func qualityTitle(_ level: CameraMeasurementQuality.Level) -> String {
        switch level {
        case .excellent: return "优秀"
        case .usable: return "可用"
        case .poor: return "较差"
        }
    }
}

private struct CameraPreviewReticle: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * 0.44
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        .white.opacity(0.8),
                        style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                    )
                    .frame(width: side, height: side)
                Circle()
                    .stroke(.white.opacity(0.8), lineWidth: 1)
                    .frame(width: 20, height: 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }
}
