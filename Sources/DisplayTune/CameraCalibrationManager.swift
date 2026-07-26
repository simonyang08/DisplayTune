import CoreGraphics
import DisplayTuneCameraProtocol
import Foundation

enum CameraCalibrationInputSource: String, CaseIterable, Identifiable {
    case continuityCamera
    case iphoneCompanion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .continuityCamera: return "Continuity Camera"
        case .iphoneCompanion: return "iPhone TrueDepth 配套应用"
        }
    }
}

enum CameraCalibrationReferenceMode: String, CaseIterable, Identifiable {
    case macBuiltIn
    case expectedTarget

    var id: String { rawValue }

    var title: String {
        switch self {
        case .macBuiltIn: return "匹配 Mac 内建屏"
        case .expectedTarget: return "匹配标准目标（Beta）"
        }
    }
}

enum CameraCalibrationRunState: Equatable {
    case idle
    case measuringReference
    case awaitingTarget
    case measuringTarget
    case review
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "等待开始"
        case .measuringReference: return "正在测量 Mac 参考屏"
        case .awaitingTarget: return "参考屏测量完成"
        case .measuringTarget: return "正在测量外接显示器"
        case .review: return "测量完成，等待确认"
        case let .failed(message): return message
        }
    }
}

@MainActor
final class CameraCalibrationManager: ObservableObject {
    @Published var inputSource: CameraCalibrationInputSource = .continuityCamera
    @Published var referenceMode: CameraCalibrationReferenceMode = .macBuiltIn
    @Published private(set) var state: CameraCalibrationRunState = .idle
    @Published private(set) var statusMessage =
        "选择摄像头来源，固定环境光后开始测量"
    @Published private(set) var currentPatch: CameraCalibrationPatch?
    @Published private(set) var progress = 0.0
    @Published private(set) var solution: CameraCalibrationSolution?
    @Published private(set) var targetMeasurements: [CameraPatchMeasurement] = []
    @Published private(set) var referenceMeasurements: [CameraPatchMeasurement] = []

    private let overlay = CameraCalibrationOverlayController()
    private var task: Task<Void, Never>?
    private var externalDisplayID: CGDirectDisplayID?
    private var externalDisplayName = "外接显示器"
    private var builtInDisplayID: CGDirectDisplayID?
    private var colorTarget: VisualMatchColorTarget = .sRGB
    private weak var continuityCamera: ContinuityCameraManager?
    private weak var peerReceiver: CameraPeerReceiver?

    var isRunning: Bool {
        state == .measuringReference || state == .measuringTarget
    }

    @discardableResult
    func start(
        externalDisplayID: CGDirectDisplayID,
        externalDisplayName: String,
        builtInDisplayID: CGDirectDisplayID?,
        colorTarget: VisualMatchColorTarget,
        continuityCamera: ContinuityCameraManager,
        peerReceiver: CameraPeerReceiver
    ) -> Bool {
        guard !isRunning else { return false }
        cancel(clearResult: true)
        self.externalDisplayID = externalDisplayID
        self.externalDisplayName = externalDisplayName
        self.builtInDisplayID = builtInDisplayID
        self.colorTarget = colorTarget
        self.continuityCamera = continuityCamera
        self.peerReceiver = peerReceiver

        if inputSource == .continuityCamera {
            guard continuityCamera.captureSession.isRunning else {
                state = .failed("请先启动 Continuity Camera")
                statusMessage = "摄像头尚未输出视频帧"
                return false
            }
            continuityCamera.unlockAutomaticControls()
        } else {
            guard peerReceiver.status.isPaired else {
                state = .failed("请先连接 iPhone 配套应用")
                statusMessage = "在 iPhone 输入当前六位配对码"
                return false
            }
        }

        if referenceMode == .macBuiltIn {
            guard let builtInDisplayID else {
                state = .failed("这台 Mac 没有可用的内建参考屏")
                statusMessage = "请选择“匹配标准目标（Beta）”或使用另一台参考设备"
                return false
            }
            state = .measuringReference
            statusMessage = "把 iPhone 对准 Mac 内建屏；第一块中性灰会用于稳定并锁定曝光"
            task = Task { @MainActor [weak self] in
                await self?.measureReferencePass(displayID: builtInDisplayID)
            }
        } else {
            startTargetPass()
        }
        return true
    }

    func continueWithTarget() {
        guard state == .awaitingTarget else { return }
        startTargetPass()
    }

    func cancel(clearResult: Bool = false) {
        task?.cancel()
        task = nil
        overlay.close()
        peerReceiver?.sendStop()
        continuityCamera?.unlockAutomaticControls()
        currentPatch = nil
        progress = 0
        if clearResult {
            solution = nil
            targetMeasurements = []
            referenceMeasurements = []
        }
        state = .idle
        statusMessage = "测量已取消，未修改 ICC"
    }

    func finishAfterDecision(saved: Bool) {
        task?.cancel()
        task = nil
        overlay.close()
        peerReceiver?.sendStop()
        continuityCamera?.unlockAutomaticControls()
        currentPatch = nil
        progress = 0
        solution = nil
        targetMeasurements = []
        referenceMeasurements = []
        state = .idle
        statusMessage = saved
            ? "相机匹配结果已保存"
            : "相机匹配结果已回滚"
    }

