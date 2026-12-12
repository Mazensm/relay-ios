import SwiftUI

struct MeshStatusView: View {
    @EnvironmentObject private var store: MeshStore
    @State private var pulse = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        ZStack {
                            ForEach(0..<3) { ring in
                                Circle()
                                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 2)
                                    .scaleEffect(pulse ? 1.0 + CGFloat(ring) * 0.35 : 0.6)
                                    .opacity(pulse ? 0 : 0.8)
                                    .animation(
                                        store.isOnline
                                            ? .easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(ring) * 0.8)
                                            : .default,
                                        value: pulse
                                    )
                            }
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.system(size: 40, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .frame(height: 160)
                        .accessibilityHidden(true)
                        Text("\(store.connectedPeers.count)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                        Text(store.connectedPeers.count == 1 ? "phone connected" : "phones connected")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .onAppear { pulse = true }
                }

                Section("Routing") {
                    LabeledContent("Messages relayed for others", value: "\(store.stats.relayed)")
                    LabeledContent("Carrying for later", value: "\(store.stats.carrying)")
                    LabeledContent("Unique messages seen", value: "\(store.stats.seen)")
                }

                if !store.connectedPeers.isEmpty {
                    Section("In range") {
                        ForEach(store.connectedPeers, id: \.self) { Text($0) }
                    }
                }

                Section {
                    Text("Relay works with no internet or cell service. Each phone passes messages it hasn't seen to everyone in range, up to 8 hops, and keeps a copy for 24 hours to hand to phones it meets later. Relays only ever see encrypted bytes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Mesh")
        }
    }
}
