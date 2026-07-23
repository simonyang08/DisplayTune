import Foundation

public enum DDCFeature: UInt8, Codable, CaseIterable, Hashable, Sendable {
    case brightness = 0x10
    case contrast = 0x12
    case redGain = 0x16
    case greenGain = 0x18
    case blueGain = 0x1A

    public var title: String {
        switch self {
        case .brightness: return "亮度"
        case .contrast: return "对比度"
        case .redGain: return "R Gain"
        case .greenGain: return "G Gain"
        case .blueGain: return "B Gain"
        }
    }
}

public struct DDCCapabilities: Equatable, Sendable {
    public let supportedFeatures: Set<DDCFeature>

    public init(supportedFeatures: Set<DDCFeature> = []) {
        self.supportedFeatures = supportedFeatures
    }

    public func supports(_ feature: DDCFeature) -> Bool {
        supportedFeatures.contains(feature)
    }

    public var isEmpty: Bool {
        supportedFeatures.isEmpty
    }

    public var summary: String {
        let titles = DDCFeature.allCases.compactMap {
            supports($0) ? $0.title : nil
        }
        return titles.isEmpty ? "未探测到可用 VCP 参数" : titles.joined(separator: "、")
    }
}
