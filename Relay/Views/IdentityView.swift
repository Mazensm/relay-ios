import SwiftUI

struct IdentityView: View {
    @EnvironmentObject private var store: MeshStore

    private var online: Binding<Bool> {
        Binding(get: { store.isOnline }, set: { $0 ? store.goOnline() : store.goOffline() })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Display name", text: $store.displayName)
                        .textInputAutocapitalization(.words)
                    LabeledContent("Your Relay ID", value: store.shortID)
                }
                Section {
                    Toggle("Visible on the mesh", isOn: online)
                } footer: {
                    Text("Turn this off to stop sending, receiving and relaying.")
                }
                Section("How your privacy works") {
                    Label("Your keys are created on this phone and stored in the Keychain. They never leave it and aren't backed up.", systemImage: "key.fill")
                    Label("Direct messages use X25519 key agreement and ChaCha20-Poly1305 with a fresh key for every message.", systemImage: "lock.fill")
                    Label("Every message is signed with Ed25519, so nobody can impersonate you or alter what you sent.", systemImage: "signature")
                    Label("No accounts, phone numbers, servers or internet connection.", systemImage: "wifi.slash")
                }
                .font(.callout)
            }
            .navigationTitle("You")
        }
    }
}
