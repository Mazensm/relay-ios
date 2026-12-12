import SwiftUI

struct ChatsView: View {
    @EnvironmentObject private var store: MeshStore

    private var people: [Contact] {
        store.contacts.values.sorted { $0.lastSeen > $1.lastSeen }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ConversationView(conversation: Conversation.nearby, contact: nil)
                    } label: {
                        ChatRow(
                            title: "Everyone nearby",
                            subtitle: lastLine(Conversation.nearby) ?? "Public, signed messages to every phone in range",
                            systemImage: "antenna.radiowaves.left.and.right",
                            verified: false
                        )
                    }
                } footer: {
                    Text("Broadcasts are signed but not encrypted. Use a direct chat for anything private.")
                }

                Section("People") {
                    if people.isEmpty {
                        Text("Nobody yet. Phones running Relay within about 30 m appear here automatically, and messages can hop through other phones to reach people farther away.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    }
                    ForEach(people) { contact in
                        NavigationLink {
                            ConversationView(conversation: contact.id, contact: contact)
                        } label: {
                            ChatRow(
                                title: contact.name,
                                subtitle: lastLine(contact.id) ?? "Seen \(contact.lastSeen.formatted(.relative(presentation: .named)))",
                                systemImage: "person.fill",
                                verified: contact.verified
                            )
                        }
                    }
                }
            }
            .navigationTitle("Relay")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    OnlineBadge(isOnline: store.isOnline, peers: store.connectedPeers.count)
                }
            }
        }
    }

    private func lastLine(_ conversation: String) -> String? {
        guard let last = store.messages[conversation]?.last else { return nil }
        return last.fromMe ? "You: \(last.text)" : last.text
    }
}

private struct ChatRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let verified: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Color.accentColor.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(.headline)
                    if verified {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("Verified")
                    }
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

struct OnlineBadge: View {
    let isOnline: Bool
    let peers: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isOnline ? (peers > 0 ? Color.green : Color.orange) : Color.gray)
                .frame(width: 8, height: 8)
            Text(isOnline ? "\(peers) nearby" : "Offline")
                .font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.thinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
