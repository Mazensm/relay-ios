import XCTest
@testable import Relay

final class CryptoTests: XCTestCase {
    private let alice = Identity()
    private let bob = Identity()
    private let eve = Identity()

    private func direct(_ text: String, from: Identity, to: Identity) throws -> Envelope {
        try Envelope.make(
            kind: .direct, from: from, to: to.publicKey, recipientAgreementKey: to.agreementPublicKey,
            body: Data(text.utf8)
        )
    }

    func testDirectMessageRoundTrip() throws {
        let envelope = try direct("meet at the north gate", from: alice, to: bob)
        XCTAssertTrue(envelope.isSignatureValid)
        XCTAssertEqual(String(decoding: try envelope.open(with: bob), as: UTF8.self), "meet at the north gate")
    }

    func testCiphertextDoesNotContainPlaintext() throws {
        let envelope = try direct("secret coordinates", from: alice, to: bob)
        XCTAssertNil(envelope.payload.range(of: Data("secret".utf8)))
        XCTAssertNotNil(envelope.ephemeralKey)
    }

    func testEachMessageUsesAFreshEphemeralKey() throws {
        let first = try direct("same", from: alice, to: bob)
        let second = try direct("same", from: alice, to: bob)
        XCTAssertNotEqual(first.ephemeralKey, second.ephemeralKey)
        XCTAssertNotEqual(first.payload, second.payload)
    }

    func testOnlyTheRecipientCanDecrypt() throws {
        let envelope = try direct("hi bob", from: alice, to: bob)
        XCTAssertThrowsError(try envelope.open(with: eve))
        XCTAssertThrowsError(try envelope.open(with: alice))
    }

    func testTamperedCiphertextFailsBothSignatureAndDecryption() throws {
        let original = try direct("pay 10", from: alice, to: bob)
        var bytes = original.payload
        bytes[bytes.startIndex + 3] ^= 0x01
        let tampered = Envelope(
            id: original.id, kind: original.kind, sender: original.sender, recipient: original.recipient,
            sentAt: original.sentAt, ttl: original.ttl, hops: original.hops,
            ephemeralKey: original.ephemeralKey, payload: bytes, signature: original.signature
        )
        XCTAssertFalse(tampered.isSignatureValid)
        XCTAssertThrowsError(try tampered.open(with: bob))
    }

    func testCiphertextCannotBeMovedToAnotherEnvelope() throws {
        let original = try direct("hello", from: alice, to: bob)
        // Same box, different header (new id): the AEAD's associated data no longer matches.
        let spliced = Envelope(
            id: UUID(), kind: .direct, sender: original.sender, recipient: original.recipient,
            sentAt: original.sentAt, ttl: original.ttl, hops: 0,
            ephemeralKey: original.ephemeralKey, payload: original.payload, signature: original.signature
        )
        XCTAssertThrowsError(try spliced.open(with: bob))
    }

    func testForgedSenderFailsVerification() throws {
        let real = try Envelope.make(kind: .broadcast, from: eve, body: Data("I'm alice".utf8))
        let forged = Envelope(
            id: real.id, kind: real.kind, sender: alice.publicKey, recipient: nil, sentAt: real.sentAt,
            ttl: real.ttl, hops: real.hops, ephemeralKey: nil, payload: real.payload, signature: real.signature
        )
        XCTAssertFalse(forged.isSignatureValid)
    }

    func testRelaysCanChangeHopCountsWithoutBreakingTheSignature() throws {
        var envelope = try Envelope.make(kind: .broadcast, from: alice, body: Data("hello".utf8))
        envelope.ttl -= 3
        envelope.hops += 3
        XCTAssertTrue(envelope.isSignatureValid)
    }

    func testSurvivesJSONRoundTrip() throws {
        let envelope = try direct("over the air", from: alice, to: bob)
        let decoded = try JSONDecoder().decode(Envelope.self, from: JSONEncoder().encode(envelope))
        XCTAssertEqual(decoded, envelope)
        XCTAssertTrue(decoded.isSignatureValid)
        XCTAssertEqual(String(decoding: try decoded.open(with: bob), as: UTF8.self), "over the air")
    }

    func testDirectRequiresRecipientKey() {
        XCTAssertThrowsError(try Envelope.make(kind: .direct, from: alice, to: bob.publicKey, body: Data())) { error in
            XCTAssertEqual(error as? RelayError, .unknownRecipient)
        }
    }

    func testIdentityPersistsThroughRawRepresentation() throws {
        let restored = try Identity(rawRepresentation: alice.rawRepresentation)
        XCTAssertEqual(restored.publicKey, alice.publicKey)
        XCTAssertEqual(restored.agreementPublicKey, alice.agreementPublicKey)
        XCTAssertThrowsError(try Identity(rawRepresentation: Data(count: 10)))
    }

    func testSafetyNumberIsSymmetricAndDistinct() {
        let ab = Fingerprint.safetyNumber(alice.publicKey, bob.publicKey)
        XCTAssertEqual(ab, Fingerprint.safetyNumber(bob.publicKey, alice.publicKey))
        XCTAssertNotEqual(ab, Fingerprint.safetyNumber(alice.publicKey, eve.publicKey))
        XCTAssertEqual(ab.split(separator: " ").count, 6)
        XCTAssertTrue(ab.split(separator: " ").allSatisfy { $0.count == 5 && $0.allSatisfy(\.isNumber) })
    }
}
