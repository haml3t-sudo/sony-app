import UIKit
import MultipeerConnectivity

/// Encrypted device-to-device transfer (Wi-Fi / Bluetooth / peer-to-peer Wi-Fi) between
/// iPhone and iPad running this app. Works without internet or a router.
final class PeerShare: NSObject {
    static let shared = PeerShare()
    static let service = "filmlab-share"

    let me = MCPeerID(displayName: UIDevice.current.name)
    private(set) var session: MCSession!
    private var advertiser: MCNearbyServiceAdvertiser!
    private var browser: MCNearbyServiceBrowser!
    private(set) var peers: [MCPeerID] = []

    var onPeersChanged: (() -> Void)?
    var onStateChanged: ((MCPeerID, MCSessionState) -> Void)?
    var onReceived: ((URL, String) -> Void)?

    override init() {
        super.init()
        session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        advertiser = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: nil, serviceType: PeerShare.service)
        advertiser.delegate = self
        browser = MCNearbyServiceBrowser(peer: me, serviceType: PeerShare.service)
        browser.delegate = self
    }

    func start() { advertiser.startAdvertisingPeer(); browser.startBrowsingForPeers() }
    func stop() { advertiser.stopAdvertisingPeer(); browser.stopBrowsingForPeers() }

    func isConnected(_ p: MCPeerID) -> Bool { return session.connectedPeers.contains(p) }

    func connect(_ p: MCPeerID) {
        if isConnected(p) { onStateChanged?(p, .connected); return }
        browser.invitePeer(p, to: session, withContext: nil, timeout: 20)
    }

    @discardableResult
    func send(_ url: URL, name: String, to p: MCPeerID, done: @escaping (Error?) -> Void) -> Progress? {
        return session.sendResource(at: url, withName: name, toPeer: p) { err in
            DispatchQueue.main.async { done(err) }
        }
    }
}

extension PeerShare: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { self.onStateChanged?(peerID, state) }
    }
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID,
                 at localURL: URL?, withError error: Error?) {
        guard error == nil, let tmp = localURL else { return }
        let dest = PhotoStore.shared.uniqueURL(in: .received, name: resourceName)
        do { try FileManager.default.moveItem(at: tmp, to: dest) } catch { return }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .photosChanged, object: nil)
            self.onReceived?(dest, peerID.displayName)
        }
    }
}

extension PeerShare: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        invitationHandler(true, session)
    }
}

extension PeerShare: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async {
            if !self.peers.contains(peerID) { self.peers.append(peerID) }
            self.onPeersChanged?()
        }
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.peers.removeAll { $0 == peerID }
            self.onPeersChanged?()
        }
    }
}
