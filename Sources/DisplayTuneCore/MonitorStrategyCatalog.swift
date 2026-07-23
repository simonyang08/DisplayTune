import Foundation

public enum ColorGamutTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case native
    case sRGB
    case displayP3

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .native: return "面板原生色域"
        case .sRGB: return "sRGB"
        case .displayP3: return "Display P3"
        }
    }

    public var detail: String {
        switch self {
        case .native:
            return "保留原厂 ICC 的面板原色，采用 macOS SDR 曲线"
        case .sRGB:
            return "适合网页、办公和以 sRGB 为目标的内容"
        case .displayP3:
            return "适合原生色域接近 P3 的广色域显示器"
        }
    }
}

public struct DisplayIdentity: Equatable, Sendable {
    public let vendorID: UInt32
    public let modelID: UInt32
    public let name: String

    public init(vendorID: UInt32, modelID: UInt32, name: String) {
        self.vendorID = vendorID
        self.modelID = modelID
        self.name = name
    }
}

public enum MonitorStrategyMatchSource: String, Codable, Sendable {
    case vendorAndModel
    case modelName
    case genericClass

    public var title: String {
        switch self {
        case .vendorAndModel: return "VID/PID 型号策略"
        case .modelName: return "型号名称策略"
        case .genericClass: return "通用类型策略"
        }
    }
}

public struct ResolvedMonitorStrategy: Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let matchSource: MonitorStrategyMatchSource
    public let defaultGamutTarget: ColorGamutTarget
    public let preferredLogicalResolution: DisplayLogicalResolution?
    public let recommendedDayBrightness: Double
    public let recommendedNightBrightness: Double
    public let automaticBrightnessRange: ClosedRange<Double>
    public let ddcCommandDelayMicroseconds: UInt32
    public let isSpecialized: Bool

    public init(
        id: String,
        title: String,
        detail: String,
        matchSource: MonitorStrategyMatchSource,
        defaultGamutTarget: ColorGamutTarget,
        preferredLogicalResolution: DisplayLogicalResolution?,
        recommendedDayBrightness: Double,
        recommendedNightBrightness: Double,
        automaticBrightnessRange: ClosedRange<Double>,
        ddcCommandDelayMicroseconds: UInt32,
        isSpecialized: Bool
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.matchSource = matchSource
        self.defaultGamutTarget = defaultGamutTarget
        self.preferredLogicalResolution = preferredLogicalResolution
        self.recommendedDayBrightness = recommendedDayBrightness
        self.recommendedNightBrightness = recommendedNightBrightness
        self.automaticBrightnessRange = automaticBrightnessRange
        self.ddcCommandDelayMicroseconds = ddcCommandDelayMicroseconds
        self.isSpecialized = isSpecialized
    }
}

public enum MonitorStrategyCatalog {
    private struct Definition {
        let id: String
        let title: String
        let vendorID: UInt32?
        let modelIDs: Set<UInt32>
        let nameTokens: [String]
        let defaultGamutTarget: ColorGamutTarget
        let preferredLogicalResolution: DisplayLogicalResolution?
        let recommendedDayBrightness: Double
        let recommendedNightBrightness: Double
        let automaticBrightnessRange: ClosedRange<Double>
        let ddcCommandDelayMicroseconds: UInt32
        let detail: String
    }

