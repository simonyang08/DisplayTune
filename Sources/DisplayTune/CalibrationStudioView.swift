import DisplayTuneColorProfiles
import DisplayTuneCore
import SwiftUI

struct CalibrationStudioView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var argyll: ArgyllCMSManager

    var body: some View {
        TabView {
            visualMatchTab
                .disabled(
                    manager.isCameraCalibrationSessionActive
                        || manager.cameraCalibrationRollbackSecondsRemaining != nil
                )
                .tabItem {
                    Label("视觉匹配", systemImage: "rectangle.on.rectangle")
                }

            CameraCalibrationView()
                .tabItem {
                    Label("iPhone 摄像头", systemImage: "iphone.gen3.camera")
                }

            colorimeterTab
                .disabled(
                    manager.isCameraCalibrationSessionActive
                        || manager.cameraCalibrationRollbackSecondsRemaining != nil
                )
                .tabItem {
                    Label("校色仪（硬件）", systemImage: "sensor.tag.radiowaves.forward")
                }
        }
        .padding(18)
        .frame(minWidth: 720, minHeight: 760)
        .preferredColorScheme(.dark)
    }

    private var visualMatchTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(
                    manager.hasBuiltInReferenceDisplay
                        ? "与 Mac 内建屏并排视觉匹配"
                        : "外接参考设备视觉匹配"
                )
                    .font(.system(size: 20, weight: .bold))
                Text(
                    manager.hasBuiltInReferenceDisplay
                        ? "使用 \(manager.activeProfile.colorGamutTarget.title) 目标，只调整外接屏 LUT。"
                        : "这台 Mac 没有内建参考屏；请使用旁边的已校准显示器作为参考。"
                )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("视觉匹配色域目标")
                        .font(.system(size: 12, weight: .semibold))
                    Text(manager.activeProfile.colorGamutTarget.detail)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker(
                    "视觉匹配色域目标",
                    selection: Binding(
                        get: { manager.activeProfile.colorGamutTarget },
                        set: { manager.selectColorGamutTarget($0) }
                    )
                ) {
                    ForEach(ColorGamutTarget.allCases) { target in
                        Text(target.title).tag(target)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(manager.isVisualMatchActive)
            }

            statusPanel(
                icon: manager.isVisualMatchActive ? "eye.fill" : "eye",
                title: manager.isVisualMatchActive ? "视觉匹配进行中" : "尚未开始",
                detail: manager.visualMatchStatusMessage
            )

            if manager.isVisualMatchActive {
                HStack {
                    Text("比较色块")
                        .font(.system(size: 12, weight: .semibold))
                    Picker(
                        "比较色块",
                        selection: Binding(
                            get: { manager.visualMatchPatch },
                            set: { manager.selectVisualMatchPatch($0) }
                        )
                    ) {
                        ForEach(VisualMatchPatch.allCases) { patch in
                            Text(patch.title).tag(patch)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    Spacer()
                    Button("重置调整") {
                        manager.resetVisualMatchCalibration()
                    }
                    .disabled(manager.isAutomaticVisualTuning)
                }

                GroupBox("自动寻色 · 同时扫描 5 项参数") {
                    VStack(alignment: .leading, spacing: 11) {
                        Picker(
                            "扫描范围",
                            selection: $manager.automaticVisualTuningPass
                        ) {
                            ForEach(AutomaticVisualTuningPass.allCases) { pass in
                                Text(pass.title).tag(pass)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(manager.isAutomaticVisualTuning)

                        Text(manager.automaticVisualTuningPass.detail)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack {
                            Text("变化速度")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 72, alignment: .leading)
                            Slider(
                                value: $manager.automaticVisualTuningSpeed,
                                in: 0.25...2,
                                step: 0.05
                            )
                            Text(
                                String(
                                    format: "%.2f×",
                                    manager.automaticVisualTuningSpeed
                                )
                            )
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 48, alignment: .trailing)
                        }

                        HStack(spacing: 10) {
                            if manager.isAutomaticVisualTuning {
                                ProgressView()
                                    .controlSize(.small)
                                Button("停在当前效果") {
                                    manager.stopAutomaticVisualTuning()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                Spacer()
                                Text("继续观察屏幕，合适时立即停止")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                            } else {
                                Button(
                                    manager.automaticVisualTuningPass == .coarse
                                        ? "开始自动寻色"
                                        : "围绕当前效果继续微调"
                                ) {
                                    manager.startAutomaticVisualTuning()
                                }
                                .buttonStyle(.borderedProminent)
                                Spacer()
                                Text("停止后保留当前参数，不会自动保存")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text(manager.automaticVisualTuningStatusMessage)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(
                                manager.isAutomaticVisualTuning
                                    ? .mint
                                    : .secondary
                            )
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 5)
                }

                GroupBox("白点与亮度") {
                    VStack(spacing: 13) {
                        calibrationSlider(
                            title: "红色",
                            value: calibrationBinding(\.red),
                            range: 0.5...1.5
                        )
                        calibrationSlider(
                            title: "绿色",
                            value: calibrationBinding(\.green),
                            range: 0.5...1.5
                        )
                        calibrationSlider(
                            title: "蓝色",
                            value: calibrationBinding(\.blue),
                            range: 0.5...1.5
                        )
                        calibrationSlider(
                            title: "亮度",
                            value: calibrationBinding(\.luminance),
                            range: 0.35...1
                        )
                    }
                    .padding(.vertical, 5)
                }
                .disabled(manager.isAutomaticVisualTuning)

                GroupBox("灰阶层次") {
                    VStack(alignment: .leading, spacing: 5) {
                        calibrationSlider(
                            title: "Gamma 修正",
                            value: calibrationBinding(\.gamma),
                            range: 0.7...1.35
                        )
                        Text("大于 1 会压暗中间调，小于 1 会提亮中间调。")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
                .disabled(manager.isAutomaticVisualTuning)

                let scales = manager.visualMatchCalibration.normalizedChannelScales
                Text(
                    String(
                        format: "实际输出上限：R %.1f%% · G %.1f%% · B %.1f%%",
                        scales.red * 100,
                        scales.green * 100,
                        scales.blue * 100
                    )
                )
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)

                HStack {
                    Button("取消并恢复") {
                        manager.cancelVisualMatchSession()
                    }
                    Spacer()
                    Button(
                        manager.isAutomaticVisualTuning
                            ? "停止并保存当前参数"
                            : "保存到 \(manager.activeProfile.colorGamutTarget.title) ICC"
                    ) {
                        manager.saveVisualMatchSession()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Label("先关闭 Night Shift、True Tone 和 HDR。", systemImage: "1.circle")
                    Label(
                        "\(manager.selectedDisplay?.name ?? "目标显示器") 使用标准/原生模式、6500K、Gamma 2.2。",
                        systemImage: "2.circle"
                    )
                    Label(
                        manager.activeProfile.colorGamutTarget == .displayP3
                            ? "参考 Mac 如支持参考模式，选择 Apple Display（P3-500 nits）；否则固定亮度后再比较。"
                            : "固定参考显示器亮度，并确保参考内容使用相同色域后再比较。",
                        systemImage: "3.circle"
                    )
                    Label("先比较高光白，再比较中性灰和暗部灰。", systemImage: "4.circle")
                    Label(
                        "保存后会写入独立 ICC 的 3 × 256 点 VCGT，不修改 DDC RGB Gain；没有校色仪时不代表测量级准确。",
                        systemImage: "5.circle"
                    )
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

                Spacer()

                Button(
                    manager.hasBuiltInReferenceDisplay
                        ? "开始双屏视觉匹配"
                        : "开始外接参考视觉调节"
                ) {
                    manager.startVisualMatchSession()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(manager.selectedDisplay == nil)
            }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var colorimeterTab: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text("校色仪实测（需要实体硬件）")
                    .font(.system(size: 20, weight: .bold))
                Text("ArgyllCMS 只是测量软件；还必须通过 USB 连接 X-Rite、Calibrite、Spyder 等光学传感器。")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            statusPanel(
                icon: argyll.isRunning ? "sensor.fill" : "sensor",
                title: argyll.toolStatus.title,
                detail: argyll.isRunning
                    ? "按下方日志提示放置仪器；需要确认时点击“继续测量”。"
                    : "目标：D65 · sRGB TRC · 120 cd/m²（可调）"
            )

            if case .unavailable = argyll.toolStatus {
                GroupBox("需要测量软件 + 实体校色仪") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("第一步：安装 ArgyllCMS 测量软件：")
                        Text("brew install argyll-cms")
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                        Text("第二步：连接 USB 校色仪硬件。只安装软件不能测量屏幕颜色。")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                        Button("重新检测") {
                            argyll.probe()
                        }
                    }
                    .padding(.vertical, 5)
                }
            } else {
                HStack {
                    Picker("Argyll 显示器", selection: $argyll.selectedDisplayIndex) {
                        ForEach(argyll.displays) { choice in
                            Text("\(choice.index) · \(choice.title)").tag(choice.index)
                        }
                    }
                    Picker("校色仪", selection: $argyll.selectedInstrumentIndex) {
                        ForEach(argyll.instruments) { choice in
                            Text("\(choice.index) · \(choice.title)").tag(choice.index)
                        }
                    }
                }

                HStack {
                    Text("目标亮度")
                    Slider(
                        value: Binding(
                            get: { Double(argyll.targetLuminance) },
                            set: { argyll.targetLuminance = Int($0.rounded()) }
                        ),
                        in: 80...200,
                        step: 5
                    )
                    Text("\(argyll.targetLuminance) cd/m²")
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 92, alignment: .trailing)
                }

                HStack {
                    Button("重新检测设备") {
                        argyll.probe()
                    }
                    .disabled(argyll.isRunning)

                    Spacer()

                    if argyll.isRunning {
                        Button("终止") {
                            argyll.cancel()
                        }
                        Button("继续测量 / Enter") {
                            argyll.sendContinue()
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("开始仪器校准") {
                            argyll.startCalibration(
                                displayName: manager.selectedDisplay?.name ?? "External Display"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(manager.selectedDisplay == nil)
                    }
                }
            }

            GroupBox("测量日志") {
                ScrollView {
                    Text(argyll.log.isEmpty ? "等待检测…" : argyll.log)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(minHeight: 210)
            }

            if let profileURL = argyll.completedProfileURL {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("测量 ICC 已生成并验证")
                            .font(.system(size: 12, weight: .bold))
                        Text(profileURL.path)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button("安装并应用实测 ICC") {
                        manager.installAndApplyMeasuredProfile(from: profileURL)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func calibrationBinding(
        _ keyPath: WritableKeyPath<VisualMatchCalibration, Double>
    ) -> Binding<Double> {
        Binding(
            get: { manager.visualMatchCalibration[keyPath: keyPath] },
            set: {
                if manager.isAutomaticVisualTuning {
                    manager.stopAutomaticVisualTuning(advancePass: false)
                }
                manager.visualMatchCalibration[keyPath: keyPath] = $0
                manager.previewVisualMatch()
            }
        )
    }

    private func calibrationSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        HStack {
            Text(title)
                .frame(width: 92, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.3f", value.wrappedValue))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 54, alignment: .trailing)
        }
    }

    private func statusPanel(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.mint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
