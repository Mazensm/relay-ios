import CryptoKit
import Foundation

/// End-to-end encryption for direct messages.
///
/// Each message uses a fresh ephemeral X25519 key. The shared secret between that key and the
/// recipient's key is stretched with HKDF-SHA256 into a ChaCha20-Poly1305 key. Because the
/// ephemeral private key is thrown away right after sealing, a stolen phone can't decrypt
/// messages it previously *sent*, and relays in the middle only ever see ciphertext.
///
/// The envelope header is passed as authenticated data, so a relay can't move a ciphertext
/// into a different envelope (different sender, id or timestamp) without decryption failing.
enum RelayCrypto {
    private static let info = Data("relay/v1/direct".utf8)

    static func seal(_ plaintext: Data, to recipientAgreementKey: Data, context: Data) throws -> (ephemeralKey: Data, box: Data) {
        let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipientAgreementKey)
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let secret = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let key = deriveKey(secret, ephemeralKey: ephemeral.publicKey.rawRepresentation, recipientKey: recipientAgreementKey)
        let box = try ChaChaPoly.seal(plaintext, using: key, authenticating: context)
        return (ephemeral.publicKey.rawRepresentation, box.combined)
    }

    static func open(_ combined: Data, ephemeralKey: Data, identity: Identity, context: Data) throws -> Data {
        let ephemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephemeralKey)
        let secret = try identity.agreement.sharedSecretFromKeyAgreement(with: ephemeral)
        let key = deriveKey(secret, ephemeralKey: ephemeralKey, recipientKey: identity.agreementPublicKey)
        return try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: combined), using: key, authenticating: context)
    }

    private static func deriveKey(_ secret: SharedSecret, ephemeralKey: Data, recipientKey: Data) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeralKey + recipientKey, sharedInfo: info, outputByteCount: 32)
    }
}
