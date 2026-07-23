import DisplayTuneCore
import Foundation

private func require(
    _ condition: @autoclosure () -> Bool,
    _ message: String
) {
    guard condition() else {
        fputs("✗ \(message)\n", stderr)
        exit(1)
    }
    print("✓ \(message)")
}

private func mode(
    id: Int32,
    width: Int,
    height: Int,
    pixelWidth: Int,
    pixelHeight: Int,
    refreshRate: Double = 60
) -> DisplayModeDescriptor {
    DisplayModeDescriptor(
        ioDisplayModeID: id,
        width: width,
        height: height,
        pixelWidth: pixelWidth,
        pixelHeight: pixelHeight,
        refreshRate: refreshRate
    )
}

let neutral = ColorTemperature.rgbMultipliers(kelvin: 6500)
require(neutral.red == 1, "6500K red channel is exactly neutral")
require(neutral.green == 1, "6500K green channel is exactly neutral")
require(neutral.blue == 1, "6500K blue channel is exactly neutral")

let warm = ColorTemperature.rgbMultipliers(kelvin: 4200)
require(warm.red > warm.blue, "4200K keeps more red than blue")
require(warm.blue < neutral.blue, "4200K reduces the blue channel")

let preferred = mode(
    id: 42,
    width: 2560,
    height: 1440,
    pixelWidth: 5120,
    pixelHeight: 2880
)
let matchingCandidates = [
    mode(
        id: 7,
        width: 2560,
        height: 1440,
        pixelWidth: 5120,
        pixelHeight: 2880
    ),
    preferred
]
require(
    ModeSelection.matching(preferred, in: matchingCandidates)?.ioDisplayModeID == 42,
    "mode matching prefers the exact display mode ID"
)

let recommendationCandidates = [
    mode(
        id: 1,
        width: 3840,
        height: 2160,
        pixelWidth: 3840,
        pixelHeight: 2160
    ),
    mode(
        id: 2,
        width: 2560,
        height: 1440,
        pixelWidth: 5120,
        pixelHeight: 2880
    ),
    mode(
        id: 3,
        width: 1920,
        height: 1080,
        pixelWidth: 3840,
        pixelHeight: 2160
    )
]
require(
    ModeSelection.recommended4KMode(
        from: recommendationCandidates,
        current: nil
    )?.ioDisplayModeID == 2,
    "recommendation prefers HiDPI 2560 × 1440 at 60 Hz"
)

let fullHDModes = [
    mode(
        id: 10,
        width: 1920,
        height: 1080,
        pixelWidth: 1920,
        pixelHeight: 1080,
        refreshRate: 60
    ),
    mode(
        id: 11,
        width: 1920,
        height: 1080,
        pixelWidth: 1920,
        pixelHeight: 1080,
        refreshRate: 144
    ),
    mode(
        id: 12,
        width: 1280,
        height: 720,
        pixelWidth: 1920,
        pixelHeight: 1080,
        refreshRate: 60
    )
]
let fullHDCharacteristics = DisplayCharacteristics.analyze(modes: fullHDModes)
require(
    fullHDCharacteristics.displayClass == .fullHD,
    "display analysis classifies 1920 × 1080 panels as Full HD"
)
require(
    fullHDCharacteristics.isHighRefresh,
    "display analysis identifies high-refresh panels"
)
require(
    ModeSelection.recommendedMode(
        from: fullHDModes,
        current: fullHDModes[0],
        characteristics: fullHDCharacteristics
    )?.ioDisplayModeID == 11,
    "Full HD recommendation keeps native resolution and prefers high refresh"
)

let qhdModes = [
    mode(
        id: 20,
        width: 2560,
        height: 1440,
        pixelWidth: 2560,
        pixelHeight: 1440,
        refreshRate: 60
    ),
    mode(
        id: 21,
        width: 2560,
        height: 1440,
        pixelWidth: 2560,
        pixelHeight: 1440,
        refreshRate: 165
    )
]
let qhdCharacteristics = DisplayCharacteristics.analyze(modes: qhdModes)
require(
    qhdCharacteristics.displayClass == .qhd,
    "display analysis classifies 2560 × 1440 panels as QHD"
)
require(
    ModeSelection.recommendedMode(
        from: qhdModes,
        current: nil,
        characteristics: qhdCharacteristics
    )?.ioDisplayModeID == 21,
    "QHD recommendation preserves the native high-refresh mode"
)

let fourKModes = [
    mode(
        id: 30,
        width: 3840,
        height: 2160,
        pixelWidth: 3840,
        pixelHeight: 2160,
        refreshRate: 60
    ),
    mode(
        id: 31,
        width: 2560,
        height: 1440,
        pixelWidth: 5120,
        pixelHeight: 2880,
        refreshRate: 120
    ),
    mode(
        id: 32,
        width: 1920,
        height: 1080,
        pixelWidth: 3840,
        pixelHeight: 2160,
        refreshRate: 120
    )
]
let fourKCharacteristics = DisplayCharacteristics.analyze(modes: fourKModes)
require(
    fourKCharacteristics.displayClass == .uhd4K,
    "display analysis uses the largest 1× mode to identify a 4K panel"
)
require(
    ModeSelection.recommendedMode(
        from: fourKModes,
        current: fourKModes[0],
        characteristics: fourKCharacteristics
    )?.ioDisplayModeID == 31,
    "4K recommendation prefers a readable HiDPI mode while retaining high refresh"
)

let fiveKModes = [
    mode(
        id: 40,
        width: 5120,
        height: 2880,
        pixelWidth: 5120,
        pixelHeight: 2880,
        refreshRate: 60
    ),
    mode(
        id: 41,
        width: 2560,
        height: 1440,
        pixelWidth: 5120,
        pixelHeight: 2880,
        refreshRate: 60
    )
]
let fiveKCharacteristics = DisplayCharacteristics.analyze(modes: fiveKModes)
require(
    fiveKCharacteristics.displayClass == .fiveK,
    "display analysis classifies 5120 × 2880 panels as 5K"
)
require(
    ModeSelection.recommendedMode(
        from: fiveKModes,
        current: nil,
        characteristics: fiveKCharacteristics
    )?.ioDisplayModeID == 41,
    "5K recommendation prefers pixel-doubled 2560 × 1440"
)

let ultrawideModes = [
    mode(
        id: 50,
        width: 3440,
        height: 1440,
        pixelWidth: 3440,
        pixelHeight: 1440,
        refreshRate: 60
    ),
    mode(
        id: 51,
        width: 3440,
        height: 1440,
        pixelWidth: 3440,
        pixelHeight: 1440,
        refreshRate: 144
    ),
    mode(
        id: 52,
        width: 2560,
        height: 1080,
        pixelWidth: 3440,
        pixelHeight: 1440,
        refreshRate: 144
    )
]
let ultrawideCharacteristics = DisplayCharacteristics.analyze(modes: ultrawideModes)
require(
    ultrawideCharacteristics.displayClass == .ultrawide,
    "display analysis classifies 21:9 monitors as ultrawide"
)
require(
    ModeSelection.recommendedMode(
        from: ultrawideModes,
        current: nil,
        characteristics: ultrawideCharacteristics
    )?.ioDisplayModeID == 51,
    "ultrawide recommendation preserves aspect ratio, native workspace, and refresh rate"
)

let vgStrategy = MonitorStrategyCatalog.resolve(
    identity: DisplayIdentity(
        vendorID: 0x5A63,
        modelID: 0x453F,
        name: "VG2481-4K"
    ),
    characteristics: fourKCharacteristics
)
require(
    vgStrategy.id == "vg2481-4k" &&
        vgStrategy.matchSource == .vendorAndModel &&
        vgStrategy.defaultGamutTarget == .displayP3 &&
        vgStrategy.preferredLogicalResolution
            == DisplayLogicalResolution(width: 2560, height: 1440),
    "strategy catalog resolves the VG2481-4K specialized policy"
)

let vgNameFallbackStrategy = MonitorStrategyCatalog.resolve(
    identity: DisplayIdentity(
        vendorID: 0,
        modelID: 0,
        name: "VG2481-4K through compatibility adapter"
    ),
    characteristics: fourKCharacteristics
)
require(
    vgNameFallbackStrategy.id == "vg2481-4k" &&
        vgNameFallbackStrategy.matchSource == .modelName,
    "strategy catalog falls back to model-name matching when EDID IDs are unavailable"
)

let researchedMonitorSamples: [
    (vendorID: UInt32, modelID: UInt32, name: String, strategyID: String)
] = [
    (0x10AC, 0x426A, "Dell U2723QE", "dell-u2723qe"),
    (0x1E6D, 0x5B74, "LG UltraFine", "lg-ultrafine"),
    (0x1C54, 0x2800, "GIGABYTE M28U", "gigabyte-m28u"),
    (0x09D1, 0x8038, "BenQ PD2725U", "benq-pd2725u"),
    (0x06B3, 0x2768, "ASUS PA279CV", "asus-pa279cv"),
    (0x4C2D, 0x7232, "Samsung Odyssey G70B", "samsung-odyssey-g70b"),
    (0x05E3, 0xB326, "AOC Q27G3XMN", "aoc-q27g3xmn"),
    (0x410C, 0xC254, "Philips 279M1RV", "philips-279m1rv"),
    (0x5A63, 0x073D, "ViewSonic VP2786-4K", "viewsonic-vp2786-4k"),
    (0x220E, 0x36D4, "HP Z27k G3", "hp-z27k-g3"),
    (0x30AE, 0x62CB, "Lenovo P27u-20", "lenovo-p27u-20"),
    (0x3669, 0x5CC2, "MSI MAG274UPF", "msi-mag274upf"),
    (0x0472, 0x0A8B, "Acer XV275K P3", "acer-xv275k-p3"),
]

