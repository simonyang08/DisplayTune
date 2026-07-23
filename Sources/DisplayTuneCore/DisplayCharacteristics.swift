import Foundation

public enum DisplayHardwareClass: String, Codable, CaseIterable, Sendable {
    case fullHD
    case qhd
    case uhd4K
    case fiveK
    case ultrawide
    case unknown

    public var title: String {
        switch self {
        case .fullHD: return "1080p"
        case .qhd: return "1440p"
        case .uhd4K: return "4K"
        case .fiveK: return "5K"
        case .ultrawide: return "超宽屏"
        case .unknown: return "自定义分辨率"
        }
    }
}

public struct DisplayLogicalResolution: Codable, Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct DisplayCharacteristics: Codable, Equatable, Sendable {
    public let displayClass: DisplayHardwareClass
    public let nativeWidth: Int
    public let nativeHeight: Int
    public let aspectRatio: Double
    public let maximumRefreshRate: Double
    public let isHighRefresh: Bool

    public init(
        displayClass: DisplayHardwareClass,
        nativeWidth: Int,
        nativeHeight: Int,
        aspectRatio: Double,
        maximumRefreshRate: Double,
        isHighRefresh: Bool
    ) {
        self.displayClass = displayClass
        self.nativeWidth = nativeWidth
        self.nativeHeight = nativeHeight
        self.aspectRatio = aspectRatio
        self.maximumRefreshRate = maximumRefreshRate
        self.isHighRefresh = isHighRefresh
    }

    public static func analyze(
        modes: [DisplayModeDescriptor],
        current: DisplayModeDescriptor? = nil
    ) -> DisplayCharacteristics {
        let oneXModes = modes.filter {
            !$0.isHiDPI &&
                $0.width == $0.pixelWidth &&
                $0.height == $0.pixelHeight
        }
        let nativeCandidate = (oneXModes.isEmpty ? modes : oneXModes).max {
            pixelArea($0) < pixelArea($1)
        } ?? current

        let nativeWidth = nativeCandidate?.pixelWidth ?? current?.pixelWidth ?? 0
        let nativeHeight = nativeCandidate?.pixelHeight ?? current?.pixelHeight ?? 0
        let longEdge = max(nativeWidth, nativeHeight)
        let shortEdge = min(nativeWidth, nativeHeight)
        let aspectRatio = shortEdge > 0
            ? Double(longEdge) / Double(shortEdge)
            : 0
        let maximumRefreshRate = modes
            .map(\.refreshRate)
            .filter { $0 > 0 }
            .max() ?? current?.refreshRate ?? 0

        let displayClass: DisplayHardwareClass
        if aspectRatio >= 2.05, longEdge >= 2_500 {
            displayClass = .ultrawide
        } else if longEdge >= 5_000, shortEdge >= 2_700 {
            displayClass = .fiveK
        } else if longEdge >= 3_800, shortEdge >= 2_100 {
            displayClass = .uhd4K
        } else if longEdge >= 2_500, shortEdge >= 1_350 {
            displayClass = .qhd
        } else if longEdge >= 1_900, shortEdge >= 1_000 {
            displayClass = .fullHD
        } else {
            displayClass = .unknown
        }

        return DisplayCharacteristics(
            displayClass: displayClass,
            nativeWidth: nativeWidth,
            nativeHeight: nativeHeight,
            aspectRatio: aspectRatio,
            maximumRefreshRate: maximumRefreshRate,
            isHighRefresh: maximumRefreshRate >= 100
        )
    }

    public var defaultLogicalResolution: DisplayLogicalResolution {
        switch displayClass {
        case .fullHD:
            return DisplayLogicalResolution(width: 1920, height: 1080)
        case .qhd:
            return DisplayLogicalResolution(width: 2560, height: 1440)
        case .uhd4K:
            return DisplayLogicalResolution(width: 2560, height: 1440)
        case .fiveK:
            return DisplayLogicalResolution(width: 2560, height: 1440)
        case .ultrawide:
            if nativeWidth >= 5_000, nativeHeight >= 2_000 {
                return DisplayLogicalResolution(
                    width: max(nativeWidth / 2, 1),
                    height: max(nativeHeight / 2, 1)
                )
            }
            return DisplayLogicalResolution(
                width: max(nativeWidth, 1),
                height: max(nativeHeight, 1)
            )
        case .unknown:
            return DisplayLogicalResolution(
                width: max(nativeWidth, 1),
                height: max(nativeHeight, 1)
            )
        }
    }

    public var summary: String {
        var parts = [displayClass.title]
        if nativeWidth > 0, nativeHeight > 0 {
            parts.append("\(nativeWidth)×\(nativeHeight)")
        }
        if isHighRefresh {
            parts.append("高刷新")
        }
        return parts.joined(separator: " · ")
    }

    private static func pixelArea(_ mode: DisplayModeDescriptor) -> Int64 {
        Int64(mode.pixelWidth) * Int64(mode.pixelHeight)
    }
}
