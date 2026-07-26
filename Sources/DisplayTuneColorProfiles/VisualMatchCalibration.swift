import Foundation
import DisplayTuneCameraProtocol

public struct VisualMatchCalibration: Codable, Equatable, Sendable {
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

    public static let neutral = VisualMatchCalibration()

    public init(camera: CameraVisualCalibration) {
        self.init(
            red: camera.red,
            green: camera.green,
            blue: camera.blue,
            luminance: camera.luminance,
            gamma: camera.gamma
        )
    }

    public var normalizedChannelScales: (red: Double, green: Double, blue: Double) {
        let safeRed = clamped(red, 0.25...2)
        let safeGreen = clamped(green, 0.25...2)
        let safeBlue = clamped(blue, 0.25...2)
        let peak = max(safeRed, safeGreen, safeBlue, 1)
        let safeLuminance = clamped(luminance, 0.2...1)
        return (
            safeRed / peak * safeLuminance,
            safeGreen / peak * safeLuminance,
            safeBlue / peak * safeLuminance
        )
    }

    public func adjustedValue(
        _ input: Double,
        channelScale: Double
    ) -> Double {
        let safeInput = clamped(input, 0...1)
        let safeGamma = clamped(gamma, 0.5...1.8)
        return clamped(pow(safeInput, safeGamma) * channelScale, 0...1)
    }

    public func table(sampleCount: Int = 256) -> (
        red: [UInt16],
        green: [UInt16],
        blue: [UInt16]
    ) {
        let count = max(sampleCount, 2)
        let scales = normalizedChannelScales
        func channel(_ scale: Double) -> [UInt16] {
            (0..<count).map { index in
                let input = Double(index) / Double(count - 1)
                let output = adjustedValue(input, channelScale: scale)
                return UInt16((output * Double(UInt16.max)).rounded())
            }
        }
        return (
            channel(scales.red),
            channel(scales.green),
            channel(scales.blue)
        )
    }

    private func clamped(
        _ value: Double,
        _ range: ClosedRange<Double>
    ) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
