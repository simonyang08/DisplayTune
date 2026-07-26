import Foundation

public struct CameraColorMatrix: Codable, Equatable, Sendable {
    public var m11: Double
    public var m12: Double
    public var m13: Double
    public var m21: Double
    public var m22: Double
    public var m23: Double
    public var m31: Double
    public var m32: Double
    public var m33: Double

    public init(
        _ m11: Double,
        _ m12: Double,
        _ m13: Double,
        _ m21: Double,
        _ m22: Double,
        _ m23: Double,
        _ m31: Double,
        _ m32: Double,
        _ m33: Double
    ) {
        self.m11 = m11
        self.m12 = m12
        self.m13 = m13
        self.m21 = m21
        self.m22 = m22
        self.m23 = m23
        self.m31 = m31
        self.m32 = m32
        self.m33 = m33
    }

    public static let identity = CameraColorMatrix(
        1, 0, 0,
        0, 1, 0,
        0, 0, 1
    )

    public var determinant: Double {
        m11 * (m22 * m33 - m23 * m32)
            - m12 * (m21 * m33 - m23 * m31)
            + m13 * (m21 * m32 - m22 * m31)
    }

    public func inverted() -> CameraColorMatrix? {
        let determinant = determinant
        guard determinant.isFinite, abs(determinant) > 1e-10 else {
            return nil
        }
        let inverse = 1 / determinant
        return CameraColorMatrix(
            (m22 * m33 - m23 * m32) * inverse,
            (m13 * m32 - m12 * m33) * inverse,
            (m12 * m23 - m13 * m22) * inverse,
            (m23 * m31 - m21 * m33) * inverse,
            (m11 * m33 - m13 * m31) * inverse,
            (m13 * m21 - m11 * m23) * inverse,
            (m21 * m32 - m22 * m31) * inverse,
            (m12 * m31 - m11 * m32) * inverse,
            (m11 * m22 - m12 * m21) * inverse
        )
    }

    public func applying(to rgb: CameraRGB) -> CameraRGB {
        CameraRGB(
            red: m11 * rgb.red + m12 * rgb.green + m13 * rgb.blue,
            green: m21 * rgb.red + m22 * rgb.green + m23 * rgb.blue,
            blue: m31 * rgb.red + m32 * rgb.green + m33 * rgb.blue
        )
    }

    public func multiplied(by rhs: CameraColorMatrix) -> CameraColorMatrix {
        CameraColorMatrix(
            m11 * rhs.m11 + m12 * rhs.m21 + m13 * rhs.m31,
            m11 * rhs.m12 + m12 * rhs.m22 + m13 * rhs.m32,
            m11 * rhs.m13 + m12 * rhs.m23 + m13 * rhs.m33,
            m21 * rhs.m11 + m22 * rhs.m21 + m23 * rhs.m31,
            m21 * rhs.m12 + m22 * rhs.m22 + m23 * rhs.m32,
            m21 * rhs.m13 + m22 * rhs.m23 + m23 * rhs.m33,
            m31 * rhs.m11 + m32 * rhs.m21 + m33 * rhs.m31,
            m31 * rhs.m12 + m32 * rhs.m22 + m33 * rhs.m32,
            m31 * rhs.m13 + m32 * rhs.m23 + m33 * rhs.m33
        )
    }

    public func isApproximatelyIdentity(tolerance: Double) -> Bool {
        let identity = CameraColorMatrix.identity
        return zip(elements, identity.elements).allSatisfy {
            abs($0 - $1) <= tolerance
        }
    }

    public var elements: [Double] {
        [
            m11, m12, m13,
            m21, m22, m23,
            m31, m32, m33,
        ]
    }

    public func constrained(maximumDeviation: Double = 0.35) -> CameraColorMatrix {
        let identity = CameraColorMatrix.identity.elements
        let values = zip(elements, identity).map { value, neutral in
            min(
                max(value, neutral - maximumDeviation),
                neutral + maximumDeviation
            )
        }
        return CameraColorMatrix(
            values[0], values[1], values[2],
            values[3], values[4], values[5],
            values[6], values[7], values[8]
        )
    }
}
