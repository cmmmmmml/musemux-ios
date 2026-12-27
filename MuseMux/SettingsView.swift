import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: MuseStore
    @State private var confirmDelete: MuseAccount?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("MuseMux 3.0 原生版").font(.headline)
                            Text("纯 SwiftUI 界面 + 原生 Muse 网关协议（Noise_XX_25519_AESGCM_SHA256 加密 WebSocket）。聊天、会话、空间直接调用 muse.ai / hatch.metaaivm.com 接口；仅添加账号时打开一次官方登录页读取 hatch_sess，之后全程原生协议，不使用 DOM 注入。")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.62))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .glassCard()

                        Text("账号管理").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        if store.accounts.isEmpty {
                            Text("暂无账号").font(.footnote).foregroundStyle(.white.opacity(0.5)).glassCard()
                        } else {
                            ForEach(store.accounts) { account in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(account.name).font(.subheadline.weight(.semibold))
                                        Text("节点的原生协议 ID：\(account.nodeId.prefix(8))…")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.white.opacity(0.48))
                                    }
                                    Spacer()
                                    Button {
                                        store.activeAccountId = account.id
                                    } label: {
                                        Text(store.activeAccountId == account.id ? "当前" : "设为当前")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10).padding(.vertical, 6)
                                            .background(Capsule().fill(Color.white.opacity(0.1)))
                                    }
                                    .disabled(store.activeAccountId == account.id)
                                    Button(role: .destructive) {
                                        confirmDelete = account
                                    } label: {
                                        Image(systemName: "trash")
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(Color.red.opacity(0.16)))
                                            .foregroundStyle(Color(red: 1.0, green: 0.5, blue: 0.5))
                                    }
                                }
                                .glassCard()
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("接口清单").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                            Text("• 登录验证：POST /api/auth/check、GET /api/session、POST /api/hatch/token\n• 会话列表：GET /api/session/list；新对话：POST /session/start\n• 聊天记录：GET /chat/history；发送消息：POST /chat/stream（Noise 原生协议）\n• 空间：GET /spaces/v2")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.58))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard()

                        Text("多账号同时登录属于非官方用法，可能触发平台风控，请自行评估。").font(.caption2).foregroundStyle(.white.opacity(0.4))
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("设置")
            .alert("删除账号？", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
                Button("取消", role: .cancel) { confirmDelete = nil }
                Button("删除", role: .destructive) {
                    if let a = confirmDelete { store.deleteAccount(a) }
                    confirmDelete = nil
                }
            } message: {
                Text("只会删除本机保存的账号与连接，不影响 Muse 服务器数据。")
            }
        }
    }
}