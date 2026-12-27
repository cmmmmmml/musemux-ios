import SwiftUI

/// 账号入口：
/// - 已登录：直接进入原生聊天界面（消息列表 + 输入框 + 群发/单聊都由原生 UI 完成）
/// - 未登录 / 登录过期：首次显示 muse.ai 登录页，登录成功后自动切回原生聊天
/// - 正在恢复 Cookie 会话：先显示检查状态页，识别为已登录后自动进入聊天
struct AccountGateView: View {
    @EnvironmentObject var store: AppStore
    let accountId: String
    @State private var container: MuseContainer?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let c = container {
                AccountGateBody(accountId: accountId, container: c)
            } else {
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.accent)
                    Text("正在准备账号…")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                }
            }
        }
        .onAppear {
            if container == nil, let acc = store.state.accounts.first(where: { $0.id == accountId }) {
                container = store.container(for: acc)
            }
        }
    }
}

struct AccountGateBody: View {
    @EnvironmentObject var store: AppStore
    let accountId: String
    @ObservedObject var container: MuseContainer
    @State private var threadId: String?
    @State private var showWeb = false

    private var account: MuseAccount? {
        store.state.accounts.first(where: { $0.id == accountId })
    }

    var body: some View {
        Group {
            if container.authState == "authenticated" {
                if let tid = threadId {
                    ChatScreen(threadId: tid)
                } else {
                    ProgressView().tint(Theme.accent)
                        .onAppear { ensureThread() }
                }
            } else if container.authState == "logged_out" || showWeb {
                // 仅首次登录 / 登录失效时展示 muse.ai 登录页；登录成功后自动切到原生聊天
                AccountWebScreen(accountId: accountId)
            } else {
                VStack(spacing: 14) {
                    Spacer()
                    ZStack {
                        Circle().fill(Theme.accent.opacity(0.16)).frame(width: 72, height: 72)
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundColor(Theme.accent2)
                    }
                    Text(account?.alias ?? "账号")
                        .font(.headline)
                        .foregroundColor(Theme.text)
                    Text(container.loading ? "正在恢复登录状态…" : "正在检查登录状态…")
                        .font(.subheadline)
                        .foregroundColor(Theme.sub)
                    ProgressView().tint(Theme.accent)
                    if container.loading == false {
                        Button {
                            showWeb = true
                        } label: {
                            Text("打开登录页 / 刷新")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Theme.card2)
                                .foregroundColor(Theme.text)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
        .onAppear {
            ensureThread()
            // 让容器开始加载页面并回报登录状态
            container.loadCurrentURLIfNeeded()
        }
        .onChange(of: container.authState) { _, newValue in
            if newValue == "authenticated" {
                showWeb = false
                ensureThread()
            }
        }
    }

    private func ensureThread() {
        if threadId == nil {
            threadId = store.startDirect(memberKey: store.memberKey(.muse, accountId))
        }
    }
}