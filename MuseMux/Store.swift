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

    // MARK: - Backup import / WebDAV sync

    func importJSON(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return "内容为空" }
        guard let decoded = try? JSONDecoder().decode(AppState.self, from: data) else {
            return "不是有效的 MuseMux 备份 JSON"
        }
        for c in containers.values { c.webView.stopLoading() }
        containers.removeAll()
        state = decoded
        saveNow()
        return nil
    }

    private func webdavFileURL() -> URL? {
        guard var s = state.settings.webdavURL?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix(".json") { return URL(string: s) }
        return URL(string: s + "/MuseMux-backup.json")
    }

    private func webdavRequest(url: URL, method: String, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        let user = state.settings.webdavUser?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pass = state.settings.webdavPassword ?? ""
        if !user.isEmpty || !pass.isEmpty {
            let token = Data("\(user):\(pass)".utf8).base64EncodedString()
            req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    func uploadWebDAV() async -> String {
        guard let url = webdavFileURL() else { return "请先填写 WebDAV 地址" }
        guard let data = exportJSONString().data(using: .utf8) else { return "导出失败" }
        let req = webdavRequest(url: url, method: "PUT", body: data)
        do {
            let (respData, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return "WebDAV 无响应" }
            if (200..<300).contains(http.statusCode) {
                return "已上传到 WebDAV（\(fmtTime(Date().timeIntervalSince1970))）"
            }
            let body = String(data: respData, encoding: .utf8) ?? ""
            return "上传失败 HTTP \(http.statusCode)：\(body.prefix(120))"
        } catch {
            return "上传失败：\(error.localizedDescription)"
        }
    }

    func downloadWebDAV() async -> String {
        guard let url = webdavFileURL() else { return "请先填写 WebDAV 地址" }
        let req = webdavRequest(url: url, method: "GET")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return "WebDAV 无响应" }
            if http.statusCode == 404 { return "云端没有备份文件，请先上传一次" }
            if !(200..<300).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                return "下载失败 HTTP \(http.statusCode)：\(body.prefix(120))"
            }
            guard let decoded = try? JSONDecoder().decode(AppState.self, from: data) else {
                return "云端文件不是有效的备份 JSON"
            }
            for c in containers.values { c.webView.stopLoading() }
            containers.removeAll()
            state = decoded
            saveNow()
            return "已从 WebDAV 恢复：\(state.accounts.count) 个账号、\(state.threads.count) 个对话"
        } catch {
            return "下载失败：\(error.localizedDescription)"
        }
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
                let history = self.historyBefore(threadId: threadId, messageId: msgId)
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

    /// 指挥官模式：所有成员并行回答 → 首位成员综合汇总出最终结论
    private func runCommander(threadId: String, keys: [String], prompt: String) {
        Task { @MainActor in
            var jobs: [(key: String, msgId: String, history: [(String, String)])] = []
            for key in keys {
                let mid = self.appendPlaceholder(threadId: threadId, key: key)
                let hist = self.historyBefore(threadId: threadId, messageId: mid)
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

    private func runMember(key: String, prompt: String, history: [(String, String)], threadId: String, messageId: String) async throws -> String {
        if key.hasPrefix("muse:") {
            let id = String(key.dropFirst(5))
            guard let acc = state.accounts.first(where: { $0.id == id }) else {
                throw StoreError("账号不存在或已删除")
            }
            let c = container(for: acc)
            let reply = try await c.dispatchPrompt(prompt)
            c.scanQuota()
            return reply
        }
        if key.hasPrefix("api:") {
            let id = String(key.dropFirst(4))
            guard let m = state.apiMembers.first(where: { $0.id == id }) else {
                throw StoreError("API 成员不存在或已删除")
            }
            var msgs = history
            msgs.append(("user", prompt))
            let tid = threadId
            let mid = messageId
            return try await APIClient.chatStream(member: m, messages: msgs) { partial in
                Task { @MainActor in
                    self.updateMessage(threadId: tid, messageId: mid, status: "sending", text: partial, error: nil)
                }
            }
        }
        throw StoreError("未知成员类型")
    }
}