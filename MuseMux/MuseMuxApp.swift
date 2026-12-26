import SwiftUI
import UIKit

@main
struct MuseMuxApp: App {
    @StateObject private var store = AppStore()

    init() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(red: 12/255, green: 21/255, blue: 38/255, alpha: 1)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(red: 8/255, green: 14/255, blue: 26/255, alpha: 1)
        nav.titleTextAttributes = [.foregroundColor: UIColor(red: 236/255, green: 242/255, blue: 255/255, alpha: 1)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(red: 236/255, green: 242/255, blue: 255/255, alpha: 1)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                AccountsView()
                    .tabItem { Label("账号", systemImage: "person.2.fill") }
                QuotaView()
                    .tabItem { Label("额度", systemImage: "chart.bar.fill") }
                ThreadsView()
                    .tabItem { Label("群聊", systemImage: "bubble.left.and.bubble.right.fill") }
                DirectView()
                    .tabItem { Label("单聊", systemImage: "bubble.left.fill") }
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
            }
            .tint(Theme.accent)

            if let toast = store.toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.82))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 72)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toast)
        .background(Theme.bg.ignoresSafeArea())
    }
}