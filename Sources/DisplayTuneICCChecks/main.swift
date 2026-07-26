import ColorSync
import DisplayTuneCameraProtocol
import DisplayTuneColorProfiles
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

private func openProfile(_ url: URL) throws -> ColorSyncProfile {
    var error: Unmanaged<CFError>?
    guard let unmanaged = ColorSyncProfileCreateWithURL(url as CFURL, &error) else {
        throw error?.takeRetainedValue() ?? CocoaError(.fileReadCorruptFile)
    }
    return unmanaged.takeRetainedValue()
}

private func tag(_ signature: String, in profile: ColorSyncProfile) -> Data? {
    ColorSyncProfileCopyTag(profile, signature as CFString)
        .map { $0.takeRetainedValue() as Data }
}

let systemSRGBURL = URL(
    fileURLWithPath: "/System/Library/ColorSync/Profiles/sRGB Profile.icc"
)
let systemDisplayP3URL = URL(
    fileURLWithPath: "/System/Library/ColorSync/Profiles/Display P3.icc"
)
let outputDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
defer { try? FileManager.default.removeItem(at: outputDirectory) }

let appleDisplayP3Result = try AppleDisplayP3ProfileGenerator.generate(
    displayName: "VG2481-4K",
    outputDirectory: outputDirectory
)
require(
    appleDisplayP3Result.url.lastPathComponent
        == "DisplayTune Apple Display P3 - VG2481-4K.icc",
    "Apple Display P3 profile uses a stable per-display filename"
)
require(
    AppleDisplayP3ProfileGenerator.profileDescription(
        at: appleDisplayP3Result.url
    ) == "DisplayTune Apple Display P3 - VG2481-4K",
    "Apple Display P3 profile has an independent ColorSync description"
)
require(
    appleDisplayP3Result.isVerified,
    "ColorSync verifies the Apple Display P3 visual-target profile"
)

let systemDisplayP3 = try openProfile(systemDisplayP3URL)
let appleDisplayP3 = try openProfile(appleDisplayP3Result.url)
for signature in [
    "rXYZ", "gXYZ", "bXYZ",
    "wtpt", "chad",
    "rTRC", "gTRC", "bTRC"
] {
    require(
        tag(signature, in: appleDisplayP3)
            == tag(signature, in: systemDisplayP3),
        "\(signature) exactly matches the macOS Display P3 profile"
    )
}
require(
    tag("vcgt", in: appleDisplayP3)
        == MacMatchedProfileGenerator.identityVCGTTag(),
    "Apple Display P3 starts with an identity calibration curve"
)
require(
    AppleDisplayP3ProfileGenerator.profileFilename(
        displayName: "  VG2481/4K : Main  "
    ) == "DisplayTune Apple Display P3 - VG2481-4K - Main.icc",
    "Apple Display P3 filename sanitizes unsafe display-name characters"
)

let result = try MacMatchedProfileGenerator.generate(
    factoryProfileURL: systemSRGBURL,
    displayName: "VG2481-4K",
    outputDirectory: outputDirectory
)

require(
    result.url.lastPathComponent == "DisplayTune Mac Match - VG2481-4K.icc",
    "Mac Match profile uses a stable per-display filename"
)
require(
    MacMatchedProfileGenerator.profileDescription(at: result.url)
        == "DisplayTune Mac Match - VG2481-4K",
    "generated profile has an independent ColorSync description"
)
require(result.isVerified, "ColorSync verifies the generated profile")

let source = try openProfile(systemSRGBURL)
let generated = try openProfile(result.url)

for signature in ["rXYZ", "gXYZ", "bXYZ"] {
    require(
        tag(signature, in: generated) == tag(signature, in: source),
        "\(signature) continues to describe the real panel gamut"
    )
}

require(
    tag("wtpt", in: generated)
        == MacMatchedProfileGenerator.xyzTag(x: 0.95047, y: 1, z: 1.08883),
    "Mac Match profile targets the standard D65 white point"
)

for signature in ["rTRC", "gTRC", "bTRC"] {
    require(
        tag(signature, in: generated) == tag(signature, in: source),
        "\(signature) uses the macOS sRGB tone response"
    )
}

require(
    tag("vcgt", in: generated) == MacMatchedProfileGenerator.identityVCGTTag(),
    "profile does not claim unmeasured video-card calibration"
)
require(
    MacMatchedProfileGenerator.profileFilename(displayName: "  VG2481/4K : Main  ")
        == "DisplayTune Mac Match - VG2481-4K - Main.icc",
    "unsafe display-name characters are sanitized"
)

let sRGBTargetResult = try MacMatchedProfileGenerator.generate(
    factoryProfileURL: systemSRGBURL,
    displayName: "Generic 4K",
    outputDirectory: outputDirectory,
    variant: .sRGBTarget
)
require(
    sRGBTargetResult.url.lastPathComponent
        == "DisplayTune sRGB Target - Generic 4K.icc",
    "sRGB visual target uses an independent per-display filename"
)
require(
    MacMatchedProfileGenerator.profileDescription(at: sRGBTargetResult.url)
        == "DisplayTune sRGB Target - Generic 4K",
    "sRGB target has an independent ColorSync description"
)
let generatedSRGBTarget = try openProfile(sRGBTargetResult.url)
for signature in ["rXYZ", "gXYZ", "bXYZ", "rTRC", "gTRC", "bTRC"] {
    require(
        tag(signature, in: generatedSRGBTarget) == tag(signature, in: source),
        "sRGB target \(signature) exactly matches the macOS sRGB profile"
    )
}

let visualCalibration = VisualMatchCalibration(
    red: 1.08,
    green: 1,
    blue: 0.92,
    luminance: 0.9,
    gamma: 1.06
)
let normalized = visualCalibration.normalizedChannelScales
require(
    normalized.red <= 0.900_001 &&
        normalized.red > normalized.green &&
        normalized.green > normalized.blue,
    "visual RGB gains are normalized to avoid highlight clipping"
)
let visualTag = MacMatchedProfileGenerator.vcgtTableTag(
    calibration: visualCalibration
)
require(
    visualTag.prefix(4) == Data("vcgt".utf8) &&
        visualTag.count == 18 + 3 * 256 * 2,
    "visual calibration is encoded as a 3 × 256 entry VCGT table"
)
let updated = try MacMatchedProfileGenerator.updateVisualCalibration(
    profileURL: result.url,
    calibration: visualCalibration
)
require(updated.isVerified, "visually adjusted ICC still passes ColorSync verification")
let adjustedProfile = try openProfile(updated.url)
require(
    tag("vcgt", in: adjustedProfile) == visualTag,
    "visual RGB and gamma correction is persisted in the ICC"
)
var decodedSampleCount = 0
let decodedTables = ColorSyncProfileCreateDisplayTransferTablesFromVCGT(
    adjustedProfile,
    &decodedSampleCount
)?.takeRetainedValue() as Data?
require(
    decodedSampleCount == 256 &&
        decodedTables?.count == 3 * 256 * MemoryLayout<Float>.size,
    "ColorSync decodes the saved VCGT into three 256-sample transfer tables"
)
let ensured = try MacMatchedProfileGenerator.ensureGenerated(
    factoryProfileURL: systemSRGBURL,
    displayName: "VG2481-4K",
    outputDirectory: outputDirectory
)
let ensuredProfile = try openProfile(ensured.url)
require(
    tag("vcgt", in: ensuredProfile) == visualTag,
    "profile refresh preserves a confirmed visual calibration"
)

let appleUpdated = try AppleDisplayP3ProfileGenerator.updateVisualCalibration(
    profileURL: appleDisplayP3Result.url,
    calibration: visualCalibration
)
require(
    appleUpdated.isVerified,
    "visually adjusted Apple Display P3 ICC passes ColorSync verification"
)
let adjustedAppleDisplayP3 = try openProfile(appleUpdated.url)
require(
    tag("vcgt", in: adjustedAppleDisplayP3) == visualTag,
    "Apple Display P3 persists visual RGB and gamma correction"
)
let ensuredAppleDisplayP3 = try AppleDisplayP3ProfileGenerator.ensureGenerated(
    displayName: "VG2481-4K",
    outputDirectory: outputDirectory
)
let ensuredAppleDisplayP3Profile = try openProfile(
    ensuredAppleDisplayP3.url
)
require(
    tag("vcgt", in: ensuredAppleDisplayP3Profile) == visualTag,
    "Apple Display P3 refresh preserves a confirmed visual calibration"
)

