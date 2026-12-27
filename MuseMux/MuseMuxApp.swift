import SwiftUI

@main
struct MuseMuxApp: App {
    @StateObject private var store = MuseStore()
    @State private var selectedTab = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                AccountsView()
                    .tabItem { Label("账号", systemImage: "person.2.fill") }
                    .tag(0)
                ActiveChatTab()
                    .tabItem { Label("聊天", systemImage: "bubble.left.and.bubble.right.fill") }
                    .tag(1)
                SpacesView()
                    .tabItem { Label("空间", systemImage: "square.grid.2x2.fill") }
                    .tag(2)
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .tint(Color(red: 0.36, green: 0.63, blue: 1.0))
        }
    }
}

/// Chat tab shows the currently selected account's native workspace.
struct ActiveChatTab: View {
    @EnvironmentObject private var store: MuseStore

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                if let account = store.activeAccount {
                    AccountWorkspaceView(session: store.session(for: account), embedded: true)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("先添加一个 Muse 账号").font(.headline)
                        Text("在「账号」页添加并验证 hatch_sess 会话密钥后，\n点哪个账号就能直接用哪个账号发消息。")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 32)
                    }
                }
            }
            .navigationTitle("聊天")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}