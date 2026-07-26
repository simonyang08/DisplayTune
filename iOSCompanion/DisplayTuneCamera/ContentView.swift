import SwiftUI

struct ContentView: View {
    @StateObject private var camera = TrueDepthCameraManager()
    @StateObject private var peer = CameraPeerClient()
    @State private var pairingCode = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cameraPanel
                    connectionPanel
                    measurementPanel
                    privacyPanel
                }
                .padding(16)
            }
            .navigationTitle("DisplayTune Camera")
            .background(Color(uiColor: .systemGroupedBackground))
        }
        .onAppear {
            peer.startBrowsing()
        }
        .onChange(of: camera.latestSample) { sample in
            guard let sample else { return }
            peer.send(sample: sample)
        }
        .onChange(of: peer.currentPatchCommand) { command in
            if let command, command.sequenceIndex == 0 {
                camera.stabilizeAndLockAutomaticControls()
            } else if command == nil {
                camera.unlockAutomaticControls()
            }
        }
    }

    private var cameraPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                CameraPreviewView(session: camera.captureSession)
                AlignmentReticle()
                VStack {
                    Spacer()
                    HStack {
                        Label(
                            camera.supportsTrueDepth ? "TrueDepth" : "前置摄像头",
                            systemImage: camera.supportsTrueDepth
                                ? "faceid"
                                : "camera.fill"
                        )
                        .font(.caption.bold())
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.62))
                        .clipShape(Capsule())
                        Spacer()
                    }
                    .padding(12)
                }
            }
            .frame(height: 290)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(camera.status.title)
                        .font(.subheadline.bold())
                    Text(camera.status.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if camera.captureSession.isRunning {
                    Button("停止") {
                        camera.stop()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("启动相机") {
                        camera.requestPermissionAndStart()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if let sample = camera.latestSample {
                sampleRow(sample)
            }

            if camera.automaticControlsLocked {
                Label("曝光、白平衡和焦点已锁定", systemImage: "lock.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.mint)
            }
        }
        .cardStyle()
    }

    private var connectionPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("连接 Mac", systemImage: "laptopcomputer.and.iphone")
                .font(.headline)

            Text(peer.status.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(peer.status.isPaired ? .mint : .secondary)

            if peer.nearbyMacs.isEmpty {
                HStack {
                    ProgressView()
                    Text("正在搜索运行 DisplayTune 的 Mac…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(peer.nearbyMacs) { mac in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mac.name)
                                .font(.subheadline.bold())
                            Text("DisplayTune 本地配对服务")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("连接") {
                            peer.connect(to: mac)
                        }
                        .buttonStyle(.bordered)
                        .disabled(peer.status.isConnectingOrPaired)
                    }
                }
            }

            HStack(spacing: 10) {
                TextField("Mac 上显示的六位码", text: $pairingCode)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(.system(.title3, design: .monospaced).bold())
                    .onChange(of: pairingCode) { value in
                        pairingCode = String(
                            value.filter(\.isNumber).prefix(6)
                        )
                    }
                Button("验证") {
                    peer.submitPairingCode(
                        pairingCode,
                        supportsTrueDepth: camera.supportsTrueDepth
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    pairingCode.count != 6
                        || !peer.status.canSubmitPairingCode
                )
            }

            HStack {
                Button("重新搜索") {
                    peer.restartBrowsing()
                }
                .buttonStyle(.bordered)
                Spacer()
                if peer.status.isConnectingOrPaired {
                    Button("断开") {
                        peer.disconnect()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
            }
        }
        .cardStyle()
    }

    private var measurementPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("自动测量", systemImage: "camera.metering.center.weighted")
                .font(.headline)

            if let command = peer.currentPatchCommand {
                ProgressView(
                    value: Double(command.sequenceIndex + 1),
                    total: Double(command.sequenceCount)
                )
                .tint(.mint)

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(command.patch.title)
                            .font(.title3.bold())
                        Text(
                            command.target == .reference
                                ? "正在测量 Mac 内建参考屏"
                                : "正在测量外接显示器"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(command.sequenceIndex + 1) / \(command.sequenceCount)")
                        .font(.system(.body, design: .monospaced).bold())
                }
            } else {
                Text(
                    peer.status.isPaired
                        ? "已就绪。回到 Mac 上开始自动测量。"
                        : "连接并验证后，Mac 会自动发送当前色块和测量进度。"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Text(
                "让虚线框完整落在屏幕色块内，手机与屏幕尽量垂直。参考屏和外接屏必须保持相同距离。"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var privacyPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("仅本地处理", systemImage: "lock.shield.fill")
                .font(.subheadline.bold())
            Text(
                "应用只计算取景框中心区域的平均 RGB、噪声、裁切比例和可选深度；不会保存照片或视频。数据通过加密的 MultipeerConnectivity 会话发送到当前配对的 Mac。"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private func sampleRow(_ sample: CameraFrameSample) -> some View {
        HStack {
            sampleMetric(
                "RGB",
                String(
                    format: "%.3f / %.3f / %.3f",
                    sample.rgb.red,
                    sample.rgb.green,
                    sample.rgb.blue
                )
            )
            Spacer()
            sampleMetric(
                "质量",
                "\(qualityTitle(sample.quality.level)) \(Int(sample.quality.score * 100))%"
            )
            Spacer()
            sampleMetric(
                "距离",
                sample.depthMeters.map {
                    String(format: "%.0f cm", $0 * 100)
                } ?? "—"
            )
        }
    }

    private func sampleMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced).bold())
        }
    }

    private func qualityTitle(_ level: CameraMeasurementQuality.Level) -> String {
        switch level {
        case .excellent: return "优秀"
        case .usable: return "可用"
        case .poor: return "较差"
        }
    }
}

private struct AlignmentReticle: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * 0.54
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        .white.opacity(0.82),
                        style: StrokeStyle(lineWidth: 2, dash: [10, 7])
                    )
                    .frame(width: side, height: side)
                Circle()
                    .stroke(.white.opacity(0.85), lineWidth: 1.5)
                    .frame(width: 30, height: 30)
                Rectangle()
                    .fill(.white.opacity(0.75))
                    .frame(width: 48, height: 1)
                Rectangle()
                    .fill(.white.opacity(0.75))
                    .frame(width: 1, height: 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }
}

private extension View {
    func cardStyle() -> some View {
        padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
