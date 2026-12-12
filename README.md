# Relay

**Encrypted messaging that works with no internet, no cell service, and no servers.**

When networks go down in hurricanes, earthquakes, protests, packed stadiums, or the backcountry, people still have phones in their pockets. Relay turns those phones into a network. Messages hop from phone to phone over Bluetooth and peer-to-peer Wi-Fi until they reach the person they're meant for, even if that person is never in range of the sender.

![Swift](https://img.shields.io/badge/Swift-5-orange) ![iOS 17+](https://img.shields.io/badge/iOS-17%2B-blue) ![CI](https://github.com/Mazensm/relay-ios/actions/workflows/ci.yml/badge.svg)

## What it does

- **Mesh routing.** Every phone rebroadcasts messages it hasn't seen yet to everyone in range, up to 8 hops, with deduplication so the network doesn't flood itself.
- **Store and forward.** Phones carry undelivered messages for 24 hours and hand them to new phones they meet. A message can cross a camp or a building as people walk around.
- **End-to-end encryption.** Relays in the middle only ever see ciphertext.
- **Signed everything.** Nobody can impersonate you, edit your message in transit, or forge a delivery receipt.
- **Safety numbers.** Compare a 30-digit number in person to rule out a man-in-the-middle. If a contact's key ever changes, their verified mark is removed.
- **Delivery receipts** that also tell relays they can stop carrying the message.
- **No accounts.** Your identity is a key pair created on the device and kept in the Keychain (this device only, never backed up).

## Cryptography

| Purpose | Primitive |
| --- | --- |
| Identity and signatures | Ed25519 (`Curve25519.Signing`) |
| Key agreement | X25519 with a **fresh ephemeral key per message** |
| Key derivation | HKDF-SHA256, salted with both public keys |
| Encryption | ChaCha20-Poly1305 with the signed envelope header as associated data |

Using the header as associated data means a relay can't lift a ciphertext into a different envelope (a different id, sender, or time). The signature covers everything except `ttl` and `hops`, which relays need to change. All of it is Apple CryptoKit with no third-party crypto.

## Architecture

```
Relay/
  Core/        Pure, fully tested logic
    Identity.swift      key pairs, short IDs, safety numbers
    RelayCrypto.swift   ephemeral X25519 + HKDF + ChaChaPoly
    Envelope.swift      wire format, canonical signed bytes, payloads
    MeshRouter.swift    dedup, TTL, expiry, store-and-forward, receipts
  Transport/   MultipeerConnectivity (Bluetooth + peer-to-peer Wi-Fi)
  Store/       app state, persistence, Keychain
  Views/       SwiftUI
```

The router is plain Swift with no networking, so its behavior is tested directly, including a simulated chain of phones where the sender and recipient are never in range of each other.

`MeshRouter.receive` checks each incoming envelope in this order:

1. Already seen? Drop it.
2. Expired, from the future, out of hops, or a bad signature? Drop it, and don't mark it as seen, so a forged copy can't block the genuine one.
3. Is it a receipt from the real recipient? Stop carrying the original.
4. Is it for me or for everyone? Deliver it.
5. Not for me only, with hops left? Forward a copy with `ttl - 1` and keep it for phones I meet later.

## Tests

26 unit tests cover encryption round trips, per-message keys, wrong-recipient and tampering failures, ciphertext splicing, forged senders, signature stability across hops, JSON round trips, safety number symmetry, deduplication, TTL, expiry and clock skew, forgery not poisoning the dedup cache, echo suppression, store-and-forward, receipt authentication, bounded queues, and multi-hop delivery. CI runs them on an iOS simulator on every push.

## Run it

Open `Relay.xcodeproj` in Xcode 16+ and run it on two or more iPhones (the simulator has no Bluetooth). Turn on Airplane Mode with Bluetooth and Wi-Fi left on to see it work with no network at all.

## Limitations and next steps

- Flooding is simple and robust but costs battery in dense crowds. Probabilistic forwarding would reduce that.
- There's no ratcheting yet (each message has a fresh ephemeral key, but the recipient's long-term key decrypts all of them). The Double Ratchet is the next step.
- Relay hasn't had a security audit. Don't rely on it where a mistake could put someone in danger.

## License

MIT © Mazen Mohammed
