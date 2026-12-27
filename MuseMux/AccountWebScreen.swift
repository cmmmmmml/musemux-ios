import SwiftUI
import WebKit
import UIKit

struct MuseWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct AccountWebScreen: View {
    @EnvironmentObject var store: AppStore
    let accountId: String
    @State private var container: MuseContainer?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let c = container {
                AccountWebBody(container: c, accountId: accountId)
            } else {
                ProgressView().tint(Theme.accent)
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if container == nil, let acc = store.state.accounts.first(where: { $0.id == accountId }) {
                container = store.container(for: acc)
            }
        }
    }
}

struct AccountWebBody: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var container: MuseContainer
    let accountId: String

    private var account: MuseAccount? {
        store.state.accounts.first(where: { $0.id == accountId })
    }

    private var statusText: String {
        if container.authState == "authenticated" {
            return container.botState == "working" ? "工作中" : "已登录"
        }
        if container.authState == "logged_out" { return "未登录" }
        return container.loading ? "加载中…" : "未知"
    }

    private var statusColor: Color {
        if container.authState == "authenticated" { return container.botState == "working" ? Theme.amber : Theme.green }
        if container.authState == "logged_out" { return Theme.red }
        return Theme.sub
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Theme.stroke)
            MuseWebView(webView: container.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
            footer
        }
        .background(Theme.bg)
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 36, height: 36)
                        .background(Theme.card2)
                        .clipShape(Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(account?.alias ?? "账号")
                        .font(.headline)
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                        Text(statusText).font(.caption2).foregroundColor(statusColor)
                        if let used = container.quotaUsed {
                            Text("· 用量 \(used)% · 剩余 \(container.quotaRemaining ?? max(0, 100 - used))%")
                                .font(.caption2)
                                .foregroundColor(used >= 90 ? Theme.red : Theme.sub)
                        }
                    }
                }
                Spacer()
                if container.loading {
                    ProgressView().tint(Theme.accent).scaleEffect(0.8)
                }
                Button {
                    container.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 36, height: 36)
                        .background(Theme.card2)
                        .clipShape(Circle())
                }
            }
            HStack(spacing: 10) {
                webButton("chevron.left", disabled: !container.canGoBack) { container.goBack() }
                webButton("chevron.right", disabled: !container.canGoForward) { container.goForward() }
                webButton("house.fill", disabled: false) { container.loadHome() }
                webButton("wand.and.stars", disabled: false) {
                    container.scanQuota()
                    store.showToast("正在读取页面额度…")
                }
                Spacer()
                Text(container.currentHost.isEmpty ? "独立容器" : container.currentHost)
                    .font(.caption2)
                    .foregroundColor(Theme.sub)
                    .lineLimit(1)
                Button {
                    if let acc = account { store.refreshQuota(for: acc) }
                } label: {
                    Text("同步额度")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.accent.opacity(0.16))
                        .foregroundColor(Theme.accent2)
                        .clipShape(Capsule())
                }
            }
            if !container.lastError.isEmpty {
                Text("加载失败：\(container.lastError)")
                    .font(.caption2)
                    .foregroundColor(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(Theme.bg2)
    }

    private func webButton(_ name: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(disabled ? Theme.sub.opacity(0.4) : Theme.text)
                .frame(width: 32, height: 32)
                .background(Theme.card2)
                .clipShape(Circle())
        }
        .disabled(disabled)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield.fill")
                .font(.caption2)
                .foregroundColor(Theme.green)
            Text("独立容器 \(accountId.prefix(8))… · Cookie 不互通")
                .font(.caption2)
                .foregroundColor(Theme.sub)
                .lineLimit(1)
            Spacer()
            Button {
                container.extractTranscript { text in
                    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if clean.isEmpty {
                        store.showToast("没有读取到最近的对话内容")
                    } else {
                        UIPasteboard.general.string = clean
                        store.showToast("已复制最近对话（\(clean.count) 字），可用于上下文交接")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                    Text("复制最近对话")
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Theme.accent.opacity(0.16))
                .foregroundColor(Theme.accent2)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.bg2)
    }
}