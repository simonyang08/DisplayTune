import Foundation

public enum AutomaticVisualTuningPass:
    String,
    CaseIterable,
    Hashable,
    Identifiable,
    Sendable
{
    case coarse
    case medium
    case fine

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .coarse: return "粗调"
        case .medium: return "中调"
        case .fine: return "精调"
        }
    }

    public var detail: String {
        switch self {
        case .coarse:
            return "较大范围扫描 RGB、亮度和 Gamma"
        case .medium:
            return "围绕当前效果缩小扫描范围"
        case .fine:
            return "小幅变化，用于锁定最终效果"
        }
    }

    public var next: AutomaticVisualTuningPass {
        switch self {
        case .coarse: return .medium
        case .medium, .fine: return .fine
        }
    }

    fileprivate var amplitudes: (
        red: Double,
        green: Double,
        blue: Double,
        luminance: Double,
        gamma: Double
    ) {
        switch self {
        case .coarse:
            return (0.22, 0.14, 0.22, 0.16, 0.18)
        case .medium:
            return (0.10, 0.07, 0.10, 0.08, 0.09)
        case .fine:
            return (0.04, 0.03, 0.04, 0.035, 0.04)
        }
    }
}

/// Produces a smooth, deterministic multi-parameter search path around the
/// calibration visible when the scan begins. Different incommensurate rates
/// prevent RGB, luminance and gamma from repeatedly moving as one fixed preset.
public enum AutomaticVisualTuningEngine {
    public static func calibration(
        around anchor: VisualMatchCalibration,
        elapsed: TimeInterval,
        pass: AutomaticVisualTuningPass
    ) -> VisualMatchCalibration {
        let phase = max(elapsed, 0) * 0.82
        let amplitude = pass.amplitudes
        let redWave = sin(phase)
        let greenWave = sin(phase * 0.73) * cos(phase * 0.19 + 0.80)
        let blueWave = sin(phase * 1.17) * cos(phase * 0.13 + 2.10)
        let luminanceWave = sin(phase * 0.43) * cos(phase * 0.23 + 0.40)
        let gammaWave = sin(phase * 0.59) * cos(phase * 0.17 + 2.60)

        return VisualMatchCalibration(
            red: clamped(
                anchor.red + amplitude.red * redWave,
                to: 0.5...1.5
            ),
            green: clamped(
                anchor.green + amplitude.green * greenWave,
                to: 0.5...1.5
            ),
            blue: clamped(
                anchor.blue + amplitude.blue * blueWave,
                to: 0.5...1.5
            ),
            luminance: clamped(
                anchor.luminance + amplitude.luminance * luminanceWave,
                to: 0.35...1
            ),
            gamma: clamped(
                anchor.gamma + amplitude.gamma * gammaWave,
                to: 0.7...1.35
            )
        )
    }

    private static func clamped(
        _ value: Double,
        to range: ClosedRange<Double>
    ) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