    private func startTargetPass() {
        guard let externalDisplayID else {
            state = .failed("目标显示器已断开")
            return
        }
        state = .measuringTarget
        statusMessage = "把 iPhone 对准 \(externalDisplayName)，保持与参考测量相同的距离和角度"
        task = Task { @MainActor [weak self] in
            await self?.measureTargetPass(displayID: externalDisplayID)
        }
    }

    private func measureReferencePass(displayID: CGDirectDisplayID) async {
        do {
            referenceMeasurements = try await measurePass(
                displayID: displayID,
                displayName: "Mac 内建屏参考",
                target: .reference
            )
            guard !Task.isCancelled else { return }
            overlay.close()
            currentPatch = nil
            progress = 0
            state = .awaitingTarget
            statusMessage =
                "请把 iPhone 移到外接显示器前，保持相同距离与角度，然后点击继续"
        } catch {
            fail(error)
        }
    }

    private func measureTargetPass(displayID: CGDirectDisplayID) async {
        do {
            targetMeasurements = try await measurePass(
                displayID: displayID,
                displayName: externalDisplayName,
                target: .externalDisplay
            )
            guard !Task.isCancelled else { return }
            let reference = referenceMode == .macBuiltIn
                ? referenceMeasurements
                : nil
            solution = try CameraCalibrationSolver.solve(
                reference: reference,
                target: targetMeasurements
            )
            overlay.close()
            peerReceiver?.sendStop()
            continuityCamera?.unlockAutomaticControls()
            currentPatch = nil
            progress = 1
            state = .review
            if let solution {
                statusMessage = String(
                    format:
                        "已完成 %d 个色块 · 拟合误差 %.4f · 置信度 %.0f%%",
                    solution.measurementCount,
                    solution.residualError,
                    solution.confidence * 100
                )
            }
        } catch {
            fail(error)
        }
    }

    private func measurePass(
        displayID: CGDirectDisplayID,
        displayName: String,
        target: CameraCalibrationTarget
    ) async throws -> [CameraPatchMeasurement] {
        var measurements: [CameraPatchMeasurement] = []
        let patches = CameraCalibrationPatch.calibrationSequence
        for (index, patch) in patches.enumerated() {
            try Task.checkCancellation()
            currentPatch = patch
            progress = Double(index) / Double(patches.count)
            statusMessage =
                "\(target == .reference ? "参考屏" : "外接屏") · \(patch.title) · 正在稳定画面"
            guard overlay.show(
                on: displayID,
                targetTitle: displayName,
                patch: patch,
                colorTarget: colorTarget,
                sequenceIndex: index,
                sequenceCount: patches.count
            ) else {
                throw CameraCalibrationSessionError.displayUnavailable
            }
            peerReceiver?.sendPatchCommand(
                CameraPeerPatchCommand(
                    patch: patch,
                    target: target,
                    sequenceIndex: index,
                    sequenceCount: patches.count
                )
            )

            let settleNanoseconds: UInt64 = index == 0
                ? 1_400_000_000
                : 550_000_000
            try await Task.sleep(nanoseconds: settleNanoseconds)
            if index == 0, inputSource == .continuityCamera {
                continuityCamera?.lockAutomaticControls()
            }

            var measurement = await capture(patch: patch)
            if measurement?.quality.level == .poor {
                statusMessage = "\(patch.title) 检测到噪声或裁切，正在降低瞬时误差并重试"
                try await Task.sleep(nanoseconds: 550_000_000)
                measurement = await capture(patch: patch)
            }
            guard let measurement else {
                throw CameraCalibrationSessionError.noFrames
            }
            guard measurement.quality.level != .poor else {
                throw CameraCalibrationSessionError.poorQuality(patch)
            }
            measurements.append(measurement)
            progress = Double(index + 1) / Double(patches.count)
        }
        return measurements
    }

    private func capture(
        patch: CameraCalibrationPatch
    ) async -> CameraPatchMeasurement? {
        switch inputSource {
        case .continuityCamera:
            return await continuityCamera?.captureMeasurement(patch: patch)
        case .iphoneCompanion:
            return await peerReceiver?.captureMeasurement(patch: patch)
        }
    }

    private func fail(_ error: Error) {
        overlay.close()
        peerReceiver?.sendStop()
        continuityCamera?.unlockAutomaticControls()
        currentPatch = nil
        progress = 0
        state = .failed(error.localizedDescription)
        statusMessage = error.localizedDescription
    }
}

private enum CameraCalibrationSessionError: LocalizedError {
    case displayUnavailable
    case noFrames
    case poorQuality(CameraCalibrationPatch)

    var errorDescription: String? {
        switch self {
        case .displayUnavailable:
            return "无法在目标显示器上创建相机测量色块"
        case .noFrames:
            return "没有收到足够的摄像头视频帧"
        case let .poorQuality(patch):
            return "\(patch.title) 测量质量不足：请避开反光、减小倾斜并重新开始"
        }
    }
}
