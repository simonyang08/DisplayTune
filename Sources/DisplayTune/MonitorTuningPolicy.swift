import DisplayTuneCore
import Foundation

struct MonitorTuningPolicy: Equatable, Sendable {
    let title: String
    let isSpecialized: Bool
    let matchSource: MonitorStrategyMatchSource
    let defaultGamutTarget: ColorGamutTarget
    let preferredLogicalResolution: DisplayLogicalResolution?
    let recommendedDayBrightness: Double
    let recommendedNightBrightness: Double
    let automaticBrightnessRange: ClosedRange<Double>
    let ddcCommandDelayMicroseconds: UInt32
    let detail: String

    static func policy(for display: DisplayDevice) -> MonitorTuningPolicy {
        let strategy = display.strategy
        return MonitorTuningPolicy(
            title: strategy.title,
            isSpecialized: strategy.isSpecialized,
            matchSource: strategy.matchSource,
            defaultGamutTarget: strategy.defaultGamutTarget,
            preferredLogicalResolution: strategy.preferredLogicalResolution,
            recommendedDayBrightness: strategy.recommendedDayBrightness,
            recommendedNightBrightness: strategy.recommendedNightBrightness,
            automaticBrightnessRange: strategy.automaticBrightnessRange,
            ddcCommandDelayMicroseconds: strategy.ddcCommandDelayMicroseconds,
            detail: strategy.detail
        )
    }

    func recommendedBrightness(for phase: SchedulePhase) -> Double {
        let target = phase == .day
            ? recommendedDayBrightness
            : recommendedNightBrightness
        return min(
            max(target, automaticBrightnessRange.lowerBound),
            automaticBrightnessRange.upperBound
        )
    }
}

struct MacColorRecommendation: Equatable, Sendable {
    let title: String
    let detail: String
    let policyTitle: String
    let hardwareBrightness: Double?
    let preservesContrastAndGains: Bool
}
