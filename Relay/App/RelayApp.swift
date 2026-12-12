import SwiftUI

@main
struct RelayApp: App {
    @StateObject private var store = MeshStore.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onAppear { store.goOnline() }
        }
    }
}
