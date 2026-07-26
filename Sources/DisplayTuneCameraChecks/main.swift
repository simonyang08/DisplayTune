import DisplayTuneCameraProtocol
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

private func approximatelyEqual(
    _ lhs: Double,
    _ rhs: Double,
    tolerance: Double = 0.001
) -> Bool {
    abs(lhs - rhs) <= tolerance
}

let vector = CameraRGB(red: 0.4, green: 0.5, blue: 0.6)
require(
    approximatelyEqual(vector.luminance, 0.48596, tolerance: 0.0001),
    "camera RGB uses Rec.709 luminance weights"
)

let matrix = CameraColorMatrix(
    1.05, -0.03, -0.02,
    -0.01, 1.02, -0.01,
    0.01, -0.04, 1.03
)
let roundTrip = matrix.inverted()?.applying(to: matrix.applying(to: vector))
require(
    roundTrip.map {
        approximatelyEqual($0.red, vector.red)
            && approximatelyEqual($0.green, vector.green)
            && approximatelyEqual($0.blue, vector.blue)
    } == true,
    "3 × 3 camera matrix inversion round-trips RGB values"
)

let identityMeasurements = CameraCalibrationPatch.calibrationSequence.map {
    CameraPatchMeasurement(
        patch: $0,
        rgb: $0.nominalRGB,
        quality: .excellent
    )
}
let identitySolution = try CameraCalibrationSolver.solve(
    reference: identityMeasurements,
    target: identityMeasurements
)
require(
    identitySolution.visualCalibration == .neutral,
    "identical reference and target measurements produce neutral VCGT values"
)
require(
    identitySolution.colorMatrix.isApproximatelyIdentity(tolerance: 0.01),
    "identical measurements produce an identity color matrix"
)
require(
    identitySolution.confidence > 0.98,
    "clean identity measurements receive high confidence"
)

let mismatchedDepthReference = identityMeasurements.map {
    CameraPatchMeasurement(
        patch: $0.patch,
        rgb: $0.rgb,
        quality: $0.quality,
        depthMeters: 0.25
    )
}
let mismatchedDepthTarget = identityMeasurements.map {
    CameraPatchMeasurement(
        patch: $0.patch,
        rgb: $0.rgb,
        quality: $0.quality,
        depthMeters: 0.45
    )
}
let mismatchedDepthSolution = try CameraCalibrationSolver.solve(
    reference: mismatchedDepthReference,
    target: mismatchedDepthTarget
)
require(
    mismatchedDepthSolution.confidence
        < identitySolution.confidence - 0.30,
    "TrueDepth distance mismatch lowers camera calibration confidence"
)

let biasedTarget = identityMeasurements.map { measurement in
    let rgb = measurement.rgb
    return CameraPatchMeasurement(
        patch: measurement.patch,
        rgb: CameraRGB(
            red: min(rgb.red * 1.08, 1),
            green: rgb.green,
            blue: rgb.blue * 0.82
        ),
        quality: .excellent
    )
}
let corrected = try CameraCalibrationSolver.solve(
    reference: identityMeasurements,
    target: biasedTarget
)
require(
    corrected.visualCalibration.blue > corrected.visualCalibration.red,
    "solver compensates a blue-deficient target with a larger blue scale"
)
require(
    corrected.residualError < 0.08,
    "multi-patch matrix fit keeps synthetic residual error low"
)

let noisy = CameraFrameSample(
    rgb: CameraRGB(red: 0.7, green: 0.7, blue: 0.7),
    standardDeviation: 0.12,
    clippedFraction: 0.15,
    darkFraction: 0,
    depthMeters: 0.18,
    capturedAt: Date()
)
require(
    noisy.quality.level == .poor,
    "noisy and clipped frames are rejected as poor quality"
)

let aggregate = CameraFrameAggregator.aggregate(
    [
        CameraFrameSample(
            rgb: CameraRGB(red: 0.48, green: 0.50, blue: 0.52),
            standardDeviation: 0.01,
            clippedFraction: 0,
            darkFraction: 0,
            depthMeters: 0.20,
            capturedAt: Date()
        ),
        CameraFrameSample(
            rgb: CameraRGB(red: 0.50, green: 0.52, blue: 0.54),
            standardDeviation: 0.01,
            clippedFraction: 0,
            darkFraction: 0,
            depthMeters: 0.22,
            capturedAt: Date()
        ),
    ],
    patch: .middleGray
)
require(
    aggregate.map {
        approximatelyEqual($0.rgb.red, 0.49)
            && approximatelyEqual($0.rgb.green, 0.51)
            && approximatelyEqual($0.rgb.blue, 0.53)
            && approximatelyEqual($0.depthMeters ?? 0, 0.21)
    } == true,
    "frame aggregation averages RGB and TrueDepth distance"
)

let message = CameraPeerMessage.sample(
    CameraFrameSample(
        rgb: vector,
        standardDeviation: 0.01,
        clippedFraction: 0,
        darkFraction: 0,
        depthMeters: 0.2,
        capturedAt: Date(timeIntervalSince1970: 123)
    )
)
let encoded = try JSONEncoder().encode(message)
let decoded = try JSONDecoder().decode(CameraPeerMessage.self, from: encoded)
require(
    decoded == message,
    "Mac and iPhone peer messages round-trip through JSON"
)

print("All DisplayTune camera checks passed.")
