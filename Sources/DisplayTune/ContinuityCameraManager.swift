import AVFoundation
import CoreMedia
import DisplayTuneCameraProtocol
import Foundation

struct CameraDeviceDescriptor: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let isExternal: Bool
}

enum ContinuityCameraStatus: Equatable {
    case idle
    case permissionRequired
    case denied
    case unavailable
    case configuring
    case running(String)
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "尚未启动摄像头"
        case .permissionRequired: return "需要摄像头权限"
        case .denied: return "摄像头权限已拒绝"
        case .unavailable: return "未发现 Continuity Camera"
        case .configuring: return "正在配置摄像头…"
        case let .running(name): return "摄像头已连接 · \(name)"
        case let .failed(message): return message
        }
    }
}

@MainActor
final class ContinuityCameraManager:
    NSObject,
    ObservableObject,
    AVCaptureVideoDataOutputSampleBufferDelegate
{
    @Published private(set) var status: ContinuityCameraStatus = .idle
    @Published private(set) var devices: [CameraDeviceDescriptor] = []
    @Published var selectedDeviceID: String?
    @Published private(set) var latestSample: CameraFrameSample?
    @Published private(set) var automaticControlsLocked = false

    let captureSession = AVCaptureSession()

    private let output = AVCaptureVideoDataOutput()
    private let outputQueue = DispatchQueue(
        label: "DisplayTune.ContinuityCamera.frames",
        qos: .userInitiated
    )
    private let sampleBuffer = CameraSampleBuffer()
    private var currentInput: AVCaptureDeviceInput?

    override init() {
        super.init()
        refreshDevices()
        updateAuthorizationStatus()
    }

    deinit {
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
    }

    func refreshDevices() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.externalUnknown, .builtInWideAngleCamera],
            mediaType: .video,
            position: .unspecified
        )
        let discovered = discovery.devices
        devices = discovered.map {
            CameraDeviceDescriptor(
                id: $0.uniqueID,
                title: $0.localizedName,
                detail: $0.deviceType == .externalUnknown
                    ? "iPhone / 外接 Continuity Camera"
                    : "Mac 内建摄像头（兼容模式）",
                isExternal: $0.deviceType == .externalUnknown
            )
        }
        if
            selectedDeviceID == nil
                || !devices.contains(where: { $0.id == selectedDeviceID })
        {
            selectedDeviceID =
                devices.first(where: \.isExternal)?.id
                ?? devices.first?.id
        }
        if devices.isEmpty {
            status = .unavailable
        }
    }

    func requestPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            start()
        case .notDetermined:
            status = .permissionRequired
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    self.status = granted ? .idle : .denied
                    if granted {
                        self.refreshDevices()
                        self.start()
                    }
                }
            }
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }

    func start() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            requestPermissionAndStart()
            return
        }
        refreshDevices()
        guard
            let selectedDeviceID,
            let device = AVCaptureDevice(uniqueID: selectedDeviceID)
        else {
            status = .unavailable
            return
        }

        status = .configuring
        captureSession.beginConfiguration()
        captureSession.sessionPreset = .high
        if let currentInput {
            captureSession.removeInput(currentInput)
            self.currentInput = nil
        }
        if captureSession.outputs.contains(output) {
            captureSession.removeOutput(output)
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard captureSession.canAddInput(input) else {
                captureSession.commitConfiguration()
                status = .failed("系统拒绝添加摄像头输入")
                return
            }
            captureSession.addInput(input)
            currentInput = input

            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA
            ]
            output.setSampleBufferDelegate(self, queue: outputQueue)
            guard captureSession.canAddOutput(output) else {
                captureSession.commitConfiguration()
                status = .failed("系统拒绝摄像头视频输出")
                return
            }
            captureSession.addOutput(output)
            captureSession.commitConfiguration()
            automaticControlsLocked = false
            captureSession.startRunning()
            status = .running(device.localizedName)
        } catch {
            captureSession.commitConfiguration()
            status = .failed("摄像头启动失败：\(error.localizedDescription)")
        }
    }

    func stop() {
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
        automaticControlsLocked = false
        latestSample = nil
        status = .idle
    }

    func lockAutomaticControls() {
        guard let device = currentInput?.device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isExposureModeSupported(.locked) {
                device.exposureMode = .locked
            }
            if device.isWhiteBalanceModeSupported(.locked) {
                device.whiteBalanceMode = .locked
            }
            if device.isFocusModeSupported(.locked) {
                device.focusMode = .locked
            }
            automaticControlsLocked = true
        } catch {
            status = .failed("无法锁定曝光/白平衡：\(error.localizedDescription)")
        }
    }

    func unlockAutomaticControls() {
        guard let device = currentInput?.device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            automaticControlsLocked = false
        } catch {
            status = .failed("无法恢复自动曝光：\(error.localizedDescription)")
        }
    }

    func captureMeasurement(
        patch: CameraCalibrationPatch,
        duration: TimeInterval = 0.85
    ) async -> CameraPatchMeasurement? {
        let startedAt = Date()
        await sampleBuffer.clear()
        let nanoseconds = UInt64(max(duration, 0.2) * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanoseconds)
        let samples = await sampleBuffer.samples(since: startedAt)
        return CameraFrameAggregator.aggregate(samples, patch: patch)
    }

    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
            let sample = CameraFrameAnalyzer.analyze(pixelBuffer)
        else {
            return
        }
        Task {
            await self.sampleBuffer.append(sample)
            await MainActor.run {
                self.latestSample = sample
            }
        }
    }

    private func updateAuthorizationStatus() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            status = devices.isEmpty ? .unavailable : .idle
        case .notDetermined:
            status = .permissionRequired
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }
}
