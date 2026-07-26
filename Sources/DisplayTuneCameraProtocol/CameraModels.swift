import Foundation

public struct CameraRGB: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let black = CameraRGB(red: 0, green: 0, blue: 0)
    public static let white = CameraRGB(red: 1, green: 1, blue: 1)

    public var luminance: Double {
        red * 0.2126 + green * 0.7152 + blue * 0.0722
    }

    public var maximumComponent: Double {
        max(red, green, blue)
    }

    public var minimumComponent: Double {
        min(red, green, blue)
    }

    public func clamped(to range: ClosedRange<Double> = 0...1) -> CameraRGB {
        CameraRGB(
            red: min(max(red, range.lowerBound), range.upperBound),
            green: min(max(green, range.lowerBound), range.upperBound),
            blue: min(max(blue, range.lowerBound), range.upperBound)
        )
    }
}

public enum CameraCalibrationPatch:
    String,
    CaseIterable,
    Codable,
    Hashable,
    Identifiable,
    Sendable
{
    case black
    case shadow
    case middleGray
    case white
    case red
    case green
    case blue
    case cyan
    case magenta
    case yellow

    public var id: String { rawValue }

    public static let calibrationSequence: [CameraCalibrationPatch] = [
        .middleGray,
        .white,
        .shadow,
        .black,
        .red,
        .green,
        .blue,
        .cyan,
        .magenta,
        .yellow,
    ]

    public var title: String {
        switch self {
        case .black: return "黑场"
        case .shadow: return "暗部灰"
        case .middleGray: return "中性灰"
        case .white: return "高光白"
        case .red: return "红色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .cyan: return "青色"
        case .magenta: return "品红"
        case .yellow: return "黄色"
        }
    }

    public var nominalRGB: CameraRGB {
        switch self {
        case .black:
            return CameraRGB(red: 0.02, green: 0.02, blue: 0.02)
        case .shadow:
            return CameraRGB(red: 0.18, green: 0.18, blue: 0.18)
        case .middleGray:
            return CameraRGB(red: 0.50, green: 0.50, blue: 0.50)
        case .white:
            return CameraRGB(red: 0.92, green: 0.92, blue: 0.92)
        case .red:
            return CameraRGB(red: 0.78, green: 0.10, blue: 0.08)
        case .green:
            return CameraRGB(red: 0.10, green: 0.72, blue: 0.18)
        case .blue:
            return CameraRGB(red: 0.08, green: 0.18, blue: 0.78)
        case .cyan:
            return CameraRGB(red: 0.10, green: 0.70, blue: 0.72)
        case .magenta:
            return CameraRGB(red: 0.72, green: 0.12, blue: 0.70)
        case .yellow:
            return CameraRGB(red: 0.76, green: 0.72, blue: 0.10)
        }
    }

    public var isNeutral: Bool {
        switch self {
        case .black, .shadow, .middleGray, .white:
            return true
        case .red, .green, .blue, .cyan, .magenta, .yellow:
            return false
        }
    }
}

public struct CameraVisualCalibration: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var luminance: Double
    public var gamma: Double

    public init(
        red: Double = 1,
        green: Double = 1,
        blue: Double = 1,
        luminance: Double = 1,
        gamma: Double = 1
    ) {
        self.red = red
        self.green = green
        self.blue = blue
        self.luminance = luminance
        self.gamma = gamma
    }

    public static let neutral = CameraVisualCalibration()
}

public struct CameraMeasurementQuality: Codable, Equatable, Sendable {
    public enum Level: String, Codable, Sendable {
        case excellent
        case usable
        case poor
    }

    public var level: Level
    public var score: Double
    public var standardDeviation: Double
    public var clippedFraction: Double
    public var darkFraction: Double

    public init(
        level: Level,
        score: Double,
        standardDeviation: Double,
        clippedFraction: Double,
        darkFraction: Double
    ) {
        self.level = level
        self.score = score
        self.standardDeviation = standardDeviation
        self.clippedFraction = clippedFraction
        self.darkFraction = darkFraction
    }