let cameraSolution = CameraCalibrationSolution(
    visualCalibration: CameraVisualCalibration(
        red: 0.96,
        green: 1,
        blue: 1.08,
        luminance: 0.92,
        gamma: 1.04
    ),
    colorMatrix: CameraColorMatrix(
        1.04, -0.025, -0.015,
        -0.015, 1.03, -0.015,
        0.005, -0.03, 1.025
    ),
    luminanceRatio: 0.92,
    residualError: 0.018,
    confidence: 0.91,
    measurementCount: 10
)
let beforeCameraColorants = [
    tag("rXYZ", in: adjustedProfile),
    tag("gXYZ", in: adjustedProfile),
    tag("bXYZ", in: adjustedProfile),
]
let cameraCorrected = try CameraProfileCorrection.apply(
    profileURL: result.url,
    solution: cameraSolution
)
require(
    cameraCorrected.isVerified,
    "camera matrix-corrected ICC passes ColorSync verification"
)
let cameraProfile = try openProfile(cameraCorrected.url)
require(
    tag("dtcm", in: cameraProfile) != nil,
    "camera-corrected ICC stores a private DisplayTune matrix marker"
)
require(
    [
        tag("rXYZ", in: cameraProfile),
        tag("gXYZ", in: cameraProfile),
        tag("bXYZ", in: cameraProfile),
    ] != beforeCameraColorants,
    "camera correction updates the display matrix colorant tags"
)
require(
    tag("vcgt", in: cameraProfile)
        == MacMatchedProfileGenerator.vcgtTableTag(
            calibration: VisualMatchCalibration(
                camera: cameraSolution.visualCalibration
            )
        ),
    "camera correction stores white-point and gray-scale calibration in VCGT"
)
let ensuredAfterCameraCorrection = try MacMatchedProfileGenerator.ensureGenerated(
    factoryProfileURL: systemSRGBURL,
    displayName: "VG2481-4K",
    outputDirectory: outputDirectory
)
let ensuredCameraProfile = try openProfile(ensuredAfterCameraCorrection.url)
require(
    tag("dtcm", in: ensuredCameraProfile) == tag("dtcm", in: cameraProfile)
        && tag("rXYZ", in: ensuredCameraProfile) == tag("rXYZ", in: cameraProfile),
    "profile refresh preserves a confirmed camera matrix calibration"
)

let autoTuneAnchor = VisualMatchCalibration(
    red: 1,
    green: 1,
    blue: 1,
    luminance: 0.78,
    gamma: 1
)
let coarseAutoTune = AutomaticVisualTuningEngine.calibration(
    around: autoTuneAnchor,
    elapsed: 3.75,
    pass: .coarse
)
require(
    AutomaticVisualTuningEngine.calibration(
        around: autoTuneAnchor,
        elapsed: 0,
        pass: .coarse
    ) == autoTuneAnchor,
    "automatic visual tuning starts smoothly from the current calibration"
)
let fineAutoTune = AutomaticVisualTuningEngine.calibration(
    around: autoTuneAnchor,
    elapsed: 3.75,
    pass: .fine
)
for calibration in [coarseAutoTune, fineAutoTune] {
    require(
        (0.5...1.5).contains(calibration.red)
            && (0.5...1.5).contains(calibration.green)
            && (0.5...1.5).contains(calibration.blue)
            && (0.35...1).contains(calibration.luminance)
            && (0.7...1.35).contains(calibration.gamma),
        "automatic visual tuning stays inside the wizard's safe ranges"
    )
}
func autoTuneDeviation(
    _ calibration: VisualMatchCalibration,
    from anchor: VisualMatchCalibration
) -> Double {
    abs(calibration.red - anchor.red)
        + abs(calibration.green - anchor.green)
        + abs(calibration.blue - anchor.blue)
        + abs(calibration.luminance - anchor.luminance)
        + abs(calibration.gamma - anchor.gamma)
}
require(
    autoTuneDeviation(coarseAutoTune, from: autoTuneAnchor)
        > autoTuneDeviation(fineAutoTune, from: autoTuneAnchor) * 2,
    "fine automatic tuning searches a substantially smaller neighborhood"
)
let laterAutoTune = AutomaticVisualTuningEngine.calibration(
    around: autoTuneAnchor,
    elapsed: 6.25,
    pass: .coarse
)
let changedParameterCount = [
    abs(laterAutoTune.red - coarseAutoTune.red),
    abs(laterAutoTune.green - coarseAutoTune.green),
    abs(laterAutoTune.blue - coarseAutoTune.blue),
    abs(laterAutoTune.luminance - coarseAutoTune.luminance),
    abs(laterAutoTune.gamma - coarseAutoTune.gamma)
].filter { $0 > 0.005 }.count
require(
    changedParameterCount >= 4,
    "automatic visual tuning changes multiple color parameters over time"
)
require(
    AutomaticVisualTuningPass.coarse.next == .medium
        && AutomaticVisualTuningPass.medium.next == .fine
        && AutomaticVisualTuningPass.fine.next == .fine,
    "automatic tuning progressively narrows from coarse to fine"
)

