import Foundation

public struct RGBMultipliers: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public enum ColorTemperature {
    /// Approximation based on the commonly used black-body temperature curve.
    /// The result is intended for a subtle desktop comfort filter, not calibration.
    public static func rgbMultipliers(kelvin: Double) -> RGBMultipliers {
        let clampedKelvin = min(max(kelvin, 1_000), 40_000)
        if abs(clampedKelvin - 6_500) < 0.5 {
            return RGBMultipliers(red: 1, green: 1, blue: 1)
        }

        let raw = rawMultipliers(kelvin: clampedKelvin)
        let neutral = rawMultipliers(kelvin: 6_500)

        return RGBMultipliers(
            red: normalize(raw.red, against: neutral.red),
            green: normalize(raw.green, against: neutral.green),
            blue: normalize(raw.blue, against: neutral.blue)
        )
    }

    private static func rawMultipliers(kelvin: Double) -> RGBMultipliers {
        let temperature = kelvin / 100

        let red: Double
        let green: Double
        let blue: Double

        if temperature <= 66 {
            red = 255
            green = 99.4708025861 * log(temperature) - 161.1195681661
            if temperature <= 19 {
                blue = 0
            } else {
                blue = 138.5177312231 * log(temperature - 10) - 305.0447927307
            }
        } else {
            red = 329.698727446 * pow(temperature - 60, -0.1332047592)
            green = 288.1221695283 * pow(temperature - 60, -0.0755148492)
            blue = 255
        }

        return RGBMultipliers(
            red: clamp(red) / 255,
            green: clamp(green) / 255,
            blue: clamp(blue) / 255
        )
    }

    private static func normalize(_ value: Double, against baseline: Double) -> Double {
        guard baseline > 0 else { return 1 }
        return min(max(value / baseline, 0), 1)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 255)
    }
}
