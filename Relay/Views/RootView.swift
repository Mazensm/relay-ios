import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            ChatsView()
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
            MeshStatusView()
                .tabItem { Label("Mesh", systemImage: "point.3.connected.trianglepath.dotted") }
            IdentityView()
                .tabItem { Label("You", systemImage: "person.crop.circle") }
        }
    }
}
