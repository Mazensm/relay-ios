import Foundation
import MultipeerConnectivity

/// Moves bytes between nearby phones over Bluetooth and peer-to-peer Wi-Fi. No internet,
/// no router, no cell signal needed. It knows nothing about messages; `MeshStore` and
/// `MeshRouter` handle that.
final class MeshTransport: NSObject {
    static let serviceType = "relay-mesh"

    var onReceive: ((Data) -> Void)?
    var onPeerConnected: ((MCPeerID) -> Void)?
    var onPeersChanged: (([MCPeerID]) -> Void)?

    private let peerID: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private(set) var isRunning = false

    init(displayName: String) {
        peerID = MCPeerID(displayName: String(displayName.prefix(60)))
        // Multipeer's own link encryption on top of Relay's end-to-end encryption.
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: Self.serviceType)
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    var connectedPeers: [MCPeerID] { session.connectedPeers }

    func broadcast(_ data: Data) {
        send(data, to: session.connectedPeers)
    }

    func send(_ data: Data, to peers: [MCPeerID]) {
        guard !peers.isEmpty else { return }
        try? session.send(data, toPeers: peers, with: .reliable)
    }
}

extension MeshTransport: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        if state == .connected { onPeerConnected?(peerID) }
        onPeersChanged?(session.connectedPeers)
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        onReceive?(data)
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension MeshTransport: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        // Anyone can join the transport. Trust comes from signatures, not from the link.
        invitationHandler(true, session)
    }
}

extension MeshTransport: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        // Both phones discover each other; only one side invites, so they don't race.
        guard !session.connectedPeers.contains(peerID), self.peerID.displayName < peerID.displayName else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 15)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}