    // Add verified or researched models here. VID/PID matching takes
    // precedence over the localized product name; name tokens are retained
    // for displays whose adapters do not expose stable EDID identifiers.
    // Community records never bypass the runtime per-feature DDC probe.
    private static let definitions: [Definition] = [
        Definition(
            id: "vg2481-4k",
            title: "VG2481-4K 专项策略",
            vendorID: 0x5A63,
            modelIDs: [0x453F],
            nameTokens: ["VG2481-4K", "VG2481"],
            defaultGamutTarget: .displayP3,
            preferredLogicalResolution: DisplayLogicalResolution(
                width: 2560,
                height: 1440
            ),
            recommendedDayBrightness: 0.65,
            recommendedNightBrightness: 0.32,
            automaticBrightnessRange: 0.20...0.78,
            ddcCommandDelayMicroseconds: 90_000,
            detail: "已验证 DDC 亮度、对比度和 RGB Gain；自动操作保留对比度与 RGB Gain。"
        ),
        communityModel(
            id: "dell-u2720q",
            title: "Dell U2720Q / U2720QM 型号策略",
            vendorID: 0x10AC,
            modelIDs: [
                0x41B0, 0x41B1, 0x41B3, 0x41B4, 0x41B5, 0x41B7,
                0x41B9, 0x41BA, 0x41BC, 0x41BD, 0x41BE, 0x41C0,
            ],
            nameTokens: ["U2720Q", "U2720QM"],
            detail: "公开 capabilities 记录包含亮度、对比度和 RGB Gain；OSD 建议按目标选择 sRGB 或 Custom Color，6500K，并关闭 HDR。"
        ),
        communityModel(
            id: "dell-u2723qe",
            title: "Dell U2723QE 型号策略",
            vendorID: 0x10AC,
            modelIDs: [0x4267, 0x426A, 0x426D, 0x4277, 0x4278, 0x4279],
            nameTokens: ["U2723QE"],
            detail: "已收录 HDMI、DP、USB-C 和 HDR/PBP 的 EDID 别名；DDC 数据库有亮度、对比度与色彩预设记录，RGB Gain 仍以逐项探测为准。"
        ),
        communityModel(
            id: "lg-ultrafine",
            title: "LG UltraFine 系列策略",
            vendorID: 0x1E6D,
            modelIDs: [0x5B10, 0x5B11, 0x5B74],
            nameTokens: ["LG UltraFine", "LG ULTRAFINE"],
            defaultGamutTarget: .displayP3,
            detail: "UltraFine 亮度通常由 macOS 通过 USB 控制，不能预设为标准 DDC；建议保留面板原生/Display P3，并关闭 Night Shift 与 HDR 后匹配。"
        ),
        communityModel(
            id: "gigabyte-m28u",
            title: "GIGABYTE M28U 型号策略",
            vendorID: 0x1C54,
            modelIDs: [0x2800],
            nameTokens: ["M28U"],
            detail: "4K 高刷型号；OSD 建议 SDR 下使用 sRGB 或 Custom、Gamma 2.2、Normal 色温，并关闭 HDR 与动态对比。VCP 必须逐项探测。"
        ),
        communityModel(
            id: "gigabyte-m32u",
            title: "GIGABYTE M32U 型号策略",
            vendorID: 0x1C54,
            modelIDs: [0x3204],
            nameTokens: ["M32U"],
            detail: "4K 高刷型号；优先保留高刷新率。OSD 建议 SDR 下使用 sRGB 或 Custom、Gamma 2.2、Normal 色温，VCP 必须逐项探测。"
        ),
        communityModel(
            id: "benq-pd2725u",
            title: "BenQ PD2725U 型号策略",
            vendorID: 0x09D1,
            modelIDs: [0x8038],
            nameTokens: ["PD2725U"],
            defaultGamutTarget: .displayP3,
            detail: "与 Mac 并排匹配可先用 M-book；受管线内容可改用 Display P3 或 sRGB。社区报告显示 DDC 功能可能按 VCP 分项缺失，必须逐项探测。"
        ),
        communityModel(
            id: "benq-pd2705u",
            title: "BenQ PD2705U 型号策略",
            vendorID: 0x09D1,
            modelIDs: [0x8039],
            nameTokens: ["PD2705U"],
            detail: "与 Mac 并排匹配可先用 M-book；网页与办公可使用 sRGB。关闭 HDR、低蓝光和动态对比后再进行 ICC 视觉校正。"
        ),
        communityModel(
            id: "asus-pa279cv",
            title: "ASUS ProArt PA279CV 型号策略",
            vendorID: 0x06B3,
            modelIDs: [0x2768],
            nameTokens: ["PA279CV"],
            detail: "OSD 建议按工作流选择 sRGB 或 Rec.709，Gamma 2.2、6500K；需要自行校正时使用 User 模式。预设模式可能锁定亮度或 RGB。"
        ),
        communityModel(
            id: "samsung-odyssey-g70b",
            title: "Samsung Odyssey G70B 型号策略",
            vendorID: 0x4C2D,
            modelIDs: [0x7231, 0x7232],
            nameTokens: ["Odyssey G70B", "G70B"],
            detail: "4K 高刷型号；SDR 校色时使用 Custom/Graphic 类模式，关闭 HDR、动态对比和护眼色温。DDC 在不同固件与输入间可能不同。"
        ),
        communityModel(
            id: "aoc-q27g3xmn",
            title: "AOC Q27G3XMN 型号策略",
            vendorID: 0x05E3,
            modelIDs: [0xB326],
            nameTokens: ["Q27G3XMN"],
            detail: "1440p 高刷 Mini-LED；SDR 匹配时使用 sRGB 或 User、Gamma 2.2、Normal 色温，并关闭 HDR/局部调光。部分样本不报告 capabilities，必须实读 VCP。"
        ),
        communityModel(
            id: "philips-279m1rv",
            title: "Philips 279M1RV 型号策略",
            vendorID: 0x410C,
            modelIDs: [0xC254],
            nameTokens: ["279M1RV"],
            detail: "4K 高刷型号；SDR 建议关闭 SmartImage/HDR，使用 sRGB 或 User、6500K、Gamma 2.2。DDC 只写入读取成功的项目。"
        ),
        communityModel(
            id: "viewsonic-vp2786-4k",
            title: "ViewSonic VP2786-4K 型号策略",
            vendorID: 0x5A63,
            modelIDs: [0x073D],
            nameTokens: ["VP2786-4K"],
            defaultGamutTarget: .displayP3,
            detail: "专业广色域型号；优先使用硬件校准结果。无校色仪时按内容选择 sRGB 或原生/P3，并关闭 HDR、低蓝光和动态对比。"
        ),
        communityModel(
            id: "hp-z27k-g3",
            title: "HP Z27k G3 型号策略",
            vendorID: 0x220E,
            modelIDs: [0x36D3, 0x36D4],
            nameTokens: ["Z27k G3"],
            detail: "4K sRGB 办公型号；OSD 建议使用 sRGB/Neutral，关闭 Low Blue Light 与动态对比，再由 ICC 完成白点和曲线校正。"
        ),
        communityModel(
            id: "lenovo-p27u-20",
            title: "Lenovo ThinkVision P27u-20 型号策略",
            vendorID: 0x30AE,
            modelIDs: [0x62CB],
            nameTokens: ["P27u-20"],
            defaultGamutTarget: .displayP3,
            detail: "广色域专业型号；按工作流选择 sRGB、Display P3/DCI-P3 或原生色域，6500K，并关闭 HDR 与护眼色温后校正。"
        ),
        communityModel(
            id: "msi-mag274upf",
            title: "MSI MAG274UPF 型号策略",
            vendorID: 0x3669,
            modelIDs: [0x5CC2],
            nameTokens: ["MAG274UPF"],
            detail: "4K 高刷广色域型号；SDR 建议使用 User/sRGB、Normal 色温和 Gamma 2.2，关闭 HDR 与动态增强，DDC 必须逐项探测。"
        ),
        communityModel(
            id: "acer-xv275k-p3",
            title: "Acer Nitro XV275K P3 型号策略",
            vendorID: 0x0472,
            modelIDs: [0x0A8B],
            nameTokens: ["XV275K P3", "XV275K"],
            detail: "4K 高刷 Mini-LED；SDR 匹配时使用 sRGB/User、Normal 色温和 Gamma 2.2，关闭 HDR、动态对比与局部调光。"
        )
    ]

