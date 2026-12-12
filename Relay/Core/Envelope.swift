import CryptoKit
import Foundation

/// The unit that travels across the mesh. Everything except `ttl` and `hops` is covered by the
/// sender's signature; those two are changed by every relay along the way.
struct Envelope: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        /// "Here I am": a signed name and encryption key, so nearby phones can message me.
        case announce
        /// Public, signed, unencrypted text for everyone nearby.
        case broadcast
        /// End-to-end encrypted text for one recipient.
        case direct
        /// Signed delivery receipt for a direct message.
        case ack
    }

    let id: UUID
    let kind: Kind
    let sender: Data
    let recipient: Data?
    /// Milliseconds since 1970. Integer so the signed bytes survive JSON round trips exactly.
    let sentAt: Int64
    var ttl: Int
    var hops: Int
    let ephemeralKey: Data?
    let payload: Data
    let signature: Data

    static let defaultTTL = 8

    var header: Data {
        Self.header(id: id, kind: kind, sender: sender, recipient: recipient, sentAt: sentAt)
    }

    var isSignatureValid: Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: sender) else { return false }
        return key.isValidSignature(signature, for: Self.signedBytes(header: header, ephemeralKey: ephemeralKey, payload: payload))
    }

    /// Builds and signs an envelope. Direct messages are encrypted to `recipientAgreementKey`.
    static func make(
        kind: Kind,
        from identity: Identity,
        to recipient: Data? = nil,
        recipientAgreementKey: Data? = nil,
        body: Data,
        ttl: Int = Envelope.defaultTTL,
        sentAt: Int64 = Envelope.now(),
        id: UUID = UUID()
    ) throws -> Envelope {
        let header = Self.header(id: id, kind: kind, sender: identity.publicKey, recipient: recipient, sentAt: sentAt)
        var payload = body
        var ephemeral: Data?
        if kind == .direct {
            guard let key = recipientAgreementKey, recipient != nil else { throw RelayError.unknownRecipient }
            let sealed = try RelayCrypto.seal(body, to: key, context: header)
            payload = sealed.box
            ephemeral = sealed.ephemeralKey
        }
        let signature = try identity.signing.signature(for: signedBytes(header: header, ephemeralKey: ephemeral, payload: payload))
        return Envelope(
            id: id, kind: kind, sender: identity.publicKey, recipient: recipient, sentAt: sentAt,
            ttl: ttl, hops: 0, ephemeralKey: ephemeral, payload: payload, signature: signature
        )
    }

    /// Decrypts a direct message addressed to `identity`.
    func open(with identity: Identity) throws -> Data {
        guard kind == .direct, recipient == identity.publicKey, let ephemeralKey else { throw RelayError.malformedEnvelope }
        return try RelayCrypto.open(payload, ephemeralKey: ephemeralKey, identity: identity, context: header)
    }

    static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

    // MARK: Canonical bytes (length-prefixed so no two different envelopes serialize the same)

    private static func header(id: UUID, kind: Kind, sender: Data, recipient: Data?, sentAt: Int64) -> Data {
        var out = Data()
        out.appendField(withUnsafeBytes(of: id.uuid) { Data($0) })
        out.appendField(Data(kind.rawValue.utf8))
        out.appendField(sender)
        out.appendField(recipient ?? Data())
        out.appendField(withUnsafeBytes(of: sentAt.bigEndian) { Data($0) })
        return out
    }

    private static func signedBytes(header: Data, ephemeralKey: Data?, payload: Data) -> Data {
        var out = Data("relay/v1/envelope".utf8)
        out.appendField(header)
        out.appendField(ephemeralKey ?? Data())
        out.appendField(payload)
        return out
    }
}

private extension Data {
    mutating func appendField(_ field: Data) {
        append(contentsOf: Swift.withUnsafeBytes(of: UInt32(field.count).bigEndian) { Array($0) })
        append(field)
    }
}

// MARK: Payloads

struct AnnouncePayload: Codable, Equatable {
    var name: String
    var agreementKey: Data
}

struct TextPayload: Codable, Equatable {
    var name: String
    var text: String
}

struct AckPayload: Codable, Equatable {
    var messageID: UUID
}
