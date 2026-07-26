import AppKit
import DisplayTuneCore
import SwiftUI

struct MenuContentView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var loginItemManager: LoginItemManager
    @EnvironmentObject private var argyllManager: ArgyllCMSManager
    @EnvironmentObject private var calibrationWindow: CalibrationWindowController

    var body: some View {
        VStack(spacing: 0) {
            header

            if manager.displays.isEmpty {
                VStack(spacing: 14) {
                    emptyState
                    if let warning = manager.virtualDisplayWarning {
                        Text(warning)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        displayCard
                        macRecommendedCard
                        automaticVisualTuningCard
                        modeCard
                        hardwareColorCard
                        colorCard
                        automationCard
                    }
                    .padding(16)
                }
                .disabled(
                    manager.isCameraCalibrationSessionActive
                        || manager.cameraCalibrationRollbackSecondsRemaining != nil
                )
                .scrollIndicators(.hidden)

                if manager.hasPendingResolutionChange {
                    resolutionRollbackBanner
                }

                footer
            }
        }
        .frame(width: 410, height: 700)
        .background(background)
        .preferredColorScheme(.dark)
    }

    private var macRecommendedCard: some View {
        Button {
            manager.applyMacRecommendedConfiguration()
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    Circle()
                        .fill(Color.panel.opacity(0.82))
                        .frame(width: 42, height: 42)
                    Image(systemName: "wand.and.stars.inverse")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.accentMint)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("一键 Mac 推荐配置")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.panel)
                    Text(
                        "智能分辨率 · \(manager.activeProfile.colorGamutTarget.title) · D65 · 安全背光"
                    )
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.panel.opacity(0.68))
                }

                Spacer()

                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.panel.opacity(0.8))
            }
            .padding(13)
            .background(
                LinearGradient(
                    colors: [
                        Color.accentMint,
                        Color(red: 0.35, green: 0.92, blue: 0.78)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var automaticVisualTuningCard: some View {
        Button {
            showCalibrationWindow()
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: "wand.and.rays")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("显示器校准")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        Text("新功能")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.panel)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.accentMint)
                            .clipShape(Capsule())
                    }
                    Text("视觉寻色 · iPhone 摄像头匹配 · 实体校色仪")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }

                Spacer()

                Image(systemName: "chevron.right.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .padding(13)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.34, green: 0.28, blue: 0.78),
                        Color(red: 0.18, green: 0.55, blue: 0.74)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(.white.opacity(0.17), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentMint.opacity(0.13))
                    .frame(width: 42, height: 42)

                Image(systemName: "display.2")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.accentMint)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("DisplayTune")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                HStack(spacing: 6) {
                    Circle()
                        .fill(manager.displays.isEmpty ? Color.orange : Color.accentMint)
                        .frame(width: 6, height: 6)
                    Text(manager.statusMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                showCalibrationWindow()
            } label: {
                Image(systemName: "wand.and.rays")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(IconButtonStyle())
            .help("打开显示器校准")

            Button {
                manager.refreshDisplays()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(IconButtonStyle())
            .help("重新检测显示器")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.panel.opacity(0.88))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
        }
    }

    private var displayCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 13) {
                SectionLabel(title: "显示器", icon: "rectangle.connected.to.line.below")

                Picker(
                    "显示器",
                    selection: Binding(
                        get: { manager.selectedDisplayID },
                        set: { manager.selectDisplay($0) }
                    )
                ) {
                    ForEach(manager.displays) { display in
                        Text(display.name).tag(display.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.white)

                if let display = manager.selectedDisplay {
                    HStack(alignment: .top, spacing: 12) {
                        MonitorGlyph(isTarget: display.strategy.isSpecialized)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 7) {
                                Text(display.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)

                                Text(display.strategy.matchSource.title)
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(
                                        display.strategy.isSpecialized
                                            ? Color.panel
                                            : Color.secondaryText
                                    )
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(
                                        display.strategy.isSpecialized
                                            ? Color.accentMint
                                            : Color.white.opacity(0.07)
                                    )
                                    .clipShape(Capsule())
                            }

                            Text(display.nativeSummary)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.secondaryText)

                            Text("VID \(hex(display.vendorID)) · PID \(hex(display.modelID))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color.tertiaryText)

                            Text(display.characteristics.summary)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color.accentMint.opacity(0.9))
                        }

                        Spacer()
                    }
                }
            }
        }
    }

    private var modeCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    SectionLabel(title: "分辨率", icon: "viewfinder")
                    Spacer()
                    Button("智能推荐") {
                        manager.chooseRecommendedMode()
                    }
                    .buttonStyle(InlineActionButtonStyle())
                }

                Picker(
                    "显示模式",
                    selection: $manager.activeProfile.preferredMode
                ) {
                    Text("保持当前").tag(Optional<DisplayModeDescriptor>.none)
                    ForEach(manager.selectedModes) { mode in
                        VStack(alignment: .leading) {
                            Text("\(mode.resolutionLabel) — \(mode.detailLabel)")
                        }
                        .tag(Optional(mode))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.white)

                if let mode = manager.activeProfile.preferredMode {
                    HStack(spacing: 8) {
                        MetricChip(
                            value: mode.resolutionLabel,
                            caption: "逻辑分辨率"
                        )
                        MetricChip(
                            value: mode.refreshRateLabel,
                            caption: "刷新率"
                        )
                        MetricChip(
                            value: mode.isHiDPI ? "开启" : "关闭",
                            caption: "HiDPI"
                        )
                    }
                }
            }
        }
    }

    private var colorCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionLabel(title: "软件色彩", icon: "sun.max.trianglebadge.exclamationmark")
                    Spacer()
                    Button {
                        manager.applyAutomaticMacColorRecommendation()
                    } label: {
                        HStack(spacing: 5) {
                            if manager.isGeneratingColorRecommendation {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("自动建议并应用")
                        }
                    }
                    .buttonStyle(InlineActionButtonStyle())
                    .disabled(manager.isGeneratingColorRecommendation)
                }

                if let recommendation = manager.macColorRecommendation {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Color.accentMint)
                            Text(recommendation.title)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(recommendation.policyTitle)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Color.accentMint)
                        }

                        Text(recommendation.detail)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Color.accentMint.opacity(0.075))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.accentMint.opacity(0.18), lineWidth: 1)
                    }
                }

                HStack(spacing: 8) {
                    ForEach(ColorPreset.allCases) { preset in
                        PresetButton(
                            preset: preset,
                            isSelected: manager.activeProfile.colorPreset == preset
                        ) {
                            manager.applyPreset(preset)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label("色域目标", systemImage: "paintpalette.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.secondaryText)
                        Spacer()
                        Picker(
                            "色域目标",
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
                        .frame(maxWidth: 180)
                    }

                    Text(manager.activeProfile.colorGamutTarget.detail)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Label("ICC 色彩描述文件", systemImage: "circle.lefthalf.filled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondaryText)
                    Spacer()
                    Picker(
                        "ICC",
                        selection: Binding(
                            get: { manager.selectedColorProfileID },
                            set: { manager.selectColorProfile($0) }
                        )
                    ) {
                        ForEach(manager.availableColorProfiles) { profile in
                            Text(profile.title).tag(profile.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 190)
                }

                if let activeProfile = manager.activeColorProfile {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: colorProfileIcon(activeProfile.kind))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(colorProfileColor(activeProfile.kind))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("当前实际生效：\(activeProfile.title)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                            Text(activeProfile.detail)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Color.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(manager.colorProfileStatusMessage)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Color.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(9)
                    .background(Color.white.opacity(0.035))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                ControlSlider(
                    title: "软件亮度",
                    valueText: "\(Int(manager.activeProfile.softwareBrightness * 100))%",
                    icon: "sun.max.fill",
                    value: $manager.activeProfile.softwareBrightness,
                    range: 0.2...1.0,
                    onValueChanged: {
                        manager.previewSoftwareColor()
                    },
                    onEditingChanged: { editing in
                        if !editing { manager.applySoftwareColor() }
                    }
                )

                ControlSlider(
                    title: "色温",
                    valueText: "\(Int(manager.activeProfile.colorTemperature))K",
                    icon: "thermometer.medium",
                    value: $manager.activeProfile.colorTemperature,
                    range: 3500...6500,
                    onValueChanged: {
                        manager.previewSoftwareColor()
                    },
                    onEditingChanged: { editing in
                        if !editing { manager.applySoftwareColor() }
                    }
                )

                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(manager.selectedDisplayLUTSummary)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.tertiaryText)

                Button(
                    manager.isTestingSoftwareColor
                        ? "正在测试色彩通道…"
                        : "测试色彩通道（偏红 2 秒后自动恢复）"
                ) {
                    manager.runSoftwareColorDiagnostic()
                }
                .buttonStyle(InlineActionButtonStyle())
                .disabled(manager.isTestingSoftwareColor || manager.isVisualMatchActive)

                HStack {
                    Button("自动寻色 / 校色仪…") {
                        showCalibrationWindow()
                    }
                    .buttonStyle(InlineActionButtonStyle())

                    Spacer()

                    Button("恢复系统色彩") {
                        manager.restoreSystemColor()
                    }
                    .buttonStyle(InlineActionButtonStyle())
                }
            }
        }
    }

    private func colorProfileIcon(
        _ kind: ColorProfileDescriptor.Kind
    ) -> String {
        switch kind {
        case .appleDisplayP3:
            return "apple.logo"
        case .sRGBTarget:
            return "circle.grid.cross.fill"
        case .macMatched:
            return "laptopcomputer.and.arrow.down"
        case .measured:
            return "sensor.tag.radiowaves.forward.fill"
        case .calibrated:
            return "checkmark.seal.fill"
        case .factory:
            return "display"
        case .sRGB:
            return "circle.hexagongrid.fill"
        }
    }

    private func showCalibrationWindow() {
        calibrationWindow.show(
            displayManager: manager,
            argyllManager: argyllManager
        )
    }

    private func colorProfileColor(
        _ kind: ColorProfileDescriptor.Kind
    ) -> Color {
        switch kind {
        case .appleDisplayP3, .sRGBTarget, .macMatched, .measured, .calibrated:
            return Color.accentMint
        case .factory, .sRGB:
            return Color.secondaryText
        }
    }

    private var hardwareColorCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionLabel(title: "DDC/CI 硬件色彩", icon: "slider.horizontal.3")
                    Spacer()
                    HStack(spacing: 5) {
                        Circle()
                            .fill(ddcStatusColor)
                            .frame(width: 6, height: 6)
                        Text(manager.ddcStatus.title)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.secondaryText)
                    }
                }

                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: ddcMappingStatusIcon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ddcMappingStatusColor)
                        .frame(width: 17)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(manager.ddcMappingStatus.title)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                            Text(manager.ddcMappingStatus.isWriteSafe ? "允许写入" : "禁止写入")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(
                                    manager.ddcMappingStatus.isWriteSafe
                                        ? Color.accentMint
                                        : Color.orange
                                )
                        }
                        Text(manager.ddcMappingStatus.detail)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()
                }
                .padding(10)
                .background(ddcMappingStatusColor.opacity(0.075))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if let policy = manager.selectedTuningPolicy {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: policy.isSpecialized ? "display.badge.checkmark" : "shield.lefthalf.filled")
                            .foregroundStyle(policy.isSpecialized ? Color.accentMint : Color.secondaryText)
                            .frame(width: 17)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(policy.title)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                            Text(policy.matchSource.title)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(
                                    policy.isSpecialized
                                        ? Color.accentMint
                                        : Color.tertiaryText
                                )
                            Text(policy.detail)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Color.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Toggle(
                    "写入显示器硬件参数",
                    isOn: $manager.activeProfile.applyHardwareControls
                )
                .font(.system(size: 11, weight: .semibold))
                .toggleStyle(.switch)
                .tint(Color.accentMint)
                .disabled(!manager.canWriteDDC)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ],
                    spacing: 7
                ) {
                    ForEach(DDCFeature.allCases, id: \.self) { feature in
                        ddcFeatureBadge(feature)
                    }
                }

                ControlSlider(
                    title: "硬件亮度",
                    valueText: percent(manager.activeProfile.hardwareBrightness),
                    icon: "sun.max",
                    value: $manager.activeProfile.hardwareBrightness,
                    range: 0...1,
                    onValueChanged: {},
                    onEditingChanged: { editing in
                        if !editing {
                            manager.applyHardwareControls(brightnessOnly: true)
                        }
                    }
                )
                .disabled(
                    !manager.canWriteDDCFeature(.brightness) ||
                        !manager.activeProfile.applyHardwareControls
                )

                ControlSlider(
                    title: "硬件对比度",
                    valueText: percent(manager.activeProfile.hardwareContrast),
                    icon: "circle.lefthalf.filled",
                    value: $manager.activeProfile.hardwareContrast,
                    range: 0...1,
                    onValueChanged: {},
                    onEditingChanged: { editing in
                        if !editing {
                            manager.applyHardwareControls(features: [.contrast])
                        }
                    }
                )
                .disabled(
                    !manager.canWriteDDCFeature(.contrast) ||
                        !manager.activeProfile.applyHardwareControls
                )

                VStack(spacing: 9) {
                    GainSlider(
                        title: "R",
                        color: .red,
                        value: $manager.activeProfile.redGain
                    )
                    .disabled(
                        !manager.canWriteDDCFeature(.redGain) ||
                            !manager.activeProfile.applyHardwareControls
                    )
                    GainSlider(
                        title: "G",
                        color: Color.accentMint,
                        value: $manager.activeProfile.greenGain
                    )
                    .disabled(
                        !manager.canWriteDDCFeature(.greenGain) ||
                            !manager.activeProfile.applyHardwareControls
                    )
                    GainSlider(
                        title: "B",
                        color: .blue,
                        value: $manager.activeProfile.blueGain
                    )
                    .disabled(
                        !manager.canWriteDDCFeature(.blueGain) ||
                            !manager.activeProfile.applyHardwareControls
                    )
                }
                .onChange(of: manager.activeProfile.redGain) { _ in
                    manager.persistProfile()
                }
                .onChange(of: manager.activeProfile.greenGain) { _ in
                    manager.persistProfile()
                }
                .onChange(of: manager.activeProfile.blueGain) { _ in
                    manager.persistProfile()
                }

                HStack {
                    Button("读取显示器") {
                        manager.probeDDC(adoptCurrentValues: true)
                    }
                    .buttonStyle(InlineActionButtonStyle())

                    Button("写入 RGB") {
                        manager.applyHardwareControls(
                            features: [.redGain, .greenGain, .blueGain]
                        )
                    }
                    .buttonStyle(InlineActionButtonStyle())
                    .disabled(
                        !manager.activeProfile.applyHardwareControls ||
                            ![
                                DDCFeature.redGain,
                                .greenGain,
                                .blueGain
                            ].contains(where: manager.canWriteDDCFeature)
                    )

                    Spacer()

                    if manager.isApplyingHardware {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    private var automationCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionLabel(title: "自动化", icon: "clock.arrow.2.circlepath")

                AutomationToggle(
                    title: "连接时自动恢复",
                    subtitle: "重新接入当前显示器后应用其独立保存配置",
                    isOn: Binding(
                        get: { manager.activeProfile.autoApply },
                        set: { manager.setAutoApply($0) }
                    )
                )

                Divider()
                    .overlay(Color.white.opacity(0.07))

                AutomationToggle(
                    title: "登录时启动",
                    subtitle: loginItemManager.state.detail,
                    isOn: Binding(
                        get: { loginItemManager.state.isEnabled },
                        set: { loginItemManager.setEnabled($0) }
                    )
                )

                Divider()
                    .overlay(Color.white.opacity(0.07))

                AutomationToggle(
                    title: "日夜自动切换",
                    subtitle: "白天 6500K，夜间 4200K 并降低硬件亮度",
                    isOn: Binding(
                        get: { manager.automationSettings.scheduleEnabled },
                        set: { manager.setScheduleEnabled($0) }
                    )
                )

                if manager.automationSettings.scheduleEnabled {
                    HStack(spacing: 10) {
                        TimePickerChip(
                            title: "日间开始",
                            icon: "sunrise.fill",
                            hour: Binding(
                                get: {
                                    manager.automationSettings.dayStartMinutes / 60
                                },
                                set: { manager.setDayStartHour($0) }
                            )
                        )

                        TimePickerChip(
                            title: "夜间开始",
                            icon: "moon.stars.fill",
                            hour: Binding(
                                get: {
                                    manager.automationSettings.nightStartMinutes / 60
                                },
                                set: { manager.setNightStartHour($0) }
                            )
                        )
                    }
                }
            }
        }
    }

    private var resolutionRollbackBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .foregroundStyle(Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("保留新的分辨率？")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(manager.rollbackSecondsRemaining ?? 0) 秒后自动恢复")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.secondaryText)
            }

            Spacer()

            Button("恢复") {
                manager.rollbackResolutionChange()
            }
            .buttonStyle(InlineActionButtonStyle())

            Button("保留") {
                manager.confirmResolutionChange()
            }
            .buttonStyle(PrimaryCompactButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.13))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.orange.opacity(0.3))
                .frame(height: 1)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(IconButtonStyle())
            .help("退出 DisplayTune")

            Button {
                manager.applyAll()
            } label: {
                HStack(spacing: 8) {
                    if manager.isApplying {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    Text("保存并应用")
                }
                .font(.system(size: 13, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 38)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(manager.isApplying || manager.selectedDisplay == nil)
        }
        .padding(14)
        .background(Color.panel.opacity(0.94))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Color.orange)
            Text("未发现显示器")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text("连接任意外接显示器后点击右上角刷新。")
                .font(.system(size: 12))
                .foregroundStyle(Color.secondaryText)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func ddcFeatureBadge(_ feature: DDCFeature) -> some View {
        let supported = manager.ddcCapabilities.supports(feature)
        return HStack(spacing: 5) {
            Image(systemName: supported ? "checkmark.circle.fill" : "minus.circle")
            Text(feature.title)
                .lineLimit(1)
        }
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(supported ? Color.accentMint : Color.tertiaryText)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(
            (supported ? Color.accentMint : Color.white)
                .opacity(supported ? 0.09 : 0.035)
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var background: some View {
        ZStack {
            Color.canvas
            LinearGradient(
                colors: [
                    Color.accentMint.opacity(0.06),
                    Color.clear,
                    Color.blue.opacity(0.04)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func hex(_ value: UInt32) -> String {
        String(format: "%04X", value)
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    private var ddcStatusColor: Color {
        switch manager.ddcStatus {
        case .supported: return Color.accentMint
        case .checking: return .orange
        case .unsupported, .failed: return .red
        }
    }

    private var ddcMappingStatusColor: Color {
        switch manager.ddcMappingStatus {
        case .registryMatched:
            return Color.accentMint
        case .singleDisplayFallback:
            return .orange
        case .checking:
            return .orange
        case .ambiguous, .unavailable:
            return .red
        }
    }

    private var ddcMappingStatusIcon: String {
        switch manager.ddcMappingStatus {
        case .registryMatched:
            return "link.badge.plus"
        case .singleDisplayFallback:
            return "exclamationmark.shield.fill"
        case .checking:
            return "arrow.triangle.2.circlepath"
        case .ambiguous:
            return "display.2"
        case .unavailable:
            return "link.badge.minus"
        }
    }
}

private struct PanelCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color.panel.opacity(0.82))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color.white.opacity(0.075), lineWidth: 1)
            }
    }
}

private struct SectionLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentMint)
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Color.secondaryText)
        }
    }
}