    private static func communityModel(
        id: String,
        title: String,
        vendorID: UInt32,
        modelIDs: Set<UInt32>,
        nameTokens: [String],
        defaultGamutTarget: ColorGamutTarget = .native,
        detail: String
    ) -> Definition {
        Definition(
            id: id,
            title: title,
            vendorID: vendorID,
            modelIDs: modelIDs,
            nameTokens: nameTokens,
            defaultGamutTarget: defaultGamutTarget,
            preferredLogicalResolution: nil,
            recommendedDayBrightness: 0.60,
            recommendedNightBrightness: 0.28,
            automaticBrightnessRange: 0.15...0.80,
            ddcCommandDelayMicroseconds: 100_000,
            detail: "\(detail) 此记录来自公开 EDID/厂商资料，实际 VCP 支持仍以本机逐项探测结果为准。"
        )
    }

    public static func resolve(
        identity: DisplayIdentity,
        characteristics: DisplayCharacteristics
    ) -> ResolvedMonitorStrategy {
        if let exact = definitions.first(where: {
            guard let vendorID = $0.vendorID else { return false }
            return vendorID == identity.vendorID &&
                $0.modelIDs.contains(identity.modelID)
        }) {
            return resolved(exact, source: .vendorAndModel)
        }

        if let named = definitions.first(where: { definition in
            definition.nameTokens.contains { token in
                identity.name.localizedCaseInsensitiveContains(token)
            }
        }) {
            return resolved(named, source: .modelName)
        }

        let className = characteristics.displayClass.title
        let refreshDetail = characteristics.isHighRefresh
            ? "优先保留高刷新率；"
            : ""
        return ResolvedMonitorStrategy(
            id: "generic-\(characteristics.displayClass.rawValue.lowercased())",
            title: "\(className) 通用策略",
            detail: "\(refreshDetail)按原生像素、宽高比和可用 HiDPI 模式推荐分辨率；DDC 仅写入逐项探测成功的参数。",
            matchSource: .genericClass,
            defaultGamutTarget: .native,
            preferredLogicalResolution: characteristics.defaultLogicalResolution,
            recommendedDayBrightness: 0.68,
            recommendedNightBrightness: 0.32,
            automaticBrightnessRange: 0.15...0.85,
            ddcCommandDelayMicroseconds: 55_000,
            isSpecialized: false
        )
    }

    private static func resolved(
        _ definition: Definition,
        source: MonitorStrategyMatchSource
    ) -> ResolvedMonitorStrategy {
        ResolvedMonitorStrategy(
            id: definition.id,
            title: definition.title,
            detail: definition.detail,
            matchSource: source,
            defaultGamutTarget: definition.defaultGamutTarget,
            preferredLogicalResolution: definition.preferredLogicalResolution,
            recommendedDayBrightness: definition.recommendedDayBrightness,
            recommendedNightBrightness: definition.recommendedNightBrightness,
            automaticBrightnessRange: definition.automaticBrightnessRange,
            ddcCommandDelayMicroseconds: definition.ddcCommandDelayMicroseconds,
            isSpecialized: true
        )
    }
}
