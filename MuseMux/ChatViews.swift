import SwiftUI
import UIKit

// MARK: - Small shared components

struct MemberChip: View {
    let name: String
    let kind: String
    let active: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(kind == "Muse" ? Theme.accent : Theme.accent2)
                .frame(width: 6, height: 6)
            Text(name)
                .font(.caption.weight(.medium))
                .foregroundColor(active ? Theme.text : Theme.sub)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(active ? Theme.card2 : Theme.card)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
    }
}

// MARK: - Group list

struct ThreadsView: View {
    @EnvironmentObject var store: AppStore
    @State private var showNew = false

    private var groups: [ChatThread] {
        store.state.threads.filter { $0.isGroup }.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        if groups.isEmpty {
                            emptyCard
                        } else {
                            ForEach(groups) { t in
                                NavigationLink(destination: ChatScreen(threadId: t.id)) {
                                    ThreadRow(thread: t)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        store.deleteThread(t.id)
                                    } label: {
                                        Label("删除群聊", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNew = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundColor(Theme.accent)
                    }
                    .accessibilityLabel("新建群聊")
                }
            }
            .sheet(isPresented: $showNew) {
                NewGroupSheet()
            }
        }
    }

    private var emptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 40))
                .foregroundColor(Theme.accent)
            Text("还没有群聊")
                .font(.headline)
                .foregroundColor(Theme.text)
            Text("把多个 Muse 账号和 API 成员拉进同一个群聊，可以并行提问，也可以按顺序接力回答。聊天记录保存在本地，离线也能看。")
                .font(.subheadline)
                .foregroundColor(Theme.sub)
                .multilineTextAlignment(.center)
            Button {
                showNew = true
            } label: {
                Label("新建群聊", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .cardStyle()
    }
}

struct ThreadRow: View {
    let thread: ChatThread

    private var lastPreview: String {
        guard let m = thread.messages.last else { return "还没有消息" }
        if m.status == "sending" { return "\(m.senderName) 正在思考…" }
        if m.status == "error" { return "\(m.senderName)：发送失败" }
        return "\(m.senderName)：\(m.text)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.accent.opacity(0.18))
                        .frame(width: 36, height: 36)
                    Image(systemName: "person.3.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.accent2)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(thread.title)
                        .font(.headline)
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    Text("\(thread.memberKeys.count) 位成员 · \(modeName(thread.mode))")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
                Spacer()
                Text(relativeTime(thread.updatedAt))
                    .font(.caption2)
                    .foregroundColor(Theme.sub)
            }
            Text(lastPreview)
                .font(.subheadline)
                .foregroundColor(Theme.sub)
                .lineLimit(1)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(thread.memberKeys, id: \.self) { key in
                        Text(keyLabel(key))
                            .font(.caption2)
                            .foregroundColor(Theme.sub)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.card2)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func keyLabel(_ key: String) -> String {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            return (parts[0] == "muse" ? "Muse " : "API ") + String(parts[1].prefix(6))
        }
        return key
    }

    private func modeName(_ mode: String) -> String {
        if mode == "relay" { return "接力模式" }
        if mode == "commander" { return "指挥官模式" }
        return "并行模式"
    }
}

struct NewGroupSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var selected: Set<String> = []
    @State private var mode = "parallel"

    private var allKeys: [String] {
        let muses = store.state.accounts.map { store.memberKey(.muse, $0.id) }
        let apis = store.state.apiMembers.map { store.memberKey(.api, $0.id) }
        return muses + apis
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("群聊名称").font(.caption).foregroundColor(Theme.sub)
                            TextField("例如：作业攻坚组", text: $title)
                                .padding(12)
                                .background(Theme.card2)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundColor(Theme.text)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("调度模式").font(.caption).foregroundColor(Theme.sub)
                            Picker("调度模式", selection: $mode) {
                                Text("并行").tag("parallel")
                                Text("接力").tag("relay")
                                Text("指挥官").tag("commander")
                            }
                            .pickerStyle(.segmented)
                            Text(mode == "relay" ? "按成员顺序依次回答，后一位会看到前一位的回答。" : (mode == "commander" ? "所有成员先并行回答，再由第一位成员综合汇总出最终结论。" : "所有成员同时收到同一个问题，各自回答。"))
                                .font(.caption2)
                                .foregroundColor(Theme.sub)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("选择成员（\(selected.count)）").font(.caption).foregroundColor(Theme.sub)
                            if allKeys.isEmpty {
                                Text("请先到「账号」页添加 Muse 账号，或在「单聊」页添加 API 成员")
                                    .font(.caption)
                                    .foregroundColor(Theme.amber)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.amber.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                ForEach(allKeys, id: \.self) { key in
                                    Button {
                                        if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: selected.contains(key) ? "checkmark.circle.fill" : "circle")
                                                .foregroundColor(selected.contains(key) ? Theme.accent : Theme.sub)
                                            Text(store.memberLabel(key))
                                                .foregroundColor(Theme.text)
                                            Spacer()
                                            Text(store.memberKind(key))
                                                .font(.caption2)
                                                .foregroundColor(Theme.sub)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Theme.card2)
                                                .clipShape(Capsule())
                                        }
                                        .padding(12)
                                        .background(Theme.card)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("新建群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("创建") {
                        let keys = allKeys.filter { selected.contains($0) }
                        _ = store.createThread(title: title, memberKeys: keys, isGroup: true, mode: mode)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(selected.isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Direct list

struct DirectView: View {
    @EnvironmentObject var store: AppStore
    @State private var path: [String] = []
    @State private var showAddAPI = false
    @State private var showManageAPI = false

    private var directs: [ChatThread] {
        store.state.threads.filter { !$0.isGroup }.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        startSection
                        if !directs.isEmpty {
                            Text("最近单聊")
                                .font(.caption)
                                .foregroundColor(Theme.sub)
                                .padding(.horizontal, 4)
                            ForEach(directs) { t in
                                NavigationLink(destination: ChatScreen(threadId: t.id)) {
                                    ThreadRow(thread: t)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        store.deleteThread(t.id)
                                    } label: {
                                        Label("删除对话", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("单聊")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                ChatScreen(threadId: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showAddAPI = true
                        } label: {
                            Label("添加 API 成员", systemImage: "plus")
                        }
                        Button {
                            showManageAPI = true
                        } label: {
                            Label("管理 API 成员", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundColor(Theme.accent)
                    }
                }
            }
            .sheet(isPresented: $showAddAPI) {
                AddAPIMemberSheet()
            }
            .sheet(isPresented: $showManageAPI) {
                APIManageSheet()
            }
        }
    }

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("开始新对话")
                .font(.caption)
                .foregroundColor(Theme.sub)
                .padding(.horizontal, 4)
            if store.state.accounts.isEmpty && store.state.apiMembers.isEmpty {
                Text("还没有可对话的成员，请先添加 Muse 账号或 API 成员。")
                    .font(.subheadline)
                    .foregroundColor(Theme.sub)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
            }
            ForEach(store.state.accounts) { acc in
                Button {
                    path.append(store.startDirect(memberKey: store.memberKey(.muse, acc.id)))
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(Theme.accent.opacity(0.18)).frame(width: 38, height: 38)
                            Text(String(acc.alias.prefix(1)).isEmpty ? "M" : String(acc.alias.prefix(1)))
                                .font(.headline)
                                .foregroundColor(Theme.accent2)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(acc.alias.isEmpty ? "Muse 账号" : acc.alias)
                                .font(.headline)
                                .foregroundColor(Theme.text)
                            Text("Muse 账号 · 独立登录态")
                                .font(.caption2)
                                .foregroundColor(Theme.sub)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Theme.sub)
                    }
                    .padding(13)
                    .cardStyle(radius: 15)
                }
                .buttonStyle(.plain)
            }
            ForEach(store.state.apiMembers) { m in
                Button {
                    path.append(store.startDirect(memberKey: store.memberKey(.api, m.id)))
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(Theme.accent2.opacity(0.16)).frame(width: 38, height: 38)
                            Image(systemName: "network")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Theme.accent2)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name.isEmpty ? "API 成员" : m.name)
                                .font(.headline)
                                .foregroundColor(Theme.text)
                            Text("API · \(m.model.isEmpty ? "默认模型" : m.model)")
                                .font(.caption2)
                                .foregroundColor(Theme.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Theme.sub)
                    }
                    .padding(13)
                    .cardStyle(radius: 15)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AddAPIMemberSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var systemPrompt = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        apiField("显示名称", placeholder: "例如：DeepSeek / 自建 API", text: $name)
                        apiField("Base URL", placeholder: "https://api.openai.com/v1", text: $baseURL)
                        apiField("API Key", placeholder: "sk-…（仅保存在本机）", text: $apiKey, secure: true)
                        apiField("模型", placeholder: "例如：gpt-4o-mini / deepseek-chat", text: $model)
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
                        Text("使用 OpenAI 兼容的 /chat/completions 接口；API Key 只保存在本机，不会上传或同步。")
                            .font(.caption2)
                            .foregroundColor(Theme.sub)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("添加 API 成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        var m = APIMember()
                        m.id = UUID().uuidString
                        m.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "API 成员" : name
                        m.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        m.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        m.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
                        m.systemPrompt = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.addAPIMember(m)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func apiField(_ label: String, placeholder: String, text: Binding<String>, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.caption).foregroundColor(Theme.sub)
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(Theme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundColor(Theme.text)
        }
    }
}

struct APIManageSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        if store.state.apiMembers.isEmpty {
                            Text("还没有 API 成员")
                                .font(.subheadline)
                                .foregroundColor(Theme.sub)
                                .padding(24)
                        } else {
                            ForEach(store.state.apiMembers) { m in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(m.name).font(.headline).foregroundColor(Theme.text)
                                        Text(m.baseURL).font(.caption2).foregroundColor(Theme.sub).lineLimit(1)
                                        Text("模型：\(m.model.isEmpty ? "默认" : m.model)")
                                            .font(.caption2)
                                            .foregroundColor(Theme.sub)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        store.deleteAPIMember(m)
                                    } label: {
                                        Text("删除")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Theme.red.opacity(0.16))
                                            .foregroundColor(Theme.red)
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(14)
                                .cardStyle(radius: 15)
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("API 成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Chat screen

struct ChatScreen: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let threadId: String
    @State private var draft = ""
    @State private var showDeleteConfirm = false

    private var thread: ChatThread? {
        store.state.threads.first(where: { $0.id == threadId })
    }

    private var scrollTrigger: String {
        guard let t = thread, let last = t.messages.last else { return "0" }
        return "\(t.messages.count)-\(last.text.count)-\(last.status)"
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                if let t = thread {
                    memberBar(t)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if let t = thread {
                                if t.messages.isEmpty {
                                    VStack(spacing: 8) {
                                        Image(systemName: "text.bubble")
                                            .font(.system(size: 34))
                                            .foregroundColor(Theme.accent.opacity(0.8))
                                        Text("发送第一条消息开始对话")
                                            .font(.subheadline)
                                            .foregroundColor(Theme.sub)
                                    }
                                    .padding(.top, 60)
                                }
                                ForEach(t.messages) { m in
                                    MessageRow(msg: m)
                                }
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 14)
                        .padding(.bottom, 10)
                    }
                    .onChange(of: scrollTrigger) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
                composer
            }
        }
        .navigationTitle(thread?.title ?? "对话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let t = thread, t.isGroup {
                    Button {
                        store.continueDiscussion(threadId: threadId)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundColor(Theme.accent2)
                    }
                    .accessibilityLabel("续议一轮")
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(Theme.red)
                }
            }
        }
        .confirmationDialog("删除这个对话？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除对话记录", role: .destructive) {
                store.deleteThread(threadId)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func quotaUsed(for key: String) -> Int? {
        guard key.hasPrefix("muse:") else { return nil }
        let id = String(key.dropFirst(5))
        return store.state.accounts.first(where: { $0.id == id })?.quotaUsed
    }

    private func modeShort(_ mode: String) -> String {
        if mode == "relay" { return "接力" }
        if mode == "commander" { return "指挥官" }
        return "并行"
    }

    private func memberBar(_ t: ChatThread) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(t.memberKeys, id: \.self) { key in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(key.hasPrefix("muse:") ? Theme.accent : Theme.accent2)
                                    .frame(width: 6, height: 6)
                                Text(store.memberLabel(key))
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(Theme.text)
                                if let used = quotaUsed(for: key) {
                                    Text("\(used)%")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(used >= 90 ? Theme.red : Theme.sub)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background((quotaUsed(for: key) ?? 0) >= 90 ? Theme.red.opacity(0.16) : Theme.card)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke((quotaUsed(for: key) ?? 0) >= 90 ? Theme.red.opacity(0.45) : Theme.stroke, lineWidth: 1))
                        }
                    }
                }
                if t.isGroup {
                    Text(modeShort(t.mode))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(Theme.accent2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.accent2.opacity(0.12))
                        .clipShape(Capsule())
                }
            }
            if t.isGroup && t.mode != "relay" {
                Text("消息界面为原生 UI；Muse 账号通过已登录会话发送，API 成员走原生流式请求；标红账号额度 ≥90%")
                    .font(.caption2)
                    .foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.bg2)
        .overlay(Divider().background(Theme.stroke), alignment: .bottom)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("输入消息…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card2)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .foregroundColor(Theme.text)
                .textInputAutocapitalization(.never)
            Button {
                let text = draft
                draft = ""
                store.sendMessage(threadId: threadId, text: text)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 34))
                    .foregroundColor(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.sub.opacity(0.45) : Theme.accent)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("发送")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.bg2)
        .overlay(Divider().background(Theme.stroke), alignment: .top)
    }
}

struct MessageRow: View {
    let msg: ChatMessage

    private var isUser: Bool { msg.role == "user" }

    var body: some View {
        content
            .contextMenu {
                Button {
                    UIPasteboard.general.string = msg.text
                } label: {
                    Label("复制文本", systemImage: "doc.on.doc")
                }
            }
    }

    private var content: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
            if !isUser {
                HStack(spacing: 6) {
                    Text(msg.senderName)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.accent2)
                    if let ch = msg.channel {
                        Text(ch == "dom" ? "Muse · DOM" : "API")
                            .font(.caption2)
                            .foregroundColor(Theme.sub)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.card2)
                            .clipShape(Capsule())
                    }
                }
            }
            Group {
                if msg.status == "sending" {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.accent2).scaleEffect(0.8)
                        Text("正在思考…")
                            .font(.subheadline)
                            .foregroundColor(Theme.sub)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                } else if msg.status == "error" {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(Theme.red)
                        Text(msg.error ?? "发送失败")
                            .font(.subheadline)
                            .foregroundColor(Theme.red)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                } else {
                    Text(msg.text)
                        .font(.body)
                        .foregroundColor(isUser ? .white : Theme.text)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isUser ? Theme.accent : (msg.status == "error" ? Theme.red.opacity(0.12) : (msg.status == "sending" ? Theme.card.opacity(0.75) : Theme.card)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(msg.status == "error" ? Theme.red.opacity(0.35) : Theme.stroke, lineWidth: 1)
            )
            .frame(maxWidth: 300, alignment: isUser ? .trailing : .leading)

            Text(fmtShortTime(msg.ts))
                .font(.caption2)
                .foregroundColor(Theme.sub.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }
}