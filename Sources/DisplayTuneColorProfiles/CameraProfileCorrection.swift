import ColorSync
import DisplayTuneCameraProtocol
import Foundation

public struct CameraProfileCorrectionResult: Sendable {
    public let url: URL
    public let isVerified: Bool
    public let warnings: [String]

    public init(url: URL, isVerified: Bool, warnings: [String]) {
        self.url = url
        self.isVerified = isVerified
        self.warnings = warnings
    }
}

public enum CameraProfileCorrectionError: LocalizedError {
    case profileUnreadable(String?)
    case mutableCopyFailed
    case missingColorant(String)
    case invalidColorant(String)
    case singularCorrectionMatrix
    case serializationFailed(String?)
    case profileRejected(String)

    public var errorDescription: String? {
        switch self {
        case let .profileUnreadable(detail):
            return "无法读取相机校准 ICC\(suffix(detail))"
        case .mutableCopyFailed:
            return "ColorSync 无法创建可编辑的相机校准 ICC"
        case let .missingColorant(signature):
            return "ICC 缺少 \(signature) 色度标签"
        case let .invalidColorant(signature):
            return "ICC 的 \(signature) 色度标签格式无效"
        case .singularCorrectionMatrix:
            return "相机多色色彩矩阵不可逆，已拒绝写入"
        case let .serializationFailed(detail):
            return "相机校准 ICC 写入失败\(suffix(detail))"
        case let .profileRejected(detail):
            return "ColorSync 拒绝相机校准 ICC：\(detail)"
        }
    }

    private func suffix(_ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return "" }
        return "：\(detail)"
    }
}

public enum CameraProfileCorrection {
    public static let markerSignature = "dtcm"

    public static func apply(
        profileURL: URL,
        solution: CameraCalibrationSolution
    ) throws -> CameraProfileCorrectionResult {
        let source = try openProfile(at: profileURL)
        guard let unmanagedMutable = ColorSyncProfileCreateMutableCopy(source) else {
            throw CameraProfileCorrectionError.mutableCopyFailed
        }
        let profile = unmanagedMutable.takeRetainedValue()
        let sourceMatrix = try colorantMatrix(from: source)
        let correction = solution.colorMatrix.constrained(maximumDeviation: 0.28)
        guard
            abs(correction.determinant) > 0.15,
            let inverseCorrection = correction.inverted()
        else {
            throw CameraProfileCorrectionError.singularCorrectionMatrix
        }

        // A matrix/TRC display ICC maps device RGB to PCS XYZ. To make
        // ColorSync emit corrected device values C·RGB, the characterized
        // matrix becomes M·C⁻¹.
        let adjusted = sourceMatrix.multiplied(by: inverseCorrection)
        guard
            adjusted.elements.allSatisfy(\.isFinite),
            abs(adjusted.determinant) > 1e-8
        else {
            throw CameraProfileCorrectionError.singularCorrectionMatrix
        }

        ColorSyncProfileSetTag(
            profile,
            "rXYZ" as CFString,
            MacMatchedProfileGenerator.xyzTag(
                x: adjusted.m11,
                y: adjusted.m21,
                z: adjusted.m31
            ) as CFData
        )
        ColorSyncProfileSetTag(
            profile,
            "gXYZ" as CFString,
            MacMatchedProfileGenerator.xyzTag(
                x: adjusted.m12,
                y: adjusted.m22,
                z: adjusted.m32
            ) as CFData
        )
        ColorSyncProfileSetTag(
            profile,
            "bXYZ" as CFString,
            MacMatchedProfileGenerator.xyzTag(
                x: adjusted.m13,
                y: adjusted.m23,
                z: adjusted.m33
            ) as CFData
        )
        ColorSyncProfileSetTag(
            profile,
            "vcgt" as CFString,
            MacMatchedProfileGenerator.vcgtTableTag(
                calibration: VisualMatchCalibration(
                    camera: solution.visualCalibration
                )
            ) as CFData
        )
        ColorSyncProfileSetTag(
            profile,
            markerSignature as CFString,
            markerTag(solution: solution) as CFData
        )

        let inMemoryVerification = verify(profile)
        guard inMemoryVerification.isVerified else {
            throw CameraProfileCorrectionError.profileRejected(
                inMemoryVerification.errors.joined(separator: "；")
            )
        }
        let data = try serializedData(from: profile)
        try data.write(to: profileURL, options: .atomic)

        let persisted = try openProfile(at: profileURL)
        let verification = verify(persisted)
        guard verification.isVerified else {
            throw CameraProfileCorrectionError.profileRejected(
                verification.errors.joined(separator: "；")
            )
        }
        return CameraProfileCorrectionResult(
            url: profileURL,
            isVerified: true,
            warnings: verification.warnings
        )
    }

    public static func hasCorrection(at profileURL: URL) -> Bool {
        guard let profile = try? openProfile(at: profileURL) else {
            return false
        }
        return ColorSyncProfileContainsTag(
            profile,
            markerSignature as CFString
        )
    }

    private static func colorantMatrix(
        from profile: ColorSyncProfile
    ) throws -> CameraColorMatrix {
        let red = try xyz(signature: "rXYZ", from: profile)
        let green = try xyz(signature: "gXYZ", from: profile)
        let blue = try xyz(signature: "bXYZ", from: profile)
        return CameraColorMatrix(
            red.x, green.x, blue.x,
            red.y, green.y, blue.y,
            red.z, green.z, blue.z
        )
    }

    private static func xyz(
        signature: String,
        from profile: ColorSyncProfile
    ) throws -> (x: Double, y: Double, z: Double) {
        guard
            let unmanaged = ColorSyncProfileCopyTag(
                profile,
                signature as CFString
            )
        else {
            throw CameraProfileCorrectionError.missingColorant(signature)
        }
        let data = unmanaged.takeRetainedValue() as Data
        guard
            data.count >= 20,
            String(data: data.prefix(4), encoding: .ascii) == "XYZ "
        else {
            throw CameraProfileCorrectionError.invalidColorant(signature)
        }
        return (
            s15Fixed16(data, offset: 8),
            s15Fixed16(data, offset: 12),
            s15Fixed16(data, offset: 16)
        )
    }

    private static func markerTag(
        solution: CameraCalibrationSolution
    ) -> Data {
        struct Marker: Codable {
            let version: Int
            let solution: CameraCalibrationSolution
        }
        let encoded = (try? JSONEncoder().encode(
            Marker(version: 1, solution: solution)
        )) ?? Data("DisplayTune camera matrix".utf8)
        var data = Data("text".utf8)
        data.append(contentsOf: [0, 0, 0, 0])
        data.append(encoded)
        data.append(0)
        return data
    }

    private static func s15Fixed16(
        _ data: Data,
        offset: Int
    ) -> Double {
        let value = data[offset..<(offset + 4)].reduce(UInt32(0)) {
            ($0 << 8) | UInt32($1)
        }
        return Double(Int32(bitPattern: value)) / 65_536
    }

    private static func openProfile(
        at url: URL
    ) throws -> ColorSyncProfile {
        var error: Unmanaged<CFError>?
        guard
            let unmanaged = ColorSyncProfileCreateWithURL(
                url as CFURL,
                &error
            )
        else {
            throw CameraProfileCorrectionError.profileUnreadable(
                takeDescription(error)
            )
        }
        return unmanaged.takeRetainedValue()
    }

    private static func serializedData(
        from profile: ColorSyncProfile
    ) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let unmanaged = ColorSyncProfileCopyData(profile, &error) else {
            throw CameraProfileCorrectionError.serializationFailed(
                takeDescription(error)
            )
        }
        return unmanaged.takeRetainedValue() as Data
    }

    private static func verify(
        _ profile: ColorSyncProfile
    ) -> (isVerified: Bool, errors: [String], warnings: [String]) {
        var errors: Unmanaged<CFError>?
        var warnings: Unmanaged<CFError>?
        let isVerified = ColorSyncProfileVerify(profile, &errors, &warnings)
        return (
            isVerified,
            takeDescription(errors).map { [$0] } ?? [],
            takeDescription(warnings).map { [$0] } ?? []
        )
    }

    private static func takeDescription(
        _ error: Unmanaged<CFError>?
    ) -> String? {
        guard let error else { return nil }
        return (error.takeRetainedValue() as Error).localizedDescription
    }
}
