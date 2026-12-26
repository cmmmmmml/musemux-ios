import SwiftUI

struct ThreadRoute: Identifiable, Hashable {
    let id: String
}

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
                                NavigationLink(destination: AccountDetailView(accountId: acc.id)) {
                                    AccountCard(account: acc)
                                }
                                .buttonStyle(.plain)
                            }
                            Text("每个账号拥有独立的接口地址、Key、模型、系统提示词与用量统计；全部保存在本机，离线也能管理。")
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
                Text("原生多账号工作台")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                Text("\(store.state.accounts.count) 个 API 账号 · 全原生界面 · 零网页容器")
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
            Text("添加一个 OpenAI 兼容接口账号：填写 Base URL、API Key 和模型，即可用原生界面单聊、拉群聊、并行或指挥官模式一起回答。")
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
    let account: MuseAccount

    private var avatarGradient: LinearGradient {
        let palettes: [[UInt]] = [[0x3B82F6, 0x22D3EE], [0x8B5CF6, 0xEC4899], [0x10B981, 0x84CC16], [0xF59E0B, 0xEF4444], [0x6366F1, 0x06B6D4]]
        let seed = abs(account.id.hashValue) % palettes.count
        let p = palettes[seed]
        return LinearGradient(colors: [Color(hex: p[0]), Color(hex: p[1])], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(avatarGradient).frame(width: 46, height: 46)
                Text(String(account.displayName.prefix(1)))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(account.displayName)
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
                    Circle()
                        .fill(account.isConfigured ? Theme.green : Theme.amber)
                        .frame(width: 7, height: 7)
                    Text(account.isConfigured ? "已配置" : "未配置接口")
                        .font(.caption)
                        .foregroundColor(account.isConfigured ? Theme.green : Theme.amber)
                    Text("· \(account.modelDisplay)")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                        .lineLimit(1)
                }
                if let used = account.quotaPercent, let limit = Optional(account.quotaLimitTokens) {
                    HStack(spacing: 8) {
                        ProgressView(value: Double(used), total: 100)
                            .tint(used >= 90 ? Theme.red : Theme.accent)
                            .frame(height: 4)
                        Text("\(fmtTokens(account.quotaUsedTokens)) / \(fmtTokens(limit))")
                            .font(.caption2)
                            .foregroundColor(used >= 90 ? Theme.red : Theme.sub)
                    }
                } else {
                    Text("已用 \(fmtTokens(account.quotaUsedTokens)) tokens · 未设月上限")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
                if let err = account.lastError, !err.isEmpty {
                    Text("最近错误：\(err)")
                        .font(.caption2)
                        .foregroundColor(Theme.red)
                        .lineLimit(1)
                } else if !account.note.isEmpty {
                    Text(account.note)
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(Theme.sub)
        }
        .padding(14)
        .cardStyle()
    }
}

struct AccountDetailView: View {
    @EnvironmentObject var store: AppStore
    let accountId: String
    @State private var showEdit = false
    @State private var showDelete = false
    @State private var route: ThreadRoute? = nil

    private var account: MuseAccount? {
        store.state.accounts.first(where: { $0.id == accountId })
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let acc = account {
                ScrollView {
                    VStack(spacing: 14) {
                        profileCard(acc)
                        configCard(acc)
                        usageCard(acc)
                        actions(acc)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            } else {
                Text("账号已删除")
                    .foregroundColor(Theme.sub)
            }
        }
        .navigationTitle(account?.displayName ?? "账号")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") { showEdit = true }
                    .fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showEdit) {
            if let acc = account {
                EditAccountSheet(account: acc)
            }
        }
        .navigationDestination(item: $route) { r in
            ChatScreen(threadId: r.id)
        }
        .confirmationDialog("删除「\(account?.displayName ?? "")」？", isPresented: $showDelete, titleVisibility: .visible) {
            Button("删除账号及用量", role: .destructive) {
                if let acc = account { store.deleteAccount(acc) }
                route = nil
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该账号会从所有群聊中移除，本地聊天记录保留。")
        }
    }

    private func profileCard(_ acc: MuseAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(acc.isConfigured ? Theme.green : Theme.amber)
                    .frame(width: 8, height: 8)
                Text(acc.isConfigured ? "接口已配置" : "尚未配置接口")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                if !acc.tag.isEmpty {
                    Text(acc.tag)
                        .font(.caption2)
                        .foregroundColor(Theme.accent2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.accent2.opacity(0.12))
                        .clipShape(Capsule())
                }
                Spacer()
            }
            if !acc.note.isEmpty {
                Text(acc.note)
                    .font(.subheadline)
                    .foregroundColor(Theme.sub)
            }
            if let err = acc.lastError, !err.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(Theme.red)
                    Text(err)
                        .font(.caption)
                        .foregroundColor(Theme.red)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func configCard(_ acc: MuseAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("接口配置")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.text)
            infoRow("Base URL", acc.baseURL.isEmpty ? "未填写" : acc.baseURL)
            infoRow("模型", acc.modelDisplay)
            infoRow("API Key", acc.apiKey.isEmpty ? "未填写" : maskKey(acc.apiKey))
            infoRow("系统提示词", acc.systemPrompt.isEmpty ? "无" : acc.systemPrompt)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func usageCard(_ acc: MuseAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("用量统计（本机）")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.text)
            HStack(spacing: 10) {
                statBox("已用 tokens", fmtTokens(acc.quotaUsedTokens))
                statBox("月上限", acc.quotaLimitTokens > 0 ? fmtTokens(acc.quotaLimitTokens) : "不限")
                statBox("已用比例", acc.quotaPercent.map { "\($0)%" } ?? "--")
            }
            HStack(spacing: 8) {
                if let ts = acc.quotaUpdatedAt {
                    Text("更新于 \(relativeTime(ts))")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
                if acc.lastUsedAt > 0 {
                    Text("· 最近使用 \(relativeTime(acc.lastUsedAt))")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
                Spacer()
                Button {
                    store.resetQuota(for: acc)
                } label: {
                    Text("重置用量")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.card2)
                        .foregroundColor(Theme.text)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func actions(_ acc: MuseAccount) -> some View {
        VStack(spacing: 10) {
            Button {
                route = ThreadRoute(id: store.startDirect(memberKey: store.memberKey(.muse, acc.id)))
            } label: {
                Label("开始对话", systemImage: "bubble.left.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                store.togglePin(acc)
            } label: {
                Label(acc.pinned ? "取消置顶" : "置顶账号", systemImage: "pin")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.accent.opacity(0.14))
                    .foregroundColor(Theme.accent2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                showDelete = true
            } label: {
                Label("删除账号", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.red.opacity(0.12))
                    .foregroundColor(Theme.red)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundColor(Theme.sub)
            Text(value)
                .font(.subheadline)
                .foregroundColor(Theme.text)
                .textSelection(.enabled)
                .lineLimit(4)
        }
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundColor(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.card2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func maskKey(_ key: String) -> String {
        if key.count <= 10 { return String(repeating: "•", count: max(4, key.count)) }
        return key.prefix(5) + "…" + key.suffix(4)
    }
}

/// 添加/编辑账号共用的表单内容
struct AccountFormFields: View {
    @Binding var alias: String
    @Binding var tag: String
    @Binding var note: String
    @Binding var baseURL: String
    @Binding var apiKey: String
    @Binding var model: String
    @Binding var systemPrompt: String
    @Binding var quotaLimitText: String

    var body: some View {
        Group {
            field("账号名称", placeholder: "例如：主号 / DeepSeek / 小号 A", text: $alias)
            field("标签（可选）", placeholder: "例如：Pro / 学生 / 自建", text: $tag)
            field("Base URL", placeholder: "https://api.openai.com/v1", text: $baseURL, url: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("API Key（仅保存在本机）").font(.caption).foregroundColor(Theme.sub)
                SecureField("sk-…", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            field("模型", placeholder: "例如：gpt-4o-mini / deepseek-chat", text: $model)
            VStack(alignment: .leading, spacing: 8) {
                Text("系统提示词（可选）").font(.caption).foregroundColor(Theme.sub)
                TextEditor(text: $systemPrompt)
                    .frame(minHeight: 90)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            field("月额度上限（tokens，可选，0 或留空表示不限）", placeholder: "例如：1000000", text: $quotaLimitText, number: true)
            field("备注（可选）", placeholder: "仅本地保存", text: $note)
            Text("支持任意 OpenAI 兼容的 /chat/completions 接口；账号、Key、对话全部保存在本机，界面完全离线可用，发消息时才联网。")
                .font(.caption2)
                .foregroundColor(Theme.sub)
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, url: Bool = false, number: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.caption).foregroundColor(Theme.sub)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(number ? .numberPad : (url ? .URL : .default))
                .padding(12)
                .background(Theme.card2)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundColor(Theme.text)
        }
    }
}

struct AddAccountSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var alias = ""
    @State private var tag = ""
    @State private var note = ""
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var systemPrompt = ""
    @State private var quotaLimitText = ""
    @State private var didPrefill = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        AccountFormFields(
                            alias: $alias, tag: $tag, note: $note,
                            baseURL: $baseURL, apiKey: $apiKey, model: $model,
                            systemPrompt: $systemPrompt, quotaLimitText: $quotaLimitText
                        )
                    }
                    .padding(18)
                }
            }
            .navigationTitle("添加账号")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !didPrefill {
                    didPrefill = true
                    if baseURL.isEmpty { baseURL = store.state.settings.defaultBaseURL }
                    if model.isEmpty { model = store.state.settings.defaultModel }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("创建") {
                        let name = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                        let limit = Int(quotaLimitText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                        _ = store.addAccount(
                            alias: name.isEmpty ? "账号 \(store.state.accounts.count + 1)" : name,
                            tag: tag,
                            note: note,
                            baseURL: baseURL,
                            apiKey: apiKey,
                            model: model,
                            systemPrompt: systemPrompt,
                            quotaLimitTokens: limit
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
    @State private var quotaLimitText: String

    init(account: MuseAccount) {
        _draft = State(initialValue: account)
        _quotaLimitText = State(initialValue: account.quotaLimitTokens > 0 ? String(account.quotaLimitTokens) : "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        AccountFormFields(
                            alias: $draft.alias,
                            tag: $draft.tag,
                            note: $draft.note,
                            baseURL: $draft.baseURL,
                            apiKey: $draft.apiKey,
                            model: $draft.model,
                            systemPrompt: $draft.systemPrompt,
                            quotaLimitText: $quotaLimitText
                        )
                    }
                    .padding(18)
                }
            }
            .navigationTitle("编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        if draft.alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            draft.alias = "未命名账号"
                        }
                        draft.quotaLimitTokens = Int(quotaLimitText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                        draft.lastError = nil
                        store.updateAccount(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(draft.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}