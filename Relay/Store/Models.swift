import Foundation

struct Contact: Codable, Identifiable, Equatable {
    var key: Data
    var agreementKey: Data
    var name: String
    var lastSeen: Date
    var verified = false

    var id: String { key.hex }
    var shortID: String { Fingerprint.short(key) }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    enum Status: String, Codable {
        /// Sent into the mesh, no receipt yet.
        case sent
        /// Recipient's phone signed a delivery receipt.
        case delivered
        case received
    }

    var id: UUID
    var conversation: String
    var fromMe: Bool
    var senderKey: Data
    var senderName: String
    var text: String
    var sentAt: Date
    var hops: Int
    var status: Status
}

enum Conversation {
    static let nearby = "nearby"
}

struct MeshStats: Equatable {
    var relayed = 0
    var carrying = 0
    var seen = 0
}
