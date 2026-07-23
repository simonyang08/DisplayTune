import Foundation

public struct DisplayModeDescriptor: Codable, Hashable, Identifiable, Sendable {
    public let ioDisplayModeID: Int32
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double

    public init(
        ioDisplayModeID: Int32,
        width: Int,
        height: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        refreshRate: Double
    ) {
        self.ioDisplayModeID = ioDisplayModeID
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
    }

    public var id: String {
        [
            String(ioDisplayModeID),
            "\(width)x\(height)",
            "\(pixelWidth)x\(pixelHeight)",
            String(format: "%.2f", refreshRate)
        ].joined(separator: "-")
    }

    public var isHiDPI: Bool {
        pixelWidth > width || pixelHeight > height
    }

    public var refreshRateLabel: String {
        guard refreshRate > 0 else { return "系统默认" }
        if abs(refreshRate.rounded() - refreshRate) < 0.01 {
            return "\(Int(refreshRate.rounded())) Hz"
        }
        return String(format: "%.2f Hz", refreshRate)
    }

    public var resolutionLabel: String {
        "\(width) × \(height)"
    }

    public var detailLabel: String {
        var details = [refreshRateLabel]
        if isHiDPI {
            details.append("HiDPI")
            details.append("渲染 \(pixelWidth)×\(pixelHeight)")
        }
        return details.joined(separator: " · ")
    }
}

public struct DisplayProfile: Codable, Equatable, Sendable {
    public var preferredMode: DisplayModeDescriptor?
    public var softwareBrightness: Double
    public var colorTemperature: Double
    public var autoApply: Bool
    public var colorPreset: ColorPreset
    public var hardwareBrightness: Double
    public var hardwareContrast: Double
    public var redGain: Double
    public var greenGain: Double
    public var blueGain: Double
    public var applyHardwareControls: Bool
    public var colorGamutTarget: ColorGamutTarget
    public var colorProfileMode: ColorProfileMode
    public var customColorProfilePath: String?

    public init(
        preferredMode: DisplayModeDescriptor? = nil,
        softwareBrightness: Double = 1,
        colorTemperature: Double = 6500,
        autoApply: Bool = false,
        colorPreset: ColorPreset = .standard,
        hardwareBrightness: Double = 0.68,
        hardwareContrast: Double = 0.73,
        redGain: Double = 1,
        greenGain: Double = 1,
        blueGain: Double = 1,
        applyHardwareControls: Bool = true,
        colorGamutTarget: ColorGamutTarget = .native,
        colorProfileMode: ColorProfileMode = .displayDefault,
        customColorProfilePath: String? = nil
    ) {
        self.preferredMode = preferredMode
        self.softwareBrightness = softwareBrightness
        self.colorTemperature = colorTemperature
        self.autoApply = autoApply
        self.colorPreset = colorPreset
        self.hardwareBrightness = hardwareBrightness
        self.hardwareContrast = hardwareContrast
        self.redGain = redGain
        self.greenGain = greenGain
        self.blueGain = blueGain
        self.applyHardwareControls = applyHardwareControls
        self.colorGamutTarget = colorGamutTarget
        self.colorProfileMode = colorProfileMode
        self.customColorProfilePath = customColorProfilePath
    }

    public static let `default` = DisplayProfile()

    private enum CodingKeys: String, CodingKey {
        case preferredMode
        case softwareBrightness
        case colorTemperature
        case autoApply
        case colorPreset
        case hardwareBrightness
        case hardwareContrast
        case redGain
        case greenGain
        case blueGain
        case applyHardwareControls
        case colorGamutTarget
        case colorProfileMode
        case customColorProfilePath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        preferredMode = try container.decodeIfPresent(
            DisplayModeDescriptor.self,
            forKey: .preferredMode
        )
        softwareBrightness = try container.decodeIfPresent(
            Double.self,
            forKey: .softwareBrightness
        ) ?? 1
        colorTemperature = try container.decodeIfPresent(
            Double.self,
            forKey: .colorTemperature
        ) ?? 6500
        autoApply = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoApply
        ) ?? false
        colorPreset = try container.decodeIfPresent(
            ColorPreset.self,
            forKey: .colorPreset
        ) ?? .standard
        hardwareBrightness = try container.decodeIfPresent(
            Double.self,
            forKey: .hardwareBrightness
        ) ?? 0.68
        hardwareContrast = try container.decodeIfPresent(
            Double.self,
            forKey: .hardwareContrast
        ) ?? 0.73
        redGain = try container.decodeIfPresent(Double.self, forKey: .redGain) ?? 1
        greenGain = try container.decodeIfPresent(Double.self, forKey: .greenGain) ?? 1
        blueGain = try container.decodeIfPresent(Double.self, forKey: .blueGain) ?? 1
        applyHardwareControls = try container.decodeIfPresent(
            Bool.self,
            forKey: .applyHardwareControls
        ) ?? true
        colorGamutTarget = try container.decodeIfPresent(
            ColorGamutTarget.self,
            forKey: .colorGamutTarget
        ) ?? .native
        colorProfileMode = try container.decodeIfPresent(
            ColorProfileMode.self,
            forKey: .colorProfileMode
        ) ?? .displayDefault
        customColorProfilePath = try container.decodeIfPresent(
            String.self,
            forKey: .customColorProfilePath
        )
    }
}

public enum ColorProfileMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case displayDefault
    case custom
    case sRGB

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .displayDefault: return "显示器默认"
        case .custom: return "色域目标 / Mac Match / 自定义 ICC"
        case .sRGB: return "系统 sRGB（兼容检查）"
        }
    }
}

public enum ColorPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case night
    case design

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: return "标准"
        case .night: return "夜间"
        case .design: return "设计"
        }
    }

    public var subtitle: String {
        switch self {
        case .standard: return "6500K · 中性色"
        case .night: return "4200K · 柔和暖色"
        case .design: return "D65 · 全亮度"
        }
    }

    public var brightness: Double {
        switch self {
        case .standard: return 1.0
        case .night: return 0.65
        case .design: return 1.0
        }
    }

    public var temperature: Double {
        switch self {
        case .standard, .design: return 6500
        case .night: return 4200
        }
    }
}

public struct AutomationSettings: Codable, Equatable, Sendable {
    public var scheduleEnabled: Bool
    public var dayStartMinutes: Int
    public var nightStartMinutes: Int

    public init(
        scheduleEnabled: Bool = false,
        dayStartMinutes: Int = 7 * 60,
        nightStartMinutes: Int = 21 * 60
    ) {
        self.scheduleEnabled = scheduleEnabled
        self.dayStartMinutes = dayStartMinutes
        self.nightStartMinutes = nightStartMinutes
    }

    public static let `default` = AutomationSettings()
}

public enum SchedulePhase: String, Sendable {
    case day
    case night
}

public enum ScheduleEvaluator {
    public static func phase(
        minuteOfDay: Int,
        dayStartMinutes: Int,
        nightStartMinutes: Int
    ) -> SchedulePhase {
        let minute = normalizedMinute(minuteOfDay)
        let dayStart = normalizedMinute(dayStartMinutes)
        let nightStart = normalizedMinute(nightStartMinutes)

        if dayStart == nightStart {
            return .day
        }

        if dayStart < nightStart {
            return minute >= dayStart && minute < nightStart ? .day : .night
        }

        return minute >= dayStart || minute < nightStart ? .day : .night
    }

    private static func normalizedMinute(_ value: Int) -> Int {
        let day = 24 * 60
        return ((value % day) + day) % day
    }
}