    public static let excellent = CameraMeasurementQuality(
        level: .excellent,
        score: 1,
        standardDeviation: 0,
        clippedFraction: 0,
        darkFraction: 0
    )
}

public struct CameraFrameSample: Codable, Equatable, Sendable {
    public var rgb: CameraRGB
    public var standardDeviation: Double
    public var clippedFraction: Double
    public var darkFraction: Double
    public var depthMeters: Double?
    public var capturedAt: Date

    public init(
        rgb: CameraRGB,
        standardDeviation: Double,
        clippedFraction: Double,
        darkFraction: Double,
        depthMeters: Double?,
        capturedAt: Date
    ) {
        self.rgb = rgb
        self.standardDeviation = standardDeviation
        self.clippedFraction = clippedFraction
        self.darkFraction = darkFraction
        self.depthMeters = depthMeters
        self.capturedAt = capturedAt
    }

    public var quality: CameraMeasurementQuality {
        let noisePenalty = min(max(standardDeviation / 0.10, 0), 1)
        let clippingPenalty = min(max(clippedFraction / 0.10, 0), 1)
        let darknessPenalty = min(max(darkFraction / 0.45, 0), 1)
        let score = min(
            max(
                1
                    - noisePenalty * 0.45
                    - clippingPenalty * 0.45
                    - darknessPenalty * 0.10,
                0
            ),
            1
        )
        let level: CameraMeasurementQuality.Level
        if clippedFraction > 0.08 || standardDeviation > 0.08 || score < 0.45 {
            level = .poor
        } else if score < 0.78 {
            level = .usable
        } else {
            level = .excellent
        }
        return CameraMeasurementQuality(
            level: level,
            score: score,
            standardDeviation: standardDeviation,
            clippedFraction: clippedFraction,
            darkFraction: darkFraction
        )
    }
}

public struct CameraPatchMeasurement: Codable, Equatable, Sendable {
    public var patch: CameraCalibrationPatch
    public var rgb: CameraRGB
    public var quality: CameraMeasurementQuality
    public var depthMeters: Double?

    public init(
        patch: CameraCalibrationPatch,
        rgb: CameraRGB,
        quality: CameraMeasurementQuality,
        depthMeters: Double? = nil
    ) {
        self.patch = patch
        self.rgb = rgb
        self.quality = quality
        self.depthMeters = depthMeters
    }
}

public enum CameraFrameAggregator {
    public static func aggregate(
        _ samples: [CameraFrameSample],
        patch: CameraCalibrationPatch
    ) -> CameraPatchMeasurement? {
        guard !samples.isEmpty else { return nil }
        let count = Double(samples.count)
        let rgb = CameraRGB(
            red: samples.reduce(0) { $0 + $1.rgb.red } / count,
            green: samples.reduce(0) { $0 + $1.rgb.green } / count,
            blue: samples.reduce(0) { $0 + $1.rgb.blue } / count
        )
        let standardDeviation =
            samples.reduce(0) { $0 + $1.standardDeviation } / count
        let clippedFraction =
            samples.reduce(0) { $0 + $1.clippedFraction } / count
        let darkFraction =
            samples.reduce(0) { $0 + $1.darkFraction } / count
        let depthValues = samples.compactMap(\.depthMeters)
        let depth = depthValues.isEmpty
            ? nil
            : depthValues.reduce(0, +) / Double(depthValues.count)
        let frame = CameraFrameSample(
            rgb: rgb,
            standardDeviation: standardDeviation,
            clippedFraction: clippedFraction,
            darkFraction: darkFraction,
            depthMeters: depth,
            capturedAt: samples.last?.capturedAt ?? Date()
        )
        return CameraPatchMeasurement(
            patch: patch,
            rgb: rgb,
            quality: frame.quality,
            depthMeters: depth
        )
    }
}
