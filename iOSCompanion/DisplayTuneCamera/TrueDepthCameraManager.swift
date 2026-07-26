import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

enum MobileCameraStatus: Equatable {
    case idle
    case permissionRequired
    case denied
    case unavailable
    case configuring
    case running(String)
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "相机尚未启动"
        case .permissionRequired: return "需要相机权限"
        case .denied: return "相机权限已拒绝"
        case .unavailable: return "没有可用的前置摄像头"
        case .configuring: return "正在配置摄像头…"
        case let .running(name): return "已连接 \(name)"
        case let .failed(message): return message
        }
    }

    var detail: String {
        switch self {
        case .idle:
            return "优先使用前置 TrueDepth，无法使用时回退到普通前置摄像头。"
        case .permissionRequired:
            return "DisplayTune Camera 不保存照片或视频。"
        case .denied:
            return "请到“设置 → 隐私与安全性 → 相机”中允许访问。"
        case .unavailable:
            return "当前设备不支持所需的相机输入。"
        case .configuring:
            return "正在建立 RGB 与深度采集管线。"
        case .running:
            return "中心区域测量正在本机实时计算。"
        case .failed:
            return "请停止后重试，或重新启动应用。"
        }
    }
}

final class TrueDepthCameraManager:
    NSObject,
    ObservableObject,
    AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCaptureDataOutputSynchronizerDelegate
{
    @Published private(set) var status: MobileCameraStatus = .idle
    @Published private(set) var latestSample: CameraFrameSample?
    @Published private(set) var supportsTrueDepth = false
    @Published private(set) var automaticControlsLocked = false

    let captureSession = AVCaptureSession()

    private let videoOutput = AVCaptureVideoDataOutput()
    private var depthOutput: AVCaptureDepthDataOutput?
    private var synchronizer: AVCaptureDataOutputSynchronizer?
    private var currentInput: AVCaptureDeviceInput?
    private var pendingControlLock: DispatchWorkItem?
    private let frameQueue = DispatchQueue(
        label: "DisplayTuneCamera.frames",
        qos: .userInitiated
    )
    private let sessionQueue = DispatchQueue(
        label: "DisplayTuneCamera.session",
        qos: .userInitiated
    )

    override init() {
        super.init()
        supportsTrueDepth = AVCaptureDevice.default(
            .builtInTrueDepthCamera,
            for: .video,
            position: .front
        ) != nil
        updateAuthorizationStatus()
    }

    deinit {
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
    }

    func requestPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            status = .permissionRequired
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureAndStart()
                    } else {
                        self.status = .denied
                    }
                }
            }
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }

    func stop() {
        pendingControlLock?.cancel()
        pendingControlLock = nil
        unlockAutomaticControls()
        sessionQueue.async { [weak self] in
            self?.captureSession.stopRunning()
            DispatchQueue.main.async {
                self?.latestSample = nil
                self?.status = .idle
            }
        }
    }

    func stabilizeAndLockAutomaticControls(
        after delay: TimeInterval = 0.9
    ) {
        guard !automaticControlsLocked else { return }
        pendingControlLock?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.lockAutomaticControls()
        }
        pendingControlLock = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(delay, 0),
            execute: workItem
        )
    }

    func unlockAutomaticControls() {
        pendingControlLock?.cancel()
        pendingControlLock = nil
        guard let device = currentInput?.device else {
            automaticControlsLocked = false
            return
        }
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
            status = .failed(
                "无法恢复自动曝光：\(error.localizedDescription)"
            )
        }
    }

    private func configureAndStart() {
        guard !captureSession.isRunning else { return }
        guard let device = preferredFrontCamera() else {
            status = .unavailable
            return
        }
        status = .configuring
        supportsTrueDepth = device.deviceType == .builtInTrueDepthCamera

        captureSession.beginConfiguration()
        captureSession.sessionPreset = .high
        captureSession.inputs.forEach {
            captureSession.removeInput($0)
        }
        captureSession.outputs.forEach {
            captureSession.removeOutput($0)
        }
        currentInput = nil
        synchronizer = nil
        depthOutput = nil

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard captureSession.canAddInput(input) else {
                captureSession.commitConfiguration()
                status = .failed("系统拒绝前置摄像头输入")
                return
            }
            captureSession.addInput(input)
            currentInput = input

            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA
            ]
            guard captureSession.canAddOutput(videoOutput) else {
                captureSession.commitConfiguration()
                status = .failed("系统拒绝视频数据输出")
                return
            }
            captureSession.addOutput(videoOutput)
            configureVideoConnection(videoOutput.connection(with: .video))

            if supportsTrueDepth {
                let candidate = AVCaptureDepthDataOutput()
                if captureSession.canAddOutput(candidate) {
                    captureSession.addOutput(candidate)
                    candidate.isFilteringEnabled = true
                    configureVideoConnection(candidate.connection(with: .depthData))
                    depthOutput = candidate
                    let synchronizer = AVCaptureDataOutputSynchronizer(
                        dataOutputs: [videoOutput, candidate]
                    )
                    synchronizer.setDelegate(self, queue: frameQueue)
                    self.synchronizer = synchronizer
                }
            }

            if synchronizer == nil {
                videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
            }
            captureSession.commitConfiguration()
            automaticControlsLocked = false
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.captureSession.startRunning()
                DispatchQueue.main.async {
                    self.status = .running(device.localizedName)
                }
            }
        } catch {
            captureSession.commitConfiguration()
            status = .failed("相机启动失败：\(error.localizedDescription)")
        }
    }

    private func preferredFrontCamera() -> AVCaptureDevice? {
        AVCaptureDevice.default(
            .builtInTrueDepthCamera,
            for: .video,
            position: .front
        ) ?? AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .front
        )
    }

    private func configureVideoConnection(_ connection: AVCaptureConnection?) {
        guard let connection else { return }
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = true
        }
    }

    private func lockAutomaticControls() {
        pendingControlLock = nil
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
            status = .failed(
                "无法锁定曝光/白平衡：\(error.localizedDescription)"
            )
        }
    }

    private func updateAuthorizationStatus() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            status = .idle
        case .notDetermined:
            status = .permissionRequired
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
            let sample = MobileCameraFrameAnalyzer.analyze(
                pixelBuffer,
                depthData: nil
            )
        else {
            return
        }
        publish(sample)
    }

    func dataOutputSynchronizer(
        _ synchronizer: AVCaptureDataOutputSynchronizer,
        didOutput synchronizedDataCollection:
            AVCaptureSynchronizedDataCollection
    ) {
        guard
            let videoData = synchronizedDataCollection
                .synchronizedData(for: videoOutput)
                as? AVCaptureSynchronizedSampleBufferData,
            !videoData.sampleBufferWasDropped,
            let pixelBuffer = CMSampleBufferGetImageBuffer(
                videoData.sampleBuffer
            )
        else {
            return
        }
        let depthData: AVDepthData?
        if
            let depthOutput,
            let synchronizedDepth = synchronizedDataCollection
                .synchronizedData(for: depthOutput)
                as? AVCaptureSynchronizedDepthData,
            !synchronizedDepth.depthDataWasDropped
        {
            depthData = synchronizedDepth.depthData
        } else {
            depthData = nil
        }
        guard let sample = MobileCameraFrameAnalyzer.analyze(
            pixelBuffer,
            depthData: depthData
        ) else {
            return
        }
        publish(sample)
    }

    private func publish(_ sample: CameraFrameSample) {
        DispatchQueue.main.async { [weak self] in
            self?.latestSample = sample
        }
    }
}

private enum MobileCameraFrameAnalyzer {
    static func analyze(
        _ pixelBuffer: CVPixelBuffer,
        depthData: AVDepthData?
    ) -> CameraFrameSample? {
        guard
            CVPixelBufferGetPixelFormatType(pixelBuffer)
                == kCVPixelFormatType_32BGRA
        else {
            return nil
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width > 16, height > 16 else { return nil }

        let roiWidth = max(width * 2 / 5, 8)
        let roiHeight = max(height * 2 / 5, 8)
        let startX = (width - roiWidth) / 2
        let startY = (height - roiHeight) / 2
        let step = max(min(width, height) / 180, 2)
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)

        var redSum = 0.0
        var greenSum = 0.0
        var blueSum = 0.0
        var luminanceSum = 0.0
        var luminanceSquaredSum = 0.0
        var clipped = 0
        var dark = 0
        var count = 0

        for y in stride(from: startY, to: startY + roiHeight, by: step) {
            let row = bytes.advanced(by: y * bytesPerRow)
            for x in stride(from: startX, to: startX + roiWidth, by: step) {
                let pixel = row.advanced(by: x * 4)
                let blue = Double(pixel[0]) / 255
                let green = Double(pixel[1]) / 255
                let red = Double(pixel[2]) / 255
                let luminance =
                    red * 0.2126 + green * 0.7152 + blue * 0.0722

                redSum += red
                greenSum += green
                blueSum += blue
                luminanceSum += luminance
                luminanceSquaredSum += luminance * luminance
                if max(red, green, blue) >= 0.985 {
                    clipped += 1
                }
                if max(red, green, blue) <= 0.025 {
                    dark += 1
                }
                count += 1
            }
        }
        guard count > 0 else { return nil }

        let sampleCount = Double(count)
        let meanLuminance = luminanceSum / sampleCount
        let variance = max(
            luminanceSquaredSum / sampleCount
                - meanLuminance * meanLuminance,
            0
        )
        return CameraFrameSample(
            rgb: CameraRGB(
                red: redSum / sampleCount,
                green: greenSum / sampleCount,
                blue: blueSum / sampleCount
            ),
            standardDeviation: sqrt(variance),
            clippedFraction: Double(clipped) / sampleCount,
            darkFraction: Double(dark) / sampleCount,
            depthMeters: averageDepth(depthData),
            capturedAt: Date()
        )
    }

    private static func averageDepth(_ depthData: AVDepthData?) -> Double? {
        guard let depthData else { return nil }
        let converted = depthData.converting(
            toDepthDataType: kCVPixelFormatType_DepthFloat32
        )
        let map = converted.depthDataMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(map, .readOnly)
        }
        guard let baseAddress = CVPixelBufferGetBaseAddress(map) else {
            return nil
        }
        let width = CVPixelBufferGetWidth(map)
        let height = CVPixelBufferGetHeight(map)
        let floatsPerRow = CVPixelBufferGetBytesPerRow(map)
            / MemoryLayout<Float32>.size
        let values = baseAddress.assumingMemoryBound(to: Float32.self)
        let startX = width * 3 / 10
        let endX = width * 7 / 10
        let startY = height * 3 / 10
        let endY = height * 7 / 10
        let step = max(min(width, height) / 80, 1)
        var total = 0.0
        var count = 0

        for y in stride(from: startY, to: endY, by: step) {
            let row = values.advanced(by: y * floatsPerRow)
            for x in stride(from: startX, to: endX, by: step) {
                let value = row[x]
                if value.isFinite, value > 0.05, value < 5 {
                    total += Double(value)
                    count += 1
                }
            }
        }
        return count > 0 ? total / Double(count) : nil
    }
}
