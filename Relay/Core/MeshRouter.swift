import Foundation

/// Bounded "have I seen this envelope?" set. Oldest ids are forgotten first.
struct SeenCache {
    let capacity: Int
    private var set = Set<UUID>()
    private var order: [UUID] = []
    private var head = 0

    init(capacity: Int) { self.capacity = capacity }

    var count: Int { set.count }
    func contains(_ id: UUID) -> Bool { set.contains(id) }

    /// Returns true if `id` was new.
    @discardableResult
    mutating func insert(_ id: UUID) -> Bool {
        guard set.insert(id).inserted else { return false }
        order.append(id)
        if set.count > capacity {
            set.remove(order[head])
            head += 1
            if head > capacity {
                order.removeFirst(head)
                head = 0
            }
        }
        return true
    }
}

/// Flood routing with deduplication, a hop limit, and store-and-forward.
///
/// Each phone rebroadcasts envelopes it hasn't seen before (minus one TTL) to everyone it's
/// connected to, and keeps a copy. When a new phone walks into range it gets the stored copies,
/// so a message can cross a crowd or a building even if sender and recipient are never in range
/// of each other at the same moment. Pure logic: no networking, fully unit tested.
final class MeshRouter {
    struct Config {
        var maxAgeMillis: Int64 = 24 * 60 * 60 * 1000
        var maxClockSkewMillis: Int64 = 5 * 60 * 1000
        var pendingCapacity = 500
        var seenCapacity = 10_000
    }

    struct Decision: Equatable {
        var deliver: Bool
        var forward: Envelope?
        static let drop = Decision(deliver: false, forward: nil)
    }

    let localKey: Data
    let config: Config
    private var seen: SeenCache
    /// Envelopes kept for phones we haven't met yet, oldest first.
    private(set) var pending: [Envelope] = []

    init(localKey: Data, config: Config = Config()) {
        self.localKey = localKey
        self.config = config
        self.seen = SeenCache(capacity: config.seenCapacity)
    }

    var seenCount: Int { seen.count }

    /// Registers an envelope this device created so echoes of it are ignored.
    func originate(_ envelope: Envelope) {
        seen.insert(envelope.id)
        store(envelope)
    }

    func receive(_ envelope: Envelope, now: Int64) -> Decision {
        guard !seen.contains(envelope.id) else { return .drop }
        guard now - envelope.sentAt <= config.maxAgeMillis,
              envelope.sentAt - now <= config.maxClockSkewMillis,
              envelope.ttl > 0,
              envelope.isSignatureValid
        else { return .drop }
        // Only mark as seen once it's verified, so a forged copy can't block the real one.
        seen.insert(envelope.id)

        if envelope.kind == .ack, let ack = try? JSONDecoder().decode(AckPayload.self, from: envelope.payload) {
            // Delivered: stop carrying the original. Only its real recipient can sign that ack.
            pending.removeAll { $0.id == ack.messageID && $0.recipient == envelope.sender }
        }

        let forMe = envelope.recipient == localKey
        let decision = Decision(
            deliver: forMe || envelope.recipient == nil,
            forward: forMe || envelope.ttl <= 1 ? nil : relayed(envelope)
        )
        if let forward = decision.forward { store(forward) }
        return decision
    }

    /// What to hand a phone that just connected: everything still worth delivering.
    func envelopesForNewPeer(now: Int64) -> [Envelope] {
        pending.removeAll { now - $0.sentAt > config.maxAgeMillis }
        return pending
    }

    private func relayed(_ envelope: Envelope) -> Envelope {
        var copy = envelope
        copy.ttl -= 1
        copy.hops += 1
        return copy
    }

    private func store(_ envelope: Envelope) {
        // Announcements are re-sent periodically, so there's no point carrying old ones.
        guard envelope.kind != .announce else { return }
        pending.append(envelope)
        if pending.count > config.pendingCapacity {
            pending.removeFirst(pending.count - config.pendingCapacity)
        }
    }
}
