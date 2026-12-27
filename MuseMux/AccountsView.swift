import SwiftUI
import UIKit

struct AccountsView: View {
    @EnvironmentObject private var store: MuseStore
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        headerCard
                        if store.accounts.isEmpty {
                            emptyCard
                        } else {
                            ForEach(store.accounts) { account in
                                let session = store.session(for: account)
                                NavigationLink {
                                    AccountWorkspaceView(session: session, embedded: false)
                                        .onAppear { store.activeAccountId = account.id }
                                } label: {
                                    AccountCard(session: session, account: account, isActive: store.activeAccountId == account.id)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("全部聊天、会话、空间均直接走 Muse 原生网关（Noise 加密 WebSocket + HTTPS 接口），App 内没有 WKWebView / 网页壳。")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("MuseMux")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddAccountSheet()
                    .environmentObject(store)
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.22, green: 0.48, blue: 1.0), Color(red: 0.15, green: 0.30, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 56, height: 56)
                Text("M").font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("原生多账号工作站").font(.headline)
                Text("\(store.accounts.count) 个账号 · 独立会话 · 点击即发消息")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.62))
            }
            Spacer()
        }
        .glassCard()
    }

    private var emptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color(red: 0.45, green: 0.7, blue: 1.0))
            Text("还没有 Muse 账号").font(.headline)
            Text("点右上角 +，用 Muse 官方登录页一键登录，App 自动抓取 hatch_sess 并直接调用 muse.ai 接口验证。")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.6))
            Button {
                showAdd = true
            } label: {
                Text("添加账号").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22).padding(.vertical, 10)
                    .background(Capsule().fill(Color(red: 0.25, green: 0.52, blue: 1.0)))
                    .foregroundStyle(.white)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .glassCard()
    }
}

struct AccountCard: View {
    @ObservedObject var session: AccountSession
    let account: MuseAccount
    let isActive: Bool

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(isActive ? Color(red: 0.25, green: 0.55, blue: 1.0) : Color.white.opacity(0.12))
                    .frame(width: 42, height: 42)
                Text(String(account.name.prefix(1)).uppercased())
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(account.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    StatusPill(text: statusText, ok: session.status.connected)
                    if isActive {
                        Text("当前").font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(red: 0.55, green: 0.78, blue: 1.0))
                    }
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isActive ? Color(red: 0.16, green: 0.32, blue: 0.62).opacity(0.45) : Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(isActive ? Color(red: 0.35, green: 0.62, blue: 1.0).opacity(0.7) : Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private var statusText: String {
        if session.status.connecting { return "连接中" }
        if session.status.connected { return "原生协议在线" }
        return "点击进入并连接"
    }
}

struct AddAccountSheet: View {
    @EnvironmentObject private var store: MuseStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var cookie = ""
    @State private var busy = false
    @State private var errorText = ""
    @State private var showWebLogin = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("账号备注名").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                            TextField("例如：小号 1", text: $name)
                                .textInputAutocapitalization(.never)
                                .padding(13)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                        }

                        // Recommended one-tap login: official Muse page runs only to obtain hatch_sess.
                        VStack(alignment: .leading, spacing: 9) {
                            Button {
                                showWebLogin = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "person.badge.key.fill")
                                    Text("网页登录 Muse（自动抓取会话密钥）")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.24, green: 0.5, blue: 1.0)))
                                .foregroundStyle(.white)
                            }
                            Text("点上面按钮会打开 Muse 官方登录页；登录成功后 App 自动读取 hatch_sess，调用 muse.ai 的原生接口验证并保存。关闭登录页后，聊天、空间、发消息都不再用网页。")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack {
                            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                            Text("或手动粘贴").font(.caption2).foregroundStyle(.white.opacity(0.4)).fixedSize()
                            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Muse 会话密钥（hatch_sess）").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                            SecureField("hatch_sess=... 或只粘贴 hatch_sess 的值", text: $cookie)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(13)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                            Button {
                                if let s = UIPasteboard.general.string { cookie = s }
                            } label: {
                                Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                                    .font(.footnote.weight(.medium))
                            }
                        }

                        if !errorText.isEmpty {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.12)))
                        }

                        Button {
                            Task { await login() }
                        } label: {
                            HStack(spacing: 8) {
                                if busy { ProgressView().tint(.white) }
                                Text(busy ? "正在直接调用 muse.ai 接口验证…" : "验证并登录")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.24, green: 0.5, blue: 1.0)))
                            .foregroundStyle(.white)
                        }
                        .disabled(busy || cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        VStack(alignment: .leading, spacing: 7) {
                            Label("仅登录使用官方网页 · 聊天走原生接口", systemImage: "lock.shield")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color(red: 0.62, green: 0.82, blue: 1.0))
                            Text("登录会依次调用：POST /api/auth/check → GET /api/session → POST /api/hatch/token，验证通过后把账号保存到本机，离线也能打开 App 界面。")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.58))
                                .fixedSize(horizontal: false, vertical: true)
                            Text("会话密钥来自已在浏览器登录 muse.ai 的账号（开发者工具 → Application → Cookies → https://muse.ai → hatch_sess）。")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.45))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))
                    }
                    .padding(18)
                }
            }
            .navigationTitle("添加 Muse 账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showWebLogin) {
                MuseLoginSheet(accountName: name) { verifiedCookie, vmId in
                    _ = store.addAccount(name: name, cookie: verifiedCookie, vmId: vmId)
                    showWebLogin = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func login() async {
        busy = true
        errorText = ""
        defer { busy = false }
        do {
            let verified = try await MuseREST.validate(cookie: cookie)
            _ = store.addAccount(name: name, cookie: verified.cookie, vmId: verified.vmId)
            dismiss()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}