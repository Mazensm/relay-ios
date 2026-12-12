import SwiftUI

struct ContactDetailView: View {
    @EnvironmentObject private var store: MeshStore
    let contact: Contact

    private var isVerified: Binding<Bool> {
        Binding(
            get: { store.contacts[contact.id]?.verified ?? false },
            set: { store.setVerified($0, for: contact.id) }
        )
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Name", value: contact.name)
                LabeledContent("Relay ID", value: contact.shortID)
            }
            Section {
                Text(store.safetyNumber(with: contact))
                    .font(.system(.title3, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Safety number \(store.safetyNumber(with: contact))")
                Toggle("Mark as verified", isOn: isVerified)
            } header: {
                Text("Safety number")
            } footer: {
                Text("Compare this number with \(contact.name)'s screen in person. If it matches, nobody is intercepting your messages. If their key ever changes, the verified mark is removed automatically.")
            }
        }
        .navigationTitle("Verify")
    }
}