for sample in researchedMonitorSamples {
    let strategy = MonitorStrategyCatalog.resolve(
        identity: DisplayIdentity(
            vendorID: sample.vendorID,
            modelID: sample.modelID,
            name: sample.name
        ),
        characteristics: fourKCharacteristics
    )
    require(
        strategy.id == sample.strategyID &&
            strategy.matchSource == .vendorAndModel,
        "strategy catalog resolves researched EDID record for \(sample.name)"
    )
}

let researchedNameFallbackStrategy = MonitorStrategyCatalog.resolve(
    identity: DisplayIdentity(
        vendorID: 0,
        modelID: 0,
        name: "BenQ PD2705U through USB-C dock"
    ),
    characteristics: fourKCharacteristics
)
require(
    researchedNameFallbackStrategy.id == "benq-pd2705u" &&
        researchedNameFallbackStrategy.matchSource == .modelName,
    "researched model strategy keeps a name fallback for non-transparent adapters"
)

let genericStrategy = MonitorStrategyCatalog.resolve(
    identity: DisplayIdentity(
        vendorID: 0x10AC,
        modelID: 0xA0C8,
        name: "Generic 3440x1440"
    ),
    characteristics: ultrawideCharacteristics
)
require(
    genericStrategy.id == "generic-ultrawide" &&
        genericStrategy.matchSource == .genericClass &&
        genericStrategy.defaultGamutTarget == .native,
    "strategy catalog falls back to an extensible generic class policy"
)

let partialDDCCapabilities = DDCCapabilities(
    supportedFeatures: [.brightness, .redGain, .blueGain]
)
require(
    partialDDCCapabilities.supports(.brightness) &&
        !partialDDCCapabilities.supports(.contrast) &&
        partialDDCCapabilities.supports(.redGain) &&
        !partialDDCCapabilities.supports(.greenGain) &&
        partialDDCCapabilities.supports(.blueGain),
    "DDC capabilities preserve per-feature probe results"
)
require(
    partialDDCCapabilities.summary == "亮度、R Gain、B Gain",
    "DDC capability summary lists only verified VCP features"
)

require(
    ScheduleEvaluator.phase(
        minuteOfDay: 12 * 60,
        dayStartMinutes: 7 * 60,
        nightStartMinutes: 21 * 60
    ) == .day,
    "schedule selects the day profile at noon"
)
require(
    ScheduleEvaluator.phase(
        minuteOfDay: 23 * 60,
        dayStartMinutes: 7 * 60,
        nightStartMinutes: 21 * 60
    ) == .night,
    "schedule selects the night profile after 21:00"
)

let legacyProfileJSON = """
{
  "softwareBrightness": 0.9,
  "colorTemperature": 6500,
  "autoApply": true,
  "colorPreset": "standard"
}
""".data(using: .utf8)!
let migratedProfile = try JSONDecoder().decode(
    DisplayProfile.self,
    from: legacyProfileJSON
)
require(
    migratedProfile.hardwareBrightness == 0.68 &&
        migratedProfile.redGain == 1 &&
        migratedProfile.colorProfileMode == .displayDefault &&
        migratedProfile.colorGamutTarget == .native &&
        migratedProfile.customColorProfilePath == nil,
    "legacy saved profiles migrate to safe DDC, gamut, and ICC defaults"
)

let customProfileJSON = """
{
  "softwareBrightness": 1,
  "colorTemperature": 6500,
  "autoApply": false,
  "colorPreset": "standard",
  "colorProfileMode": "custom",
  "customColorProfilePath": "/Users/example/Library/ColorSync/Profiles/Calibrated.icc"
}
""".data(using: .utf8)!
let customProfile = try JSONDecoder().decode(
    DisplayProfile.self,
    from: customProfileJSON
)
require(
    customProfile.colorProfileMode == .custom &&
        customProfile.customColorProfilePath?.hasSuffix("Calibrated.icc") == true,
    "custom ICC profile selections persist with their file path"
)

print("All DisplayTune core checks passed.")
