import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var state: AppState = AppState()
    @Published var toast: String? = nil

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
        state = AppState()
        saveNow()
    }

    // MARK: - Accounts

    @discardableResult
    func addAccount(
        alias: String,
        tag: String,
        note: String,
        baseURL: String = "",
        apiKey: String = "",
        model: String = "",
        systemPrompt: String = "",
        quotaLimitTokens: Int = 0
    ) -> MuseAccount {
        var a = MuseAccount()
        a.id = UUID().uuidString
        a.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        a.tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        a.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        a.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        a.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        a.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        a.systemPrompt = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        a.quotaLimitTokens = max(0, quotaLimitTokens)
        state.accounts.append(a)
        scheduleSave()
        return a
    }

    func updateAccount(_ account: MuseAccount) {
        guard let i = state.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        var cleaned = account
        cleaned.alias = cleaned.alias.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.baseURL = cleaned.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.apiKey = cleaned.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.model = cleaned.model.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.quotaLimitTokens = max(0, cleaned.quotaLimitTokens)
        cleaned.quotaUsedTokens = max(0, cleaned.quotaUsedTokens)
        state.accounts[i] = cleaned
        scheduleSave()
    }

    func togglePin(_ account: MuseAccount) {
        guard let i = state.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        state.accounts[i].pinned.toggle()
        scheduleSave()
    }

    func deleteAccount(_ account: MuseAccount) {
        state.accounts.removeAll { $0.id == account.id }
        let key = memberKey(.muse, account.id)
        for i in state.threads.indices {
            state.threads[i].memberKeys.removeAll { $0 == key }
        }
        state.threads.removeAll { $0.memberKeys.isEmpty }
        scheduleSave()
    }

    func resetQuota(for account: MuseAccount) {
        guard let i = state.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        state.accounts[i].quotaUsedTokens = 0
        state.accounts[i].quotaUpdatedAt = Date().timeIntervalSince1970
        state.accounts[i].lastError = nil
        scheduleSave()
        showToast("已重置「\(state.accounts[i].displayName)」的用量统计")
    }

    func refreshQuota(for account: MuseAccount) {
        showToast("用量为本机累计统计；发消息时根据接口返回的 usage 自动更新")
    }

    func refreshAllQuotas() {
        showToast("用量为本机累计统计；发消息时自动更新")
    }

    private func recordUsage(accountId: String, tokens: Int) {
        guard let i = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        state.accounts[i].quotaUsedTokens += max(0, tokens)
        state.accounts[i].quotaUpdatedAt = Date().timeIntervalSince1970
        state.accounts[i].lastUsedAt = Date().timeIntervalSince1970
        state.accounts[i].lastError = nil
        scheduleSave()
    }

    private func recordError(accountId: String, message: String) {
        guard let i = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        state.accounts[i].lastError = message
        state.accounts[i].lastUsedAt = Date().timeIntervalSince1970
        scheduleSave()
    }

    // MARK: - Legacy API members (kept for old group threads)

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
            return a.displayName
        }
        if parts[0] == "api", let m = state.apiMembers.first(where: { $0.id == parts[1] }) {
            return m.name.isEmpty ? "API" : m.name
        }
        return key
    }

    func memberKind(_ key: String) -> String {
        key.hasPrefix("muse:") ? "原生账号" : (key.hasPrefix("api:") ? "API" : "其他")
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

    /// 给某个成员构造上下文：其他成员的回答以「用户补充」的形式提供，保证多账号群聊上下文可读。
    private func historyBefore(threadId: String, key: String, messageId: String? = nil) -> [(String, String)] {
        guard let thread = state.threads.first(where: { $0.id == threadId }) else { return [] }
        var msgs = thread.messages
        if let mid = messageId, let idx = msgs.firstIndex(where: { $0.id == mid }) {
            msgs = Array(msgs[..<idx])
        }
        let limit = max(4, state.settings.historyRounds * 2)
        let usable = msgs.filter {
            $0.status == "done" && ($0.role == "user" || $0.role == "assistant") && !$0.text.isEmpty
        }.suffix(limit)
        return usable.map { m in
            if m.role == "user" { return ("user", m.text) }
            if m.senderId == key { return ("assistant", m.text) }
            return ("user", "【\(m.senderName)】\n\(m.text)")
        }
    }

    // MARK: - Sending

    func sendMessage(threadId: String, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let thread = state.threads.first(where: { $0.id == threadId }) else { return }
        guard !thread.memberKeys.isEmpty else {
            showToast("这个对话还没有成员")
            return
        }
        dispatchPrompt(threadId: threadId, keys: thread.memberKeys, mode: thread.isGroup ? thread.mode : "direct", prompt: clean, userText: clean, senderId: "me", senderName: "我")
    }

    func continueDiscussion(threadId: String) {
        guard let t = state.threads.first(where: { $0.id == threadId }), t.isGroup else {
            showToast("只有群聊可以续议")
            return
        }
        guard let lastUser = t.messages.last(where: { $0.role == "user" && $0.senderId == "me" }) else {
            showToast("还没有可续议的问题")
            return
        }
        let answers = t.messages.filter { $0.role == "assistant" && $0.status == "done" && $0.ts >= lastUser.ts && !$0.text.isEmpty }
        guard !answers.isEmpty else {
            showToast("上一轮还没有可用的回答")
            return
        }
        let ctx = answers.map { "【\($0.senderName)】\n\($0.text)" }.joined(separator: "\n\n")
        let prompt = "【原问题】\n\(lastUser.text)\n\n【上一轮成员回答】\n\(ctx)\n\n请结合其他成员的观点进行新一轮回答：补充、修正或反驳，不要重复原样内容。"
        dispatchPrompt(threadId: threadId, keys: t.memberKeys, mode: t.mode, prompt: prompt, userText: "继续讨论：请结合上一轮其他成员的回答补充、修正或反驳", senderId: "system", senderName: "讨论主持人")
    }

    private func dispatchPrompt(threadId: String, keys: [String], mode: String, prompt: String, userText: String, senderId: String, senderName: String) {
        let userMsg = ChatMessage(role: "user", senderId: senderId, senderName: senderName, text: userText, ts: Date().timeIntervalSince1970, status: "done", error: nil, channel: nil)
        appendMessage(threadId: threadId, message: userMsg)
        if mode == "commander" {
            runCommander(threadId: threadId, keys: keys, prompt: prompt)
        } else if mode == "relay" {
            runRelay(threadId: threadId, keys: keys, prompt: prompt)
        } else {
            for key in keys {
                startReply(threadId: threadId, key: key, prompt: prompt)
            }
        }
    }

    @discardableResult
    private func appendPlaceholder(threadId: String, key: String) -> String {
        let m = ChatMessage(role: "assistant", senderId: key, senderName: memberLabel(key), text: "", ts: Date().timeIntervalSince1970, status: "sending", error: nil, channel: "api")
        appendMessage(threadId: threadId, message: m)
        return m.id
    }

    private func startReply(threadId: String, key: String, prompt: String) {
        let msgId = appendPlaceholder(threadId: threadId, key: key)
        let history = historyBefore(threadId: threadId, key: key, messageId: msgId)
        Task { @MainActor in
            do {
                let reply = try await self.runMember(key: key, prompt: prompt, history: history, threadId: threadId, messageId: msgId)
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
                let history = self.historyBefore(threadId: threadId, key: key, messageId: msgId)
                let effective = previous.isEmpty ? prompt : "\(prompt)\n\n【上一位成员的回答，请参考后接力回答】\n\(previous)"
                do {
                    let reply = try await self.runMember(key: key, prompt: effective, history: history, threadId: threadId, messageId: msgId)
                    self.updateMessage(threadId: threadId, messageId: msgId, status: "done", text: reply, error: nil)
                    previous = reply
                } catch {
                    self.updateMessage(threadId: threadId, messageId: msgId, status: "error", text: "", error: error.localizedDescription)
                }
            }
        }
    }

    /// 指挥官模式：所有成员并行回答 → 首位成功成员综合汇总出最终结论
    private func runCommander(threadId: String, keys: [String], prompt: String) {
        Task { @MainActor in
            var jobs: [(key: String, msgId: String, history: [(String, String)])] = []
            for key in keys {
                let mid = self.appendPlaceholder(threadId: threadId, key: key)
                let hist = self.historyBefore(threadId: threadId, key: key, messageId: mid)
                jobs.append((key, mid, hist))
            }
            let results: [(String, String?, String?)] = await withTaskGroup(of: (String, String?, String?).self) { group in
                for job in jobs {
                    group.addTask {
                        do {
                            let r = try await self.runMember(key: job.key, prompt: prompt, history: job.history, threadId: threadId, messageId: job.msgId)
                            return (job.key, r, nil)
                        } catch {
                            return (job.key, nil, error.localizedDescription)
                        }
                    }
                }
                var out: [(String, String?, String?)] = []
                for await r in group { out.append(r) }
                return out
            }
            var ordered: [(String, String)] = []
            for job in jobs {
                let res = results.first(where: { $0.0 == job.key })
                if let text = res?.1, !text.isEmpty {
                    self.updateMessage(threadId: threadId, messageId: job.msgId, status: "done", text: text, error: nil)
                    ordered.append((job.key, text))
                } else {
                    self.updateMessage(threadId: threadId, messageId: job.msgId, status: "error", text: "", error: res?.2 ?? "没有收到回答")
                }
            }
            guard !ordered.isEmpty else { return }
            let commanderKey = ordered[0].0
            let context = ordered.map { "【\(self.memberLabel($0.0))】\n\($0.1)" }.joined(separator: "\n\n")
            let synth = "你是本次群聊的指挥官。请综合下列成员对同一问题的回答，给出清晰、最终的结论（指出分歧并给出最优答案）：\n\n【原问题】\n\(prompt)\n\n【成员回答】\n\(context)"
            let mid = self.appendPlaceholder(threadId: threadId, key: commanderKey)
            do {
                let reply = try await self.runMember(key: commanderKey, prompt: synth, history: [], threadId: threadId, messageId: mid)
                self.updateMessage(threadId: threadId, messageId: mid, status: "done", text: reply, error: nil)
            } catch {
                self.updateMessage(threadId: threadId, messageId: mid, status: "error", text: "", error: "指挥官汇总失败：" + error.localizedDescription)
            }
        }
    }

    private func normalizedMessages(prompt: String, history: [(String, String)]) -> [(String, String)] {
        var msgs = history
        if let last = msgs.last, last.0 == "user", last.1 == prompt {
            return msgs
        }
        msgs.append(("user", prompt))
        return msgs
    }

    private func runMember(key: String, prompt: String, history: [(String, String)], threadId: String, messageId: String) async throws -> String {
        let messages = normalizedMessages(prompt: prompt, history: history)
        let tid = threadId
        let mid = messageId
        let timeout = state.settings.requestTimeout
        let streaming = state.settings.streaming

        if key.hasPrefix("muse:") {
            let id = String(key.dropFirst(5))
            guard let acc = state.accounts.first(where: { $0.id == id }) else {
                throw StoreError("账号不存在或已删除")
            }
            guard acc.isConfigured else {
                throw StoreError("该账号还没配置接口：请回到「账号」页编辑，填写 Base URL 和 API Key")
            }
            do {
                let result: ChatResult
                if streaming {
                    result = try await APIClient.chatStream(
                        baseURL: acc.baseURL,
                        apiKey: acc.apiKey,
                        model: acc.model,
                        systemPrompt: acc.systemPrompt,
                        messages: messages,
                        timeout: timeout
                    ) { partial in
                        Task { @MainActor in
                            self.updateMessage(threadId: tid, messageId: mid, status: "sending", text: partial, error: nil)
                        }
                    }
                } else {
                    result = try await APIClient.chat(
                        baseURL: acc.baseURL,
                        apiKey: acc.apiKey,
                        model: acc.model,
                        systemPrompt: acc.systemPrompt,
                        messages: messages,
                        timeout: timeout
                    )
                }
                recordUsage(accountId: id, tokens: result.tokens)
                return result.text
            } catch {
                recordError(accountId: id, message: error.localizedDescription)
                throw error
            }
        }

        if key.hasPrefix("api:") {
            let id = String(key.dropFirst(4))
            guard let m = state.apiMembers.first(where: { $0.id == id }) else {
                throw StoreError("API 成员不存在或已删除")
            }
            let result: ChatResult
            if streaming {
                result = try await APIClient.chatStream(
                    baseURL: m.baseURL, apiKey: m.apiKey, model: m.model, systemPrompt: m.systemPrompt,
                    messages: messages, timeout: timeout
                ) { partial in
                    Task { @MainActor in
                        self.updateMessage(threadId: tid, messageId: mid, status: "sending", text: partial, error: nil)
                    }
                }
            } else {
                result = try await APIClient.chat(
                    baseURL: m.baseURL, apiKey: m.apiKey, model: m.model, systemPrompt: m.systemPrompt,
                    messages: messages, timeout: timeout
                )
            }
            return result.text
        }

        throw StoreError("未知成员类型")
    }
}