import Foundation

public enum CameraCalibrationTarget: String, Codable, Sendable {
    case reference
    case externalDisplay
}

public struct CameraPeerHello: Codable, Equatable, Sendable {
    public var pairingCode: String
    public var deviceName: String
    public var supportsTrueDepth: Bool

    public init(
        pairingCode: String,
        deviceName: String,
        supportsTrueDepth: Bool
    ) {
        self.pairingCode = pairingCode
        self.deviceName = deviceName
        self.supportsTrueDepth = supportsTrueDepth
    }
}

public struct CameraPeerPatchCommand: Codable, Equatable, Sendable {
    public var patch: CameraCalibrationPatch
    public var target: CameraCalibrationTarget
    public var sequenceIndex: Int
    public var sequenceCount: Int

    public init(
        patch: CameraCalibrationPatch,
        target: CameraCalibrationTarget,
        sequenceIndex: Int,
        sequenceCount: Int
    ) {
        self.patch = patch
        self.target = target
        self.sequenceIndex = sequenceIndex
        self.sequenceCount = sequenceCount
    }
}

public enum CameraPeerMessage: Codable, Equatable, Sendable {
    case hello(CameraPeerHello)
    case pairingAccepted
    case pairingRejected(String)
    case sample(CameraFrameSample)
    case patch(CameraPeerPatchCommand)
    case status(String)
    case stop
}

public enum DisplayTuneCameraService {
    public static let type = "displaytune-cam"
}