private struct MonitorGlyph: View {
    let isTarget: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(isTarget ? Color.accentMint : Color.secondaryText, lineWidth: 1.5)
                .frame(width: 52, height: 33)

            LinearGradient(
                colors: [
                    Color.accentMint.opacity(isTarget ? 0.24 : 0.07),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .frame(width: 48, height: 29)

            Rectangle()
                .fill(isTarget ? Color.accentMint : Color.secondaryText)
                .frame(width: 12, height: 1)
                .offset(y: 21)
        }
        .frame(width: 58, height: 48)
    }
}

private struct MetricChip: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(caption)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color.tertiaryText)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct PresetButton: View {
    let preset: ColorPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.title)
                    .font(.system(size: 11, weight: .bold))
                Text(preset.subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(isSelected ? Color.panel.opacity(0.7) : Color.tertiaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(isSelected ? Color.accentMint : Color.white.opacity(0.045))
            .foregroundStyle(isSelected ? Color.panel : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isSelected ? Color.accentMint : Color.white.opacity(0.06),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ControlSlider: View {
    let title: String
    let valueText: String
    let icon: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let onValueChanged: () -> Void
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.secondaryText)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.accentMint)
            }
            Slider(
                value: Binding(
                    get: { value },
                    set: {
                        value = $0
                        onValueChanged()
                    }
                ),
                in: range,
                onEditingChanged: onEditingChanged
            )
            .tint(Color.accentMint)
        }
    }
}

private struct GainSlider: View {
    let title: String
    let color: Color
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 9) {
            Text(title)
                .font(.system(size: 10, weight: .black, design: .rounded))
                .foregroundStyle(color)
                .frame(width: 14)

            Slider(value: $value, in: 0...1)
                .tint(color)

            Text("\(Int((value * 100).rounded()))")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.secondaryText)
                .frame(width: 25, alignment: .trailing)
        }
    }
}

private struct AutomationToggle: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.secondaryText)
                    .lineLimit(2)
            }
        }
        .toggleStyle(.switch)
        .tint(Color.accentMint)
    }
}

private struct TimePickerChip: View {
    let title: String
    let icon: String
    @Binding var hour: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.secondaryText)

            Picker(title, selection: $hour) {
                ForEach(0..<24, id: \.self) { value in
                    Text(String(format: "%02d:00", value)).tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(.white)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Color.accentMint : Color.secondaryText)
            .background(Color.white.opacity(configuration.isPressed ? 0.09 : 0.045))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct InlineActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(configuration.isPressed ? .white : Color.accentMint)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.accentMint.opacity(configuration.isPressed ? 0.2 : 0.09))
            .clipShape(Capsule())
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.panel)
            .background(
                LinearGradient(
                    colors: configuration.isPressed
                        ? [Color.accentMint.opacity(0.78), Color.accentMint.opacity(0.9)]
                        : [Color.accentMint, Color(red: 0.35, green: 0.95, blue: 0.73)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct PrimaryCompactButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.panel)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                configuration.isPressed
                    ? Color.accentMint.opacity(0.76)
                    : Color.accentMint
            )
            .clipShape(Capsule())
    }
}

private extension Color {
    static let canvas = Color(red: 0.045, green: 0.055, blue: 0.065)
    static let panel = Color(red: 0.075, green: 0.088, blue: 0.102)
    static let accentMint = Color(red: 0.49, green: 0.98, blue: 0.76)
    static let secondaryText = Color.white.opacity(0.66)
    static let tertiaryText = Color.white.opacity(0.39)
}
