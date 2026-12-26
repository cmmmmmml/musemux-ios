import Foundation
import SwiftUI
import WebKit

@MainActor
final class AppStore: ObservableObject {
    @Published var state: AppState = AppState()
    @Published var toast: String? = nil

    private var containers: [String: MuseContainer] = [:]
    private var saveTask: Task<Void, Never>? = nil
    private let fileURL: URL

    init() {
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MuseMux", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("state.json")
        load()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode(AppState.self, from: data) {
            state = decoded
        }
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func exportJSONString() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(state), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    func clearAllData() {
        for c in containers.values { c.webView.stopLoading() }
        containers.removeAll()
        let ids = state.accounts.map { $0.id }
        state = AppState()
        saveNow()
        if #available(iOS 17.0, *) {
            for id in ids {
                if let u = UUID(uuidString: id) {
                    WKWebsiteDataStore.remove(forIdentifier: u) { _ in }
                }
            }
        }
    }

    // MARK: - Accounts

    func addAccount(alias: String, tag: String, note: String) -> MuseAccount {
        var a = MuseAccount()
        a.id = UUID().uuidString
        a.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        a.tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        a.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        state.accounts.append(a)
        scheduleSave()
        return a
    }

    func updateAccount(_ account: MuseAccount) {
        guard let i = state.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        state.accounts[i] = account
        scheduleSave()
        containers[account.id]?.applyFlags(settings: state.settings)
    }

    func togglePin(_ account: MuseAccount) {
        guard let i = state.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        state.accounts[i].pinned.toggle()
        scheduleSave()
    }

    func deleteAccount(_ account: MuseAccount) {
        containers[account.id]?.webView.stopLoading()
        containers[account.id] = nil
        state.accounts.removeAll { $0.id == account.id }
        let key = memberKey(.muse, account.id)
        for i in state.threads.indices {
            state.threads[i].memberKeys.removeAll { $0 == key }
        }
        state.threads.removeAll { $0.memberKeys.isEmpty }
        scheduleSave()
        if #available(iOS 17.0, *) {
            if let u = UUID(uuidString: account.id) {
                WKWebsiteDataStore.remove(forIdentifier: u) { _ in }
            }
        }
    }

    func container(for account: MuseAccount) -> MuseContainer {
        if let c = containers[account.id] {
            c.applyFlags(settings: state.settings)
            return c
        }
        let url = URL(string: state.settings.museURL) ?? URL(string: "https://muse.ai/")!
        let c = MuseContainer(accountId: account.id, museURL: url, settings: state.settings)
        let aid = account.id
        c.onStatus = { [weak self] auth, bot, used, rem, ts in
            Task { @MainActor in
                self?.applyStatus(accountId: aid, auth: auth, bot: bot, used: used, remaining: rem, updatedAt: ts)
            }
        }
        containers[account.id] = c
        return c
    }

    func applyStatus(accountId: String, auth: String, bot: String, used: Int?, remaining: Int?, updatedAt: Double) {
        guard let i = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        var a = state.accounts[i]
        var changed = false
        if a.authState != auth { a.authState = auth; changed = true }
        if a.botState != bot { a.botState = bot; changed = true }
        if let used = used, a.quotaUsed != used { a.quotaUsed = used; changed = true }
        if let remaining = remaining, a.quotaRemaining != remaining { a.quotaRemaining = remaining; changed = true }
        if updatedAt > 0, a.quotaUpdatedAt != updatedAt { a.quotaUpdatedAt = updatedAt; changed = true }
        a.lastSeenAt = Date().timeIntervalSince1970
        state.accounts[i] = a
        if changed { scheduleSave() }
    }

    func refreshQuota(for account: MuseAccount) {
        let c = container(for: account)
        c.scanQuota()
    }

    func refreshAllQuotas() {
        for account in state.accounts {
            if containers[account.id] != nil {
                containers[account.id]?.scanQuota()
            }
        }
        showToast("已刷新已打开账号的额度；未打开的账号点「打开」后自动同步")
    }

    // MARK: - API members

    func addAPIMember(_ member: APIMember) {
        var m = member
        if m.id.isEmpty { m.id = UUID().uuidString }
        state.apiMembers.append(m)
        scheduleSave()
    }

    func deleteAPIMember(_ member: APIMember) {
        state.apiMembers.removeAll { $0.id == member.id }
        let key = memberKey(.api, member.id)
        for i in state.threads.indices {
            state.threads[i].memberKeys.removeAll { $0 == key }
        }
        state.threads.removeAll { $0.memberKeys.isEmpty }
        scheduleSave()
    }

    // MARK: - Settings

    func settingsChanged() {
        scheduleSave()
        for c in containers.values { c.applyFlags(settings: state.settings) }
    }

    func showToast(_ text: String) {
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self?.toast == text { self?.toast = nil }
        }
    }

    // MARK: - Member keys

    enum MemberKind: String { case muse, api }

    func memberKey(_ kind: MemberKind, _ id: String) -> String { "\(kind.rawValue):\(id)" }

    func memberLabel(_ key: String) -> String {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return key }
        if parts[0] == "muse", let a = state.accounts.first(where: { $0.id == parts[1] }) {
            return a.alias.isEmpty ? "Muse" : a.alias
        }
        if parts[0] == "api", let m = state.apiMembers.first(where: { $0.id == parts[1] }) {
            return m.name.isEmpty ? "API" : m.name
        }
        return key
    }

    func memberKind(_ key: String) -> String {
        key.hasPrefix("muse:") ? "Muse" : (key.hasPrefix("api:") ? "API" : "其他")
    }

    // MARK: - Threads

    @discardableResult
    func createThread(title: String, memberKeys: [String], isGroup: Bool, mode: String) -> ChatThread {
        var t = ChatThread()
        t.id = UUID().uuidString
        t.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.title.isEmpty { t.title = isGroup ? "未命名群聊" : "新对话" }
        t.memberKeys = memberKeys
        t.isGroup = isGroup
        t.mode = mode
        let now = Date().timeIntervalSince1970
        t.createdAt = now
        t.updatedAt = now
        state.threads.insert(t, at: 0)
        scheduleSave()
        return t
    }

    @discardableResult
    func startDirect(memberKey key: String) -> String {
        if let existing = state.threads.first(where: { !$0.isGroup && $0.memberKeys == [key] }) {
            return existing.id
        }
        let t = createThread(title: "与 \(memberLabel(key)) 的单聊", memberKeys: [key], isGroup: false, mode: "direct")
        return t.id
    }

    func deleteThread(_ id: String) {
        state.threads.removeAll { $0.id == id }
        scheduleSave()
    }

    func appendMessage(threadId: String, message: ChatMessage) {
        guard let i = state.threads.firstIndex(where: { $0.id == threadId }) else { return }
        state.threads[i].messages.append(message)
        state.threads[i].updatedAt = Date().timeIntervalSince1970
        scheduleSave()
    }

    func updateMessage(threadId: String, messageId: String, status: String? = nil, text: String? = nil, error: String? = nil, channel: String? = nil) {
        guard let ti = state.threads.firstIndex(where: { $0.id == threadId }),
              let mi = state.threads[ti].messages.firstIndex(where: { $0.id == messageId }) else { return }
        if let status = status { state.threads[ti].messages[mi].status = status }
        if let text = text { state.threads[ti].messages[mi].text = text }
        if let error = error { state.threads[ti].messages[mi].error = error }
        if let channel = channel { state.threads[ti].messages[mi].channel = channel }
        state.threads[ti].updatedAt = Date().timeIntervalSince1970
        scheduleSave()
    }

    private func historyBefore(threadId: String, messageId: String? = nil) -> [(String, String)] {
        guard let thread = state.threads.first(where: { $0.id == threadId }) else { return [] }
        var msgs = thread.messages
        if let mid = messageId, let idx = msgs.firstIndex(where: { $0.id == mid }) {
            msgs = Array(msgs[..<idx])
        }
        return msgs.filter { $0.status == "done" && ($0.role == "user" || $0.role == "assistant") && !$0.text.isEmpty }
            .suffix(20)
            .map { ($0.role, $0.text) }
    }

    // MARK: - Sending

    func sendMessage(threadId: String, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let thread = state.threads.first(where: { $0.id == threadId }) else { return }
        guard !thread.memberKeys.isEmpty else {
            showToast("这个对话还没有成员")
            return
        }
        let userMsg = ChatMessage(role: "user", senderId: "me", senderName: "我", text: clean, ts: Date().timeIntervalSince1970, status: "done", error: nil, channel: nil)
        appendMessage(threadId: threadId, message: userMsg)

        let keys = thread.memberKeys
        if thread.isGroup && thread.mode == "relay" {
            runRelay(threadId: threadId, keys: keys, prompt: clean)
        } else {
            for key in keys {
                startReply(threadId: threadId, key: key, prompt: clean)
            }
        }
    }

    @discardableResult
    private func appendPlaceholder(threadId: String, key: String) -> String {
        let channel = key.hasPrefix("muse:") ? "dom" : "api"
        let m = ChatMessage(role: "assistant", senderId: key, senderName: memberLabel(key), text: "", ts: Date().timeIntervalSince1970, status: "sending", error: nil, channel: channel)
        appendMessage(threadId: threadId, message: m)
        return m.id
    }

    private func startReply(threadId: String, key: String, prompt: String) {
        let msgId = appendPlaceholder(threadId: threadId, key: key)
        let history = historyBefore(threadId: threadId, messageId: msgId)
        Task { @MainActor in
            do {
                let reply = try await runMember(key: key, prompt: prompt, history: history)
                self.updateMessage(threadId: threadId, messageId: msgId, status: "done", text: reply, error: nil)
            } catch {
                self.updateMessage(threadId: threadId, messageId: msgId, status: "error", text: "", error: error.localizedDescription)
            }
        }
    }

    private func runRelay(threadId: String, keys: [String], prompt: String) {
        Task { @MainActor in
            var previous = ""
            for key in keys {
                let msgId = self.appendPlaceholder(threadId: threadId, key: key)
                let history = self.historyBefore(threadId: threadId, messageId: msgId)
                let effective = previous.isEmpty ? prompt : "\(prompt)\n\n【上一位成员的回答，请参考后接力回答】\n\(previous)"
                do {
                    let reply = try await self.runMember(key: key, prompt: effective, history: history)
                    self.updateMessage(threadId: threadId, messageId: msgId, status: "done", text: reply, error: nil)
                    previous = reply
                } catch {
                    self.updateMessage(threadId: threadId, messageId: msgId, status: "error", text: "", error: error.localizedDescription)
                }
            }
        }
    }

    private func runMember(key: String, prompt: String, history: [(String, String)]) async throws -> String {
        if key.hasPrefix("muse:") {
            let id = String(key.dropFirst(5))
            guard let acc = state.accounts.first(where: { $0.id == id }) else {
                throw StoreError("账号不存在或已删除")
            }
            let c = container(for: acc)
            return try await c.dispatchPrompt(prompt)
        }
        if key.hasPrefix("api:") {
            let id = String(key.dropFirst(4))
            guard let m = state.apiMembers.first(where: { $0.id == id }) else {
                throw StoreError("API 成员不存在或已删除")
            }
            var msgs = history
            msgs.append(("user", prompt))
            return try await APIClient.chat(member: m, messages: msgs)
        }
        throw StoreError("未知成员类型")
    }
}