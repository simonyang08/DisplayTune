import Foundation

public struct CameraCalibrationSolution: Codable, Equatable, Sendable {
    public var visualCalibration: CameraVisualCalibration
    public var colorMatrix: CameraColorMatrix
    public var luminanceRatio: Double
    public var residualError: Double
    public var confidence: Double
    public var measurementCount: Int

    public init(
        visualCalibration: CameraVisualCalibration,
        colorMatrix: CameraColorMatrix,
        luminanceRatio: Double,
        residualError: Double,
        confidence: Double,
        measurementCount: Int
    ) {
        self.visualCalibration = visualCalibration
        self.colorMatrix = colorMatrix
        self.luminanceRatio = luminanceRatio
        self.residualError = residualError
        self.confidence = confidence
        self.measurementCount = measurementCount
    }
}

public enum CameraCalibrationSolverError: Error, Equatable {
    case insufficientMeasurements
    case missingWhitePatch
    case singularMatrix
    case poorMeasurementQuality
}

public enum CameraCalibrationSolver {
    public static func solve(
        reference: [CameraPatchMeasurement]?,
        target: [CameraPatchMeasurement]
    ) throws -> CameraCalibrationSolution {
        let targetByPatch = Dictionary(
            uniqueKeysWithValues: target.map { ($0.patch, $0) }
        )
        let referenceMeasurements = reference ?? CameraCalibrationPatch
            .calibrationSequence
            .map {
                CameraPatchMeasurement(
                    patch: $0,
                    rgb: $0.nominalRGB,
                    quality: .excellent
                )
            }
        let referenceByPatch = Dictionary(
            uniqueKeysWithValues: referenceMeasurements.map { ($0.patch, $0) }
        )
        let commonPatches = CameraCalibrationPatch.calibrationSequence.filter {
            targetByPatch[$0] != nil && referenceByPatch[$0] != nil
        }
        guard commonPatches.count >= 7 else {
            throw CameraCalibrationSolverError.insufficientMeasurements
        }
        guard
            let targetWhite = targetByPatch[.white],
            let referenceWhite = referenceByPatch[.white]
        else {
            throw CameraCalibrationSolverError.missingWhitePatch
        }

        let qualities = commonPatches.flatMap { patch -> [Double] in
            guard
                let targetQuality = targetByPatch[patch]?.quality.score,
                let referenceQuality = referenceByPatch[patch]?.quality.score
            else {
                return []
            }
            return [targetQuality, referenceQuality]
        }
        let averageQuality = qualities.isEmpty
            ? 0
            : qualities.reduce(0, +) / Double(qualities.count)
        guard averageQuality >= 0.42 else {
            throw CameraCalibrationSolverError.poorMeasurementQuality
        }

        let redScale = safeRatio(
            referenceWhite.rgb.red,
            targetWhite.rgb.red
        )
        let greenScale = safeRatio(
            referenceWhite.rgb.green,
            targetWhite.rgb.green
        )
        let blueScale = safeRatio(
            referenceWhite.rgb.blue,
            targetWhite.rgb.blue
        )
        let luminanceRatio = safeRatio(
            referenceWhite.rgb.luminance,
            targetWhite.rgb.luminance,
            range: 0.35...1.65
        )
        let referenceGamma = estimatedGamma(
            measurements: referenceByPatch
        )
        let targetGamma = estimatedGamma(
            measurements: targetByPatch
        )
        let gammaCorrection = safeRatio(
            referenceGamma,
            targetGamma,
            range: 0.70...1.35
        )

        let fitPatches = commonPatches.filter { $0 != .black }
        let inputs = fitPatches.compactMap { targetByPatch[$0]?.rgb }
        let outputs = fitPatches.compactMap { referenceByPatch[$0]?.rgb }
        guard
            inputs.count == outputs.count,
            let matrix = fitMatrix(inputs: inputs, outputs: outputs)
        else {
            throw CameraCalibrationSolverError.singularMatrix
        }
        let constrainedMatrix = matrix.constrained()
        let residual = rootMeanSquareError(
            matrix: constrainedMatrix,
            inputs: inputs,
            outputs: outputs
        )
        let depthConsistency = depthConsistencyFactor(
            patches: commonPatches,
            reference: referenceByPatch,
            target: targetByPatch
        )
        let confidence = min(
            max(
                averageQuality
                    * (1 - min(residual * 4, 0.85))
                    * depthConsistency,
                0
            ),
            1
        )

        return CameraCalibrationSolution(
            visualCalibration: CameraVisualCalibration(
                red: redScale,
                green: greenScale,
                blue: blueScale,
                luminance: min(luminanceRatio, 1),
                gamma: gammaCorrection
            ),
            colorMatrix: constrainedMatrix,
            luminanceRatio: luminanceRatio,
            residualError: residual,
            confidence: confidence,
            measurementCount: commonPatches.count
        )
    }

    private static func estimatedGamma(
        measurements: [CameraCalibrationPatch: CameraPatchMeasurement]
    ) -> Double {
        guard
            let measuredWhite = measurements[.white]?.rgb.luminance,
            measuredWhite > 0.001
        else {
            return 1
        }
        let nominalWhite = CameraCalibrationPatch.white.nominalRGB.luminance
        let patches: [CameraCalibrationPatch] = [.shadow, .middleGray]
        let estimates = patches.compactMap { patch -> Double? in
            guard let measured = measurements[patch]?.rgb.luminance else {
                return nil
            }
            let measuredRatio = min(max(measured / measuredWhite, 0.001), 0.999)
            let nominalRatio = min(
                max(patch.nominalRGB.luminance / nominalWhite, 0.001),
                0.999
            )
            let estimate = log(measuredRatio) / log(nominalRatio)
            return estimate.isFinite ? estimate : nil
        }
        guard !estimates.isEmpty else { return 1 }
        return min(max(estimates.reduce(0, +) / Double(estimates.count), 0.4), 3)
    }

    private static func fitMatrix(
        inputs: [CameraRGB],
        outputs: [CameraRGB]
    ) -> CameraColorMatrix? {
        guard inputs.count == outputs.count, inputs.count >= 3 else {
            return nil
        }
        var covariance = CameraColorMatrix(
            0, 0, 0,
            0, 0, 0,
            0, 0, 0
        )
        var cross = CameraColorMatrix(
            0, 0, 0,
            0, 0, 0,
            0, 0, 0
        )
        for (input, output) in zip(inputs, outputs) {
            covariance.m11 += input.red * input.red
            covariance.m12 += input.red * input.green
            covariance.m13 += input.red * input.blue
            covariance.m21 += input.green * input.red
            covariance.m22 += input.green * input.green
            covariance.m23 += input.green * input.blue
            covariance.m31 += input.blue * input.red
            covariance.m32 += input.blue * input.green
            covariance.m33 += input.blue * input.blue

            cross.m11 += output.red * input.red
            cross.m12 += output.red * input.green
            cross.m13 += output.red * input.blue
            cross.m21 += output.green * input.red
            cross.m22 += output.green * input.green
            cross.m23 += output.green * input.blue
            cross.m31 += output.blue * input.red
            cross.m32 += output.blue * input.green
            cross.m33 += output.blue * input.blue
        }
        let regularization = 1e-8
        covariance.m11 += regularization
        covariance.m22 += regularization
        covariance.m33 += regularization
        guard let inverse = covariance.inverted() else { return nil }
        return cross.multiplied(by: inverse)
    }

    private static func rootMeanSquareError(
        matrix: CameraColorMatrix,
        inputs: [CameraRGB],
        outputs: [CameraRGB]
    ) -> Double {
        guard inputs.count == outputs.count, !inputs.isEmpty else { return 1 }
        var squaredError = 0.0
        for (input, expected) in zip(inputs, outputs) {
            let actual = matrix.applying(to: input)
            squaredError += pow(actual.red - expected.red, 2)
            squaredError += pow(actual.green - expected.green, 2)
            squaredError += pow(actual.blue - expected.blue, 2)
        }
        return sqrt(squaredError / Double(inputs.count * 3))
    }

    private static func depthConsistencyFactor(
        patches: [CameraCalibrationPatch],
        reference: [CameraCalibrationPatch: CameraPatchMeasurement],
        target: [CameraCalibrationPatch: CameraPatchMeasurement]
    ) -> Double {
        let relativeDifferences = patches.compactMap { patch -> Double? in
            guard
                let referenceDepth = reference[patch]?.depthMeters,
                let targetDepth = target[patch]?.depthMeters,
                referenceDepth.isFinite,
                targetDepth.isFinite,
                referenceDepth > 0.05,
                targetDepth > 0.05
            else {
                return nil
            }
            return abs(referenceDepth - targetDepth)
                / max(referenceDepth, targetDepth, 0.10)
        }
        guard relativeDifferences.count >= 3 else { return 1 }
        let averageDifference =
            relativeDifferences.reduce(0, +)
                / Double(relativeDifferences.count)
        let normalizedPenalty = min(averageDifference / 0.35, 1)
        return max(1 - normalizedPenalty * 0.55, 0.45)
    }

    private static func safeRatio(
        _ numerator: Double,
        _ denominator: Double,
        range: ClosedRange<Double> = 0.5...1.5
    ) -> Double {
        guard denominator > 0.001 else { return 1 }
        return min(max(numerator / denominator, range.lowerBound), range.upperBound)
    }
}
