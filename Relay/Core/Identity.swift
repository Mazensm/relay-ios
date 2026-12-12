import CryptoKit
import Foundation

enum RelayError: Error, Equatable {
    case invalidKey
    case unknownRecipient
    case malformedEnvelope
}

/// A device's long-term identity: an Ed25519 key that signs everything it sends, and an
/// X25519 key that others use to encrypt messages to it. The signing public key *is* the
/// address on the mesh. There are no phone numbers, accounts, or servers.
struct Identity {
    let signing: Curve25519.Signing.PrivateKey
    let agreement: Curve25519.KeyAgreement.PrivateKey

    init() {
        signing = Curve25519.Signing.PrivateKey()
        agreement = Curve25519.KeyAgreement.PrivateKey()
    }

    init(rawRepresentation data: Data) throws {
        guard data.count == 64 else { throw RelayError.invalidKey }
        signing = try Curve25519.Signing.PrivateKey(rawRepresentation: data.prefix(32))
        agreement = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data.suffix(32))
    }

    var rawRepresentation: Data { signing.rawRepresentation + agreement.rawRepresentation }
    var publicKey: Data { signing.publicKey.rawRepresentation }
    var agreementPublicKey: Data { agreement.publicKey.rawRepresentation }
}

enum Fingerprint {
    /// Short, human-friendly ID for a public key, e.g. "a3f2-91c0".
    static func short(_ key: Data) -> String {
        let hex = Data(SHA256.hash(data: key)).prefix(4).hex
        return "\(hex.prefix(4))-\(hex.suffix(4))"
    }

    /// A 30-digit number both people can compare in person to rule out a man-in-the-middle.
    /// It's symmetric: both sides compute the same number regardless of who is "a" or "b".
    static func safetyNumber(_ a: Data, _ b: Data) -> String {
        let (first, second) = a.lexicographicallyPrecedes(b) ? (a, b) : (b, a)
        let digest = Array(SHA256.hash(data: Data("relay/safety/v1".utf8) + first + second))
        var groups: [String] = []
        for g in 0..<6 {
            var value: UInt64 = 0
            for byte in digest[(g * 5)..<(g * 5 + 5)] {
                value = (value << 8) | UInt64(byte)
            }
            groups.append(String(format: "%05llu", value % 100_000))
        }
        return groups.joined(separator: " ")
    }
}

extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
