import XCTest
@testable import Relay

final class MeshRouterTests: XCTestCase {
    private let me = Identity()
    private let alice = Identity()
    private let bob = Identity()
    private let now: Int64 = 1_800_000_000_000

    private func broadcast(from: Identity, ttl: Int = 8, sentAt: Int64? = nil) throws -> Envelope {
        try Envelope.make(kind: .broadcast, from: from, body: Data("hi".utf8), ttl: ttl, sentAt: sentAt ?? now)
    }

    private func direct(from: Identity, to: Identity, ttl: Int = 8) throws -> Envelope {
        try Envelope.make(
            kind: .direct, from: from, to: to.publicKey, recipientAgreementKey: to.agreementPublicKey,
            body: Data("psst".utf8), ttl: ttl, sentAt: now
        )
    }

    func testBroadcastIsDeliveredAndForwardedWithOneLessTTL() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let envelope = try broadcast(from: alice, ttl: 5)
        let decision = router.receive(envelope, now: now)
        XCTAssertTrue(decision.deliver)
        XCTAssertEqual(decision.forward?.ttl, 4)
        XCTAssertEqual(decision.forward?.hops, 1)
        XCTAssertEqual(decision.forward?.id, envelope.id)
    }

    func testDuplicatesAreDropped() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let envelope = try broadcast(from: alice)
        XCTAssertTrue(router.receive(envelope, now: now).deliver)
        XCTAssertEqual(router.receive(envelope, now: now), .drop)
        var relayedCopy = envelope
        relayedCopy.hops = 3
        XCTAssertEqual(router.receive(relayedCopy, now: now), .drop, "same id via a different path is still a duplicate")
    }

    func testDirectForMeIsDeliveredButNotForwarded() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let decision = router.receive(try direct(from: alice, to: me), now: now)
        XCTAssertTrue(decision.deliver)
        XCTAssertNil(decision.forward)
    }

    func testDirectForSomeoneElseIsCarriedNotDelivered() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let envelope = try direct(from: alice, to: bob)
        let decision = router.receive(envelope, now: now)
        XCTAssertFalse(decision.deliver)
        XCTAssertNotNil(decision.forward)
        XCTAssertEqual(router.pending.map(\.id), [envelope.id])
    }

    func testLastHopIsDeliveredButNotForwarded() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let decision = router.receive(try broadcast(from: alice, ttl: 1), now: now)
        XCTAssertTrue(decision.deliver)
        XCTAssertNil(decision.forward)
    }

    func testExpiredAndFutureEnvelopesAreDropped() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let old = try broadcast(from: alice, sentAt: now - 25 * 60 * 60 * 1000)
        let future = try broadcast(from: alice, sentAt: now + 60 * 60 * 1000)
        XCTAssertEqual(router.receive(old, now: now), .drop)
        XCTAssertEqual(router.receive(future, now: now), .drop)
    }

    func testForgeryIsDroppedAndDoesNotPoisonTheRealMessage() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let real = try broadcast(from: alice)
        let forged = Envelope(
            id: real.id, kind: .broadcast, sender: real.sender, recipient: nil, sentAt: real.sentAt,
            ttl: real.ttl, hops: 0, ephemeralKey: nil, payload: Data("evil".utf8), signature: real.signature
        )
        XCTAssertEqual(router.receive(forged, now: now), .drop)
        XCTAssertTrue(router.receive(real, now: now).deliver, "a bad copy must not block the genuine one")
    }

    func testOwnMessagesEchoedBackAreIgnored() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let mine = try broadcast(from: me)
        router.originate(mine)
        XCTAssertEqual(router.receive(mine, now: now), .drop)
    }

    func testStoreAndForwardHandsCarriedMessagesToNewPeers() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let carried = try direct(from: alice, to: bob)
        _ = router.receive(carried, now: now)
        let handoff = router.envelopesForNewPeer(now: now + 60_000)
        XCTAssertEqual(handoff.map(\.id), [carried.id])
        XCTAssertEqual(router.envelopesForNewPeer(now: now + 25 * 60 * 60 * 1000), [], "expired copies are discarded")
    }

    func testDeliveryReceiptFromRecipientStopsCarrying() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let carried = try direct(from: alice, to: bob)
        _ = router.receive(carried, now: now)

        // A receipt signed by someone other than the recipient is ignored...
        let fakeAck = try Envelope.make(
            kind: .ack, from: alice, to: alice.publicKey,
            body: JSONEncoder().encode(AckPayload(messageID: carried.id)), sentAt: now
        )
        _ = router.receive(fakeAck, now: now)
        XCTAssertTrue(router.pending.contains { $0.id == carried.id })

        // ...but Bob's real one clears it.
        let ack = try Envelope.make(
            kind: .ack, from: bob, to: alice.publicKey,
            body: JSONEncoder().encode(AckPayload(messageID: carried.id)), sentAt: now
        )
        _ = router.receive(ack, now: now)
        XCTAssertFalse(router.pending.contains { $0.id == carried.id })
    }

    func testAnnouncementsAreNotCarried() throws {
        let router = MeshRouter(localKey: me.publicKey)
        let announce = try Envelope.make(kind: .announce, from: alice, body: Data("{}".utf8), ttl: 3, sentAt: now)
        XCTAssertNotNil(router.receive(announce, now: now).forward)
        XCTAssertTrue(router.pending.isEmpty)
    }

    func testPendingQueueIsBounded() throws {
        var config = MeshRouter.Config()
        config.pendingCapacity = 3
        let router = MeshRouter(localKey: me.publicKey, config: config)
        let envelopes = try (0..<5).map { _ in try broadcast(from: alice) }
        envelopes.forEach { _ = router.receive($0, now: now) }
        XCTAssertEqual(router.pending.map(\.id), envelopes.suffix(3).map(\.id), "oldest are evicted first")
    }

    func testSeenCacheForgetsOldestBeyondCapacity() {
        var cache = SeenCache(capacity: 3)
        let ids = (0..<5).map { _ in UUID() }
        ids.forEach { cache.insert($0) }
        XCTAssertEqual(cache.count, 3)
        XCTAssertFalse(cache.contains(ids[0]))
        XCTAssertFalse(cache.contains(ids[1]))
        XCTAssertTrue(cache.contains(ids[4]))
        XCTAssertFalse(cache.insert(ids[4]))
    }

    /// Simulates a line of phones A - R1 - R2 - B where A and B are never in range of each other.
    func testMessageCrossesAChainOfRelays() throws {
        let relay1 = Identity()
        let relay2 = Identity()
        let routers = [relay1, relay2, bob].map { MeshRouter(localKey: $0.publicKey) }
        var inFlight: Envelope? = try direct(from: alice, to: bob, ttl: 4)
        var deliveredAt: Int?
        for (index, router) in routers.enumerated() {
            guard let envelope = inFlight else { break }
            let decision = router.receive(envelope, now: now)
            if decision.deliver { deliveredAt = index }
            inFlight = decision.forward
        }
        XCTAssertEqual(deliveredAt, 2)
        XCTAssertNil(inFlight, "the recipient doesn't keep forwarding")
    }
}
