import SwiftUI

struct ConversationView: View {
    @EnvironmentObject private var store: MeshStore
    let conversation: String
    let contact: Contact?
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var messages: [ChatMessage] { store.messages[conversation] ?? [] }
    private var liveContact: Contact? { contact.flatMap { store.contacts[$0.id] } ?? contact }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let liveContact {
                        EncryptionNotice(contact: liveContact)
                    }
                    ForEach(messages) { message in
                        MessageBubble(message: message, showSender: contact == nil)
                            .id(message.id)
                    }
                }
                .padding()
            }
            .onChange(of: messages.count) {
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(liveContact?.name ?? "Everyone nearby")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let liveContact {
                NavigationLink {
                    ContactDetailView(contact: liveContact)
                } label: {
                    Image(systemName: liveContact.verified ? "checkmark.shield.fill" : "shield")
                }
                .accessibilityLabel("Verify \(liveContact.name)")
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(contact == nil ? "Message everyone nearby" : "Encrypted message", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let liveContact {
            store.sendDirect(text, to: liveContact)
        } else {
            store.sendBroadcast(text)
        }
        draft = ""
    }
}

private struct EncryptionNotice: View {
    let contact: Contact

    var body: some View {
        Label {
            Text(contact.verified
                ? "End-to-end encrypted. You verified \(contact.name)'s safety number."
                : "End-to-end encrypted. Compare safety numbers in person to be sure it's really \(contact.name).")
        } icon: {
            Image(systemName: "lock.fill")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .padding(.bottom, 8)
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let showSender: Bool

    var body: some View {
        HStack {
            if message.fromMe { Spacer(minLength: 48) }
            VStack(alignment: message.fromMe ? .trailing : .leading, spacing: 3) {
                if showSender && !message.fromMe {
                    Text(message.senderName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(message.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .foregroundStyle(message.fromMe ? Color.white : Color.primary)
                    .background(
                        message.fromMe ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(.secondarySystemBackground)),
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                Text(meta).font(.caption2).foregroundStyle(.secondary)
            }
            if !message.fromMe { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        let time = message.sentAt.formatted(date: .omitted, time: .shortened)
        switch message.status {
        case .sent: return "\(time) · sent"
        case .delivered: return "\(time) · delivered"
        case .received: return message.hops == 0 ? "\(time) · direct" : "\(time) · via \(message.hops) hop\(message.hops == 1 ? "" : "s")"
        }
    }
}
