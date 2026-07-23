import Foundation

public enum ModeSelection {
    public static func matching(
        _ preferred: DisplayModeDescriptor,
        in candidates: [DisplayModeDescriptor]
    ) -> DisplayModeDescriptor? {
        if let exactID = candidates.first(where: {
            $0.ioDisplayModeID == preferred.ioDisplayModeID &&
            $0.width == preferred.width &&
            $0.height == preferred.height
        }) {
            return exactID
        }

        return candidates.min(by: {
            matchScore($0, preferred: preferred) < matchScore($1, preferred: preferred)
        })
    }

    public static func recommended4KMode(
        from candidates: [DisplayModeDescriptor],
        current: DisplayModeDescriptor?
    ) -> DisplayModeDescriptor? {
        recommendedMode(
            from: candidates,
            current: current,
            characteristics: DisplayCharacteristics(
                displayClass: .uhd4K,
                nativeWidth: 3840,
                nativeHeight: 2160,
                aspectRatio: 16.0 / 9.0,
                maximumRefreshRate: candidates
                    .map(\.refreshRate)
                    .filter { $0 > 0 }
                    .max() ?? 60,
                isHighRefresh: candidates.contains { $0.refreshRate >= 100 }
            ),
            preferredLogicalResolution: DisplayLogicalResolution(
                width: 2560,
                height: 1440
            )
        )
    }

    public static func recommendedMode(
        from candidates: [DisplayModeDescriptor],
        current: DisplayModeDescriptor?,
        characteristics: DisplayCharacteristics,
        preferredLogicalResolution: DisplayLogicalResolution? = nil
    ) -> DisplayModeDescriptor? {
        guard !candidates.isEmpty else { return current }

        let desktopCandidates = candidates.filter {
            min($0.width, $0.height) >= 720 &&
                ($0.refreshRate == 0 || $0.refreshRate >= 50)
        }
        let source = desktopCandidates.isEmpty ? candidates : desktopCandidates
        let target = preferredLogicalResolution ??
            characteristics.defaultLogicalResolution

        return source.min {
            recommendationScore(
                $0,
                current: current,
                characteristics: characteristics,
                target: target
            ) <
                recommendationScore(
                    $1,
                    current: current,
                    characteristics: characteristics,
                    target: target
                )
        }
    }

    private static func matchScore(
        _ candidate: DisplayModeDescriptor,
        preferred: DisplayModeDescriptor
    ) -> Double {
        let logicalDelta =
            abs(Double(candidate.width - preferred.width)) +
            abs(Double(candidate.height - preferred.height))
        let pixelDelta =
            abs(Double(candidate.pixelWidth - preferred.pixelWidth)) * 0.2 +
            abs(Double(candidate.pixelHeight - preferred.pixelHeight)) * 0.2
        let refreshDelta = abs(candidate.refreshRate - preferred.refreshRate) * 20
        let densityPenalty = candidate.isHiDPI == preferred.isHiDPI ? 0.0 : 10_000
        return logicalDelta + pixelDelta + refreshDelta + densityPenalty
    }

    private static func recommendationScore(
        _ mode: DisplayModeDescriptor,
        current: DisplayModeDescriptor?,
        characteristics: DisplayCharacteristics,
        target: DisplayLogicalResolution
    ) -> Double {
        let logicalDelta =
            abs(Double(mode.width - target.width)) +
            abs(Double(mode.height - target.height))

        let nativeAspect = characteristics.aspectRatio
        let modeLongEdge = max(mode.width, mode.height)
        let modeShortEdge = min(mode.width, mode.height)
        let modeAspect = modeShortEdge > 0
            ? Double(modeLongEdge) / Double(modeShortEdge)
            : nativeAspect
        let aspectPenalty = abs(modeAspect - nativeAspect) * 20_000

        let prefersHiDPI =
            characteristics.displayClass == .uhd4K ||
            characteristics.displayClass == .fiveK ||
            (
                characteristics.displayClass == .ultrawide &&
                characteristics.nativeHeight >= 2_000
            )
        let densityPenalty = prefersHiDPI && !mode.isHiDPI ? 8_000.0 : 0
        let exactTargetBonus =
            mode.width == target.width && mode.height == target.height
                ? -5_000.0
                : 0

        let refreshPenalty: Double
        if mode.refreshRate == 0 {
            refreshPenalty = characteristics.maximumRefreshRate > 0 ? 500 : 0
        } else {
            refreshPenalty =
                abs(mode.refreshRate - characteristics.maximumRefreshRate) * 20
        }
        let highRefreshPenalty =
            characteristics.isHighRefresh && mode.refreshRate > 0 && mode.refreshRate < 100
                ? 4_000.0
                : 0

        let currentBonus = current?.id == mode.id ? -100.0 : 0
        return logicalDelta +
            aspectPenalty +
            densityPenalty +
            exactTargetBonus +
            refreshPenalty +
            highRefreshPenalty +
            currentBonus
    }
}
