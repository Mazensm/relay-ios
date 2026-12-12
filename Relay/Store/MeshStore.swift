import Foundation
import MultipeerConnectivity

/// App state: contacts, conversations and the live mesh. Glues `MeshTransport` (bytes) to
/// `MeshRouter` (routing decisions) and turns delivered envelopes into chat messages.
@MainActor
final class MeshStore: ObservableObject {
    @Published private(set) var contacts: [String: Contact] = [:]
    @Published private(set) var messages: [String: [ChatMessage]] = [:]
    @Published private(set) var connectedPeers: [String] = []
    @Published private(set) var stats = MeshStats()
    @Published private(set) var isOnline = false
    @Published var displayName: String {
        didSet {
            UserDefaults.standard.set(displayName, forKey: "displayName")
            announce()
        }
    }

    let identity: Identity
    private let router: MeshRouter
    private var transport: MeshTransport?
    private var announceTimer: Timer?
    private let storeURL: URL?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(identity: Identity, displayName: String, storeURL: URL?) {
        self.identity = identity
        self.displayName = displayName
        self.storeURL = storeURL
        router = MeshRouter(localKey: identity.publicKey)
        load()
    }

    static func live() -> MeshStore {
        let identity: Identity
        if let raw = Keychain.load("identity"), let saved = try? Identity(rawRepresentation: raw) {
            identity = saved
        } else {
            identity = Identity()
            Keychain.save(identity.rawRepresentation, account: "identity")
        }
        let name = UserDefaults.standard.string(forKey: "displayName") ?? "Relay \(Fingerprint.short(identity.publicKey).prefix(4))"
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("relay.json")
        return MeshStore(identity: identity, displayName: name, storeURL: url)
    }

    var shortID: String { Fingerprint.short(identity.publicKey) }

    // MARK: Mesh lifecycle

    func goOnline() {
        guard transport == nil else { return }
        let transport = MeshTransport(displayName: "\(displayName.prefix(24)) \(shortID)")
        transport.onReceive = { [weak self] data in
            Task { @MainActor in self?.handle(data) }
        }
        transport.onPeerConnected = { [weak self] peer in
            Task { @MainActor in self?.greet(peer) }
        }
        transport.onPeersChanged = { [weak self] peers in
            let names = peers.map(\.displayName).sorted()
            Task { @MainActor in self?.connectedPeers = names }
        }
        self.transport = transport
        transport.start()
        isOnline = true
        announceTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.announce() }
        }
    }

    func goOffline() {
        announceTimer?.invalidate()
        announceTimer = nil
        transport?.stop()
        transport = nil
        connectedPeers = []
        isOnline = false
    }

    // MARK: Sending

    func sendBroadcast(_ text: String) {
        let body = TextPayload(name: displayName, text: text)
        guard let data = try? encoder.encode(body),
              let envelope = try? Envelope.make(kind: .broadcast, from: identity, body: data)
        else { return }
        emit(envelope)
        append(ChatMessage(
            id: envelope.id, conversation: Conversation.nearby, fromMe: true, senderKey: identity.publicKey,
            senderName: displayName, text: text, sentAt: Date(), hops: 0, status: .sent
        ))
    }

    func sendDirect(_ text: String, to contact: Contact) {
        let body = TextPayload(name: displayName, text: text)
        guard let data = try? encoder.encode(body),
              let envelope = try? Envelope.make(
                  kind: .direct, from: identity, to: contact.key, recipientAgreementKey: contact.agreementKey, body: data
              )
        else { return }
        emit(envelope)
        append(ChatMessage(
            id: envelope.id, conversation: contact.id, fromMe: true, senderKey: identity.publicKey,
            senderName: displayName, text: text, sentAt: Date(), hops: 0, status: .sent
        ))
    }

    func setVerified(_ verified: Bool, for contactID: String) {
        contacts[contactID]?.verified = verified
        save()
    }

    func safetyNumber(with contact: Contact) -> String {
        Fingerprint.safetyNumber(identity.publicKey, contact.key)
    }

    private func announce() {
        guard transport != nil else { return }
        let payload = AnnouncePayload(name: displayName, agreementKey: identity.agreementPublicKey)
        guard let data = try? encoder.encode(payload),
              let envelope = try? Envelope.make(kind: .announce, from: identity, body: data, ttl: 3)
        else { return }
        emit(envelope)
    }

    private func emit(_ envelope: Envelope) {
        router.originate(envelope)
        refreshStats()
        if let data = try? encoder.encode(envelope) { transport?.broadcast(data) }
    }

    /// A phone just came into range: introduce ourselves and hand over everything we're carrying.
    private func greet(_ peer: MCPeerID) {
        announce()
        for envelope in router.envelopesForNewPeer(now: Envelope.now()) {
            if let data = try? encoder.encode(envelope) { transport?.send(data, to: [peer]) }
        }
    }

    // MARK: Receiving

    func handle(_ data: Data) {
        guard let envelope = try? decoder.decode(Envelope.self, from: data) else { return }
        let decision = router.receive(envelope, now: Envelope.now())
        if let forward = decision.forward, let out = try? encoder.encode(forward) {
            transport?.broadcast(out)
            stats.relayed += 1
        }
        if decision.deliver { deliver(envelope) }
        refreshStats()
    }

    private func deliver(_ envelope: Envelope) {
        guard envelope.sender != identity.publicKey else { return }
        switch envelope.kind {
        case .announce:
            guard let payload = try? decoder.decode(AnnouncePayload.self, from: envelope.payload) else { return }
            let id = envelope.sender.hex
            var contact = contacts[id] ?? Contact(key: envelope.sender, agreementKey: payload.agreementKey, name: payload.name, lastSeen: Date())
            if contact.agreementKey != payload.agreementKey {
                // The key changed: whoever this is now isn't who was verified before.
                contact.verified = false
                contact.agreementKey = payload.agreementKey
            }
            contact.name = String(payload.name.prefix(40))
            contact.lastSeen = Date()
            contacts[id] = contact
            save()

        case .broadcast:
            guard let body = try? decoder.decode(TextPayload.self, from: envelope.payload) else { return }
            append(received(envelope, body: body, conversation: Conversation.nearby))

        case .direct:
            guard let plaintext = try? envelope.open(with: identity),
                  let body = try? decoder.decode(TextPayload.self, from: plaintext)
            else { return }
            append(received(envelope, body: body, conversation: envelope.sender.hex))
            acknowledge(envelope)

        case .ack:
            guard let ack = try? decoder.decode(AckPayload.self, from: envelope.payload) else { return }
            let conversation = envelope.sender.hex
            if let index = messages[conversation]?.firstIndex(where: { $0.id == ack.messageID && $0.fromMe }) {
                messages[conversation]?[index].status = .delivered
                save()
            }
        }
    }

    private func acknowledge(_ envelope: Envelope) {
        guard let data = try? encoder.encode(AckPayload(messageID: envelope.id)),
              let ack = try? Envelope.make(kind: .ack, from: identity, to: envelope.sender, body: data)
        else { return }
        emit(ack)
    }

    private func received(_ envelope: Envelope, body: TextPayload, conversation: String) -> ChatMessage {
        let name = contacts[envelope.sender.hex]?.name ?? body.name
        return ChatMessage(
            id: envelope.id, conversation: conversation, fromMe: false, senderKey: envelope.sender,
            senderName: String(name.prefix(40)), text: String(body.text.prefix(4000)),
            sentAt: Date(timeIntervalSince1970: TimeInterval(envelope.sentAt) / 1000),
            hops: envelope.hops, status: .received
        )
    }

    private func append(_ message: ChatMessage) {
        messages[message.conversation, default: []].append(message)
        save()
    }

    private func refreshStats() {
        stats.carrying = router.pending.count
        stats.seen = router.seenCount
    }

    // MARK: Persistence

    private struct Snapshot: Codable {
        var contacts: [Contact]
        var messages: [ChatMessage]
    }

    private func load() {
        guard let storeURL, let data = try? Data(contentsOf: storeURL),
              let snapshot = try? decoder.decode(Snapshot.self, from: data)
        else { return }
        contacts = Dictionary(snapshot.contacts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        messages = Dictionary(grouping: snapshot.messages, by: \.conversation)
    }

    private func save() {
        guard let storeURL else { return }
        let snapshot = Snapshot(contacts: Array(contacts.values), messages: messages.values.flatMap { $0 })
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: storeURL, options: [.atomic, .completeFileProtection])
    }
}