let syntheticFactoryProfiles: [String: Any] = [
    "DeviceDefaultProfileID": "1",
    "1": [
        "DeviceProfileURL": "file:///Library/ColorSync/Profiles/Displays/Factory.icc"
    ]
]
let syntheticCustomProfiles: [String: Any] = [
    "1": "file:///Users/test/Library/ColorSync/Profiles/Visual%20Match.icc"
]
require(
    ColorSyncDeviceProfileResolver.activeProfileURL(
        customProfiles: syntheticCustomProfiles,
        factoryProfiles: syntheticFactoryProfiles,
        defaultProfileIDKey: "DeviceDefaultProfileID",
        profileURLKey: "DeviceProfileURL"
    )?.path == "/Users/test/Library/ColorSync/Profiles/Visual Match.icc",
    "ColorSync profile resolver follows the nested default profile ID"
)
require(
    ColorSyncDeviceProfileResolver.activeProfileURL(
        customProfiles: [:],
        factoryProfiles: syntheticFactoryProfiles,
        defaultProfileIDKey: "DeviceDefaultProfileID",
        profileURLKey: "DeviceProfileURL"
    )?.path == "/Library/ColorSync/Profiles/Displays/Factory.icc",
    "ColorSync profile resolver falls back to the factory profile"
)

let parsedInstruments = ArgyllCMSProbeParser.parseChoices(
    """
      1 = 'Built-in display at 0, 0'
      2 = 'VG2481-4K display at 1728, 0'
      1 = 'USB i1Display Pro'
    """,
    preferredKeywords: ["usb", "i1", "spyder"]
)
require(
    parsedInstruments == [
        ArgyllCMSProbeChoice(index: 1, title: "USB i1Display Pro")
    ],
    "ArgyllCMS probe output selects numbered colorimeter entries"
)

if
    CommandLine.arguments.count >= 3,
    CommandLine.arguments[1] == "--install-apple-display-p3"
{
    let displayName = CommandLine.arguments[2]
    let outputDirectory = CommandLine.arguments.count >= 4
        ? URL(
            fileURLWithPath: CommandLine.arguments[3],
            isDirectory: true
        )
        : AppleDisplayP3ProfileGenerator.defaultProfilesDirectory
    let actualResult = try AppleDisplayP3ProfileGenerator.ensureGenerated(
        displayName: displayName,
        outputDirectory: outputDirectory
    )
    print("Generated Apple Display P3 ICC: \(actualResult.url.path)")
} else if CommandLine.arguments.count >= 3 {
    let factoryURL = URL(fileURLWithPath: CommandLine.arguments[1])
    let displayName = CommandLine.arguments[2]
    let outputDirectory = CommandLine.arguments.count >= 4
        ? URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        : MacMatchedProfileGenerator.defaultProfilesDirectory
    let actualResult = try MacMatchedProfileGenerator.ensureGenerated(
        factoryProfileURL: factoryURL,
        displayName: displayName,
        outputDirectory: outputDirectory
    )
    print("Generated actual Mac Match ICC: \(actualResult.url.path)")
}

print("All DisplayTune ICC checks passed.")
