import Foundation
import MultipeerConnectivity
import UIKit

struct NearbyMac: Identifiable {
    let peerID: MCPeerID

    var id: String { peerID.displayName }
    var name: String { peerID.displayName }
}

enum CameraPeerClientStatus: Equatable {
    case idle
    case browsing
    case connecting(String)
    case connected(String)
    case paired(String)
    case rejected(String)
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "尚未搜索 Mac"
        case .browsing: return "正在搜索 Mac"
        case let .connecting(name): return "正在连接 \(name)…"
        case let .connected(name): return "已连接 \(name)，请输入六位配对码"
        case let .paired(name): return "已与 \(name) 安全配对"
        case let .rejected(message): return "配对被拒绝：\(message)"
        case let .failed(message): return message
        }
    }

    var isPaired: Bool {
        if case .paired = self {
            return true
        }
        return false
    }

    var isConnectingOrPaired: Bool {
        switch self {
        case .connecting, .connected, .paired:
            return true
        case .idle, .browsing, .rejected, .failed:
            return false
        }
    }

    var canSubmitPairingCode: Bool {
        if case .connected = self {
            return true
        }
        return false
    }
}

@MainActor
final class CameraPeerClient: NSObject, ObservableObject {
    @Published private(set) var status: CameraPeerClientStatus = .idle
    @Published private(set) var nearbyMacs: [NearbyMac] = []
    @Published private(set) var currentPatchCommand: CameraPeerPatchCommand?

    private let localPeerID: MCPeerID
    private let session: MCSession
    private let browser: MCNearbyServiceBrowser
    private var connectedPeerID: MCPeerID?
    private var pairedPeerID: MCPeerID?
    private var lastSampleSentAt = Date.distantPast
    private var isStreamingSamples = false

    override init() {
        let deviceName = UIDevice.current.name
        let peerID = MCPeerID(displayName: deviceName)
        localPeerID = peerID
        session = MCSession(
            peer: peerID,
            securityIdentity: nil,
            encryptionPreference: .required
        )
        browser = MCNearbyServiceBrowser(
            peer: peerID,
            serviceType: DisplayTuneCameraService.type
        )
        super.init()
        session.delegate = self
        browser.delegate = self
    }

    deinit {
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    func startBrowsing() {
        guard status == .idle else { return }
        nearbyMacs = []
        browser.startBrowsingForPeers()
        status = .browsing
    }

    func restartBrowsing() {
        disconnect()
        browser.stopBrowsingForPeers()
        nearbyMacs = []
        browser.startBrowsingForPeers()
        status = .browsing
    }

    func connect(to mac: NearbyMac) {
        connectedPeerID = mac.peerID
        pairedPeerID = nil
        currentPatchCommand = nil
        isStreamingSamples = false
        status = .connecting(mac.name)
        browser.invitePeer(
            mac.peerID,
            to: session,
            withContext: nil,
            timeout: 30
        )
    }

    func submitPairingCode(
        _ pairingCode: String,
        supportsTrueDepth: Bool
    ) {
        guard
            pairingCode.count == 6,
            let connectedPeerID
        else {
            return
        }
        send(
            .hello(
                CameraPeerHello(
                    pairingCode: pairingCode,
                    deviceName: UIDevice.current.name,
                    supportsTrueDepth: supportsTrueDepth
                )
            ),
            to: connectedPeerID,
            mode: .reliable
        )
    }

    func send(sample: CameraFrameSample) {
        guard
            isStreamingSamples,
            let pairedPeerID,
            sample.capturedAt.timeIntervalSince(lastSampleSentAt) >= 0.08
        else {
            return
        }
        lastSampleSentAt = sample.capturedAt
        send(.sample(sample), to: pairedPeerID, mode: .unreliable)
    }

    func disconnect() {
        session.disconnect()
        connectedPeerID = nil
        pairedPeerID = nil
        currentPatchCommand = nil
        isStreamingSamples = false
        status = .browsing
    }

    private func handle(
        _ message: CameraPeerMessage,
        from peerID: MCPeerID
    ) {
        switch message {
        case .pairingAccepted:
            pairedPeerID = peerID
            status = .paired(peerID.displayName)
        case let .pairingRejected(reason):
            pairedPeerID = nil
            isStreamingSamples = false
            status = .rejected(reason)
        case let .patch(command):
            guard pairedPeerID == peerID else { return }
            currentPatchCommand = command
            isStreamingSamples = true
        case .stop:
            guard pairedPeerID == peerID else { return }
            currentPatchCommand = nil
            isStreamingSamples = false
        case .hello, .sample, .status:
            break
        }
    }

    private func send(
        _ message: CameraPeerMessage,
        to peerID: MCPeerID,
        mode: MCSessionSendDataMode
    ) {
        do {
            let data = try JSONEncoder().encode(message)
            try session.send(data, toPeers: [peerID], with: mode)
        } catch {
            status = .failed("发送失败：\(error.localizedDescription)")
        }
    }
}

extension CameraPeerClient: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        foundPeer peerID: MCPeerID,
        withDiscoveryInfo info: [String: String]?
    ) {
        Task { @MainActor in
            guard
                !self.nearbyMacs.contains(where: {
                    $0.peerID == peerID
                })
            else {
                return
            }
            self.nearbyMacs.append(NearbyMac(peerID: peerID))
            self.nearbyMacs.sort { $0.name < $1.name }
        }
    }

    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        lostPeer peerID: MCPeerID
    ) {
        Task { @MainActor in
            self.nearbyMacs.removeAll { $0.peerID == peerID }
        }
    }

    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        didNotStartBrowsingForPeers error: Error
    ) {
        Task { @MainActor in
            self.status = .failed(
                "无法搜索 Mac：\(error.localizedDescription)"
            )
        }
    }
}

extension CameraPeerClient: MCSessionDelegate {
    nonisolated func session(
        _ session: MCSession,
        peer peerID: MCPeerID,
        didChange state: MCSessionState
    ) {
        Task { @MainActor in
            switch state {
            case .notConnected:
                if self.connectedPeerID == peerID {
                    self.connectedPeerID = nil
                    self.pairedPeerID = nil
                    self.currentPatchCommand = nil
                    self.isStreamingSamples = false
                    self.status = .browsing
                }
            case .connecting:
                self.status = .connecting(peerID.displayName)
            case .connected:
                self.connectedPeerID = peerID
                self.status = .connected(peerID.displayName)
            @unknown default:
                self.status = .failed("未知的 Multipeer 连接状态")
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
