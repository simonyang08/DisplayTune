import DisplayTuneCameraProtocol
import Foundation
import MultipeerConnectivity

enum CameraPeerStatus: Equatable {
    case idle
    case advertising
    case connecting(String)
    case paired(String, trueDepth: Bool)
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "iPhone 配套应用未启动"
        case .advertising: return "正在等待 iPhone 连接"
        case let .connecting(name): return "正在验证 \(name)…"
        case let .paired(name, trueDepth):
            return trueDepth
                ? "已连接 \(name) · TrueDepth"
                : "已连接 \(name) · 普通前置摄像头"
        case let .failed(message): return message
        }
    }

    var isPaired: Bool {
        if case .paired = self {
            return true
        }
        return false
    }
}

@MainActor
final class CameraPeerReceiver: NSObject, ObservableObject {
    @Published private(set) var status: CameraPeerStatus = .idle
    @Published private(set) var latestSample: CameraFrameSample?
    @Published private(set) var pairingCode: String

    private let localPeerID: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let sampleBuffer = CameraSampleBuffer()
    private var pairedPeerID: MCPeerID?

    override init() {
        let peerName = Host.current().localizedName ?? "DisplayTune Mac"
        let peerID = MCPeerID(displayName: peerName)
        localPeerID = peerID
        session = MCSession(
            peer: peerID,
            securityIdentity: nil,
            encryptionPreference: .required
        )
        advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: ["app": "DisplayTune"],
            serviceType: DisplayTuneCameraService.type
        )
        pairingCode = Self.makePairingCode()
        super.init()
        session.delegate = self
        advertiser.delegate = self
    }

    deinit {
        advertiser.stopAdvertisingPeer()
        session.disconnect()
    }

    func startAdvertising() {
        pairingCode = Self.makePairingCode()
        pairedPeerID = nil
        latestSample = nil
        advertiser.startAdvertisingPeer()
        status = .advertising
    }

    func stopAdvertising() {
        advertiser.stopAdvertisingPeer()
        session.disconnect()
        pairedPeerID = nil
        latestSample = nil
        status = .idle
    }

    func regeneratePairingCode() {
        pairingCode = Self.makePairingCode()
        pairedPeerID = nil
        latestSample = nil
        session.disconnect()
        if status != .idle {
            advertiser.stopAdvertisingPeer()
            advertiser.startAdvertisingPeer()
            status = .advertising
        }
    }

    func sendPatchCommand(_ command: CameraPeerPatchCommand) {
        guard let pairedPeerID else { return }
        send(.patch(command), to: [pairedPeerID])
    }

    func sendStop() {
        guard let pairedPeerID else { return }
        send(.stop, to: [pairedPeerID])
    }

    func captureMeasurement(
        patch: CameraCalibrationPatch,
        duration: TimeInterval = 0.85
    ) async -> CameraPatchMeasurement? {
        let startedAt = Date()
        await sampleBuffer.clear()
        let nanoseconds = UInt64(max(duration, 0.2) * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanoseconds)
        let samples = await sampleBuffer.samples(since: startedAt)
        return CameraFrameAggregator.aggregate(samples, patch: patch)
    }

    private func handle(
        _ message: CameraPeerMessage,
        from peerID: MCPeerID
    ) {
        switch message {
        case let .hello(hello):
            status = .connecting(hello.deviceName)
            guard hello.pairingCode == pairingCode else {
                send(.pairingRejected("配对码不正确"), to: [peerID])
                status = .failed("iPhone 配对码不正确")
                return
            }
            pairedPeerID = peerID
            status = .paired(
                hello.deviceName,
                trueDepth: hello.supportsTrueDepth
            )
            send(.pairingAccepted, to: [peerID])
        case let .sample(sample):
            guard peerID == pairedPeerID else { return }
            latestSample = sample
            Task {
                await sampleBuffer.append(sample)
            }
        case let .status(message):
            guard peerID == pairedPeerID else { return }
            if case let .paired(name, trueDepth) = status {
                status = .paired("\(name) · \(message)", trueDepth: trueDepth)
            }
        case .pairingAccepted, .pairingRejected, .patch, .stop:
            break
        }
    }

    private func send(
        _ message: CameraPeerMessage,
        to peers: [MCPeerID]
    ) {
        guard !peers.isEmpty else { return }
        do {
            let data = try JSONEncoder().encode(message)
            try session.send(data, toPeers: peers, with: .reliable)
        } catch {
            status = .failed("发送到 iPhone 失败：\(error.localizedDescription)")
        }
    }

    private static func makePairingCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }
}

extension CameraPeerReceiver: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        Task { @MainActor in
            invitationHandler(true, self.session)
            self.status = .connecting(peerID.displayName)
        }
    }

    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didNotStartAdvertisingPeer error: Error
    ) {
        Task { @MainActor in
            self.status = .failed(
                "无法广播 iPhone 配对服务：\(error.localizedDescription)"
            )
        }
    }
}

extension CameraPeerReceiver: MCSessionDelegate {
    nonisolated func session(
        _ session: MCSession,
        peer peerID: MCPeerID,
        didChange state: MCSessionState
    ) {
        Task { @MainActor in
            switch state {
            case .notConnected:
                if self.pairedPeerID == peerID {
                    self.pairedPeerID = nil
                    self.latestSample = nil
                    self.status = .advertising
                }
            case .connecting:
                self.status = .connecting(peerID.displayName)
            case .connected:
                self.status = .connecting(peerID.displayName)
            @unknown default:
                self.status = .failed("未知的 iPhone 连接状态")
            }
        }
    }

    nonisolated func session(
        _ session: MCSession,
        didReceive data: Data,
        fromPeer peerID: MCPeerID
    ) {
        guard let message = try? JSONDecoder().decode(
            CameraPeerMessage.self,
            from: data
        ) else {
            return
        }
        Task { @MainActor in
            self.handle(message, from: peerID)
        }
    }

    nonisolated func session(
        _ session: MCSession,
        didReceive stream: InputStream,
        withName streamName: String,
        fromPeer peerID: MCPeerID
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}
}
