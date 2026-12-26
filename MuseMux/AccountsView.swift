import SwiftUI

struct AccountsView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false

    private var accounts: [MuseAccount] {
        store.state.accounts.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned && !b.pinned }
            return a.createdAt < b.createdAt
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        headerCard
                        if accounts.isEmpty {
                            emptyCard
                        } else {
                            ForEach(accounts) { acc in
                                AccountCard(account: acc)
                            }
                            Text("每个账号使用独立的 WebKit 数据容器，Cookie / localStorage 互不互通")
                                .font(.caption)
                                .foregroundColor(Theme.sub)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("MuseMux")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.accent)
                    }
                    .accessibilityLabel("添加账号")
                }
            }
            .sheet(isPresented: $showAdd) {
                AddAccountSheet()
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 52, height: 52)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("多账号工作台")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                Text("\(store.state.accounts.count) 个 Muse 账号 · \(store.state.apiMembers.count) 个 API 成员 · 离线可用")
                    .font(.caption)
                    .foregroundColor(Theme.sub)
            }
            Spacer()
        }
        .padding(16)
        .cardStyle()
    }

    private var emptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 42))
                .foregroundStyle(Theme.accent)
            Text("还没有账号")
                .font(.headline)
                .foregroundColor(Theme.text)
            Text("添加一个账号，在独立容器里登录 muse.ai；可添加多个账号随时切换，Cookie 互不干扰。")
                .font(.subheadline)
                .foregroundColor(Theme.sub)
                .multilineTextAlignment(.center)
            Button {
                showAdd = true
            } label: {
                Label("添加第一个账号", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .cardStyle()
    }
}

struct AccountCard: View {
    @EnvironmentObject var store: AppStore
    let account: MuseAccount
    @State private var showEdit = false
    @State private var showDelete = false

    private var statusInfo: (String, Color) {
        if account.authState == "authenticated" {
            if account.botState == "working" { return ("工作中", Theme.amber) }
            return ("已登录", Theme.green)
        }
        if account.authState == "logged_out" { return ("未登录", Theme.red) }
        if account.lastSeenAt > 0 { return ("已打开", Theme.accent) }
        return ("未打开", Theme.sub)
    }

    private var avatarGradient: LinearGradient {
        let palettes: [[UInt]] = [[0x3B82F6, 0x22D3EE], [0x8B5CF6, 0xEC4899], [0x10B981, 0x84CC16], [0xF59E0B, 0xEF4444], [0x6366F1, 0x06B6D4]]
        let seed = abs(account.id.hashValue) % palettes.count
        let p = palettes[seed]
        return LinearGradient(colors: [Color(hex: p[0]), Color(hex: p[1])], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(destination: AccountWebScreen(accountId: account.id)) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(avatarGradient).frame(width: 46, height: 46)
                        Text(String(account.alias.trimmingCharacters(in: .whitespaces).prefix(1)).isEmpty ? "M" : String(account.alias.trimmingCharacters(in: .whitespaces).prefix(1)))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(.white)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(account.alias.isEmpty ? "未命名账号" : account.alias)
                                .font(.headline)
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                            if account.pinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundColor(Theme.amber)
                            }
                            if !account.tag.isEmpty {
                                Text(account.tag)
                                    .font(.caption2)
                                    .foregroundColor(Theme.accent2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent2.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }
                        HStack(spacing: 6) {
                            Circle().fill(statusInfo.1).frame(width: 7, height: 7)
                            Text(statusInfo.0)
                                .font(.caption)
                                .foregroundColor(statusInfo.1)
                            if let used = account.quotaUsed {
                                Text("· 用量 \(used)%")
                                    .font(.caption)
                                    .foregroundColor(used >= 90 ? Theme.red : Theme.sub)
                            }
                        }
                        if let used = account.quotaUsed {
                            ProgressView(value: Double(used), total: 100)
                                .tint(used >= 90 ? Theme.red : Theme.accent)
                                .frame(height: 4)
                        }
                        if !account.note.isEmpty {
                            Text(account.note)
                                .font(.caption2)
                                .foregroundColor(Theme.sub)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    store.togglePin(account)
                } label: {
                    Label(account.pinned ? "取消置顶" : "置顶", systemImage: "pin")
                }
                Button {
                    showEdit = true
                } label: {
                    Label("编辑资料", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    showDelete = true
                } label: {
                    Label("删除账号及独立数据", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundColor(Theme.sub)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
        }
        .padding(14)
        .cardStyle()
        .sheet(isPresented: $showEdit) {
            EditAccountSheet(account: account)
        }
        .confirmationDialog("删除「\(account.alias)」？", isPresented: $showDelete, titleVisibility: .visible) {
            Button("删除账号及独立数据", role: .destructive) {
                store.deleteAccount(account)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该账号的独立容器数据（Cookie、缓存）会被一并清除，无法恢复。")
        }
    }
}

struct AddAccountSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var alias = ""
    @State private var tag = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("账号名称").font(.caption).foregroundColor(Theme.sub)
                        TextField("例如：主号 / 小号 A", text: $alias)
                            .textInputAutocapitalization(.never)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("标签（可选）").font(.caption).foregroundColor(Theme.sub)
                        TextField("例如：Pro / 学生", text: $tag)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注（可选）").font(.caption).foregroundColor(Theme.sub)
                        TextField("仅本地保存", text: $note)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    Text("创建后打开该账号，在独立容器内登录 muse.ai。每个账号的 Cookie 和本地存储完全隔离。")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("添加账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("创建") {
                        let name = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                        _ = store.addAccount(alias: name.isEmpty ? "Muse \(store.state.accounts.count + 1)" : name, tag: tag, note: note)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct EditAccountSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MuseAccount

    init(account: MuseAccount) {
        _draft = State(initialValue: account)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("账号名称").font(.caption).foregroundColor(Theme.sub)
                        TextField("名称", text: $draft.alias)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("标签").font(.caption).foregroundColor(Theme.sub)
                        TextField("标签", text: $draft.tag)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注").font(.caption).foregroundColor(Theme.sub)
                        TextField("备注", text: $draft.note)
                            .padding(12)
                            .background(Theme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(Theme.text)
                    }
                    Toggle(isOn: $draft.pinned) {
                        Text("置顶账号").foregroundColor(Theme.text)
                    }
                    .tint(Theme.accent)
                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        let name = draft.alias.trimmingCharacters(in: .whitespacesAndNewlines)
                        if name.isEmpty { draft.alias = "未命名账号" }
                        store.updateAccount(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}