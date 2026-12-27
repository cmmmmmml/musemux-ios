import Foundation
import SwiftUI

@MainActor
final class AccountSession: ObservableObject {
    let accountId: UUID
    @Published var account: MuseAccount
    @Published var status = GatewayStatus()
    @Published var threads: [ChatThread] = []
    @Published var selectedThreadId: String? = nil
    @Published var messages: [ChatMessage] = []
    @Published var spaces: [MuseSpace] = []
    @Published var loadingMessages = false
    @Published var loadingSpaces = false
    @Published var sending = false
    @Published var errorText: String?

    private var gateway: MuseGateway?
    private var lastHistorySeq = 0

    init(account: MuseAccount) {
        self.accountId = account.id
        self.account = account
    }

    func connectIfNeeded() async {
        if gateway != nil { return }
        if status.connecting { return }
        status = GatewayStatus(connected: false, connecting: true, label: "正在连接 Muse 原生网关…")
        errorText = nil
        do {
            let g = try await MuseGateway.connect(cookie: account.cookie)
            gateway = g
            status = GatewayStatus(connected: true, connecting: false, label: "原生协议已连接")
            try? await Task.sleep(nanoseconds: 100_000_000)
            await refreshAll()
        } catch {
            gateway = nil
            status = GatewayStatus(connected: false, connecting: false, label: "连接失败")
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func disconnect() async {
        if let gateway { await gateway.close() }
        gateway = nil
        status = GatewayStatus(connected: false, connecting: false, label: "未连接")
    }

    func refreshAll() async {
        guard gateway != nil else { return }
        async let s: Void = loadThreads()
        async let h: Void = loadHistory(threadId: selectedThreadId)
        _ = await (s, h)
    }

    func loadThreads() async {
        guard let gateway else { return }
        do {
            let result = try await gateway.call(http: "GET", path: "/api/session/list")
            let obj = result as? [String: Any] ?? [:]
            let rows = obj["sessions"] as? [[String: Any]] ?? []
            var out: [ChatThread] = []
            var hasMain = false
            for row in rows {
                if (row["archived"] as? Bool) == true { continue }
                let sid = row["session_id"] as? String
                let isPrimary = row["is_primary"] as? Bool
                let isThread = row["is_thread"] as? Bool
                let main = isPrimary == true || (isPrimary == nil && isThread != true)
                let title = ((row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? (main ? "主聊天" : "新对话")
                let updated = (row["updated_at_ms"] as? NSNumber)?.doubleValue ?? 0
                let unread = (row["unread_count"] as? NSNumber)?.intValue ?? 0
                let pinned = (row["pinned"] as? Bool) == true
                if main {
                    if !hasMain {
                        out.append(ChatThread(sessionId: nil, title: "主聊天 · \(title == "主聊天" ? "Muse" : title)", updatedAtMs: updated, unread: unread, pinned: true))
                        hasMain = true
                    }
                } else if let sid, !sid.isEmpty {
                    out.append(ChatThread(sessionId: sid, title: title, updatedAtMs: updated, unread: unread, pinned: pinned))
                }
            }
            if !hasMain {
                out.insert(ChatThread(sessionId: nil, title: "主聊天 · Muse", updatedAtMs: 0, unread: 0, pinned: true), at: 0)
            }
            out.sort { a, b in
                if a.sessionId == nil { return true }
                if b.sessionId == nil { return false }
                if a.pinned != b.pinned { return a.pinned }
                return a.updatedAtMs > b.updatedAtMs
            }
            threads = out
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func selectThread(_ id: String?) async {
        guard selectedThreadId != id else { return }
        selectedThreadId = id
        messages = []
        lastHistorySeq = 0
        await loadHistory(threadId: id)
    }

    func newChat() async {
        guard let gateway else { return }
        do {
            let body: [String: Any] = [
                "method": "/api/session/start",
                "params": ["origin": "fresh", "lifecycle": "persistent"]
            ]
            let result = try await gateway.call(http: "POST", path: "/session/start", body: body)
            let obj = result as? [String: Any] ?? [:]
            if let sid = (obj["session_id"] as? String) ?? (obj["id"] as? String), !sid.isEmpty {
                selectedThreadId = sid
                messages = []
                lastHistorySeq = 0
                await loadThreads()
                await loadHistory(threadId: sid)
            }
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadHistory(threadId: String?) async {
        guard let gateway else { return }
        loadingMessages = messages.isEmpty
        defer { loadingMessages = false }
        var params: [String: Any] = ["limit": 60]
        if let threadId { params["session_id"] = threadId }
        do {
            let result = try await gateway.call(http: "GET", path: "/chat/history", body: params)
            applyHistory(result, floor: nil)
            errorText = nil
        } catch {
            // If a thread was deleted on Muse, fall back to the main chat.
            if let threadId, !threadId.isEmpty,
               let err = error as? MuseError, case .gateway(let code, _) = err, code == 404 {
                selectedThreadId = nil
                await loadHistory(threadId: nil)
                return
            }
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func applyHistory(_ result: Any, floor: Int?) {
        let obj = result as? [String: Any] ?? [:]
        let events = obj["chat_events"] as? [[String: Any]] ?? []
        let sorted = events.sorted { a, b in
            let sa = (a["seq"] as? NSNumber)?.intValue ?? 0
            let sb = (b["seq"] as? NSNumber)?.intValue ?? 0
            return sa < sb
        }
        var parsed: [ChatMessage] = []
        var seen = Set<String>()
        for ev in sorted {
            let seq = (ev["seq"] as? NSNumber)?.intValue ?? 0
            if let floor, seq <= floor { continue }
            let name = ev["event_name"] as? String ?? ""
            let payload = ev["payload"] as? [String: Any] ?? [:]
            var text = (payload["display_text"] as? String) ?? (payload["content"] as? String) ?? ""
            if text.isEmpty, name == "delta.presentation" {
                text = (payload["display_text"] as? String) ?? ""
            }
            guard !text.isEmpty else { continue }
            let role: String
            if name == "message.user" { role = "user" }
            else if name == "message.assistant" || name == "delta.presentation" { role = "assistant" }
            else { continue }
            text = Self.clean(text)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let mid = (payload["message_id"] as? String) ?? (ev["message_id"] as? String) ?? "seq-\(seq)-\(role)"
            let key = "\(mid)-\(seq)"
            if seen.contains(key) { continue }
            seen.insert(key)
            let status = payload["status"]
            let statusStr = status as? String
            let hasStatus: Bool
            if status == nil || status is NSNull { hasStatus = false }
            else if let statusStr { hasStatus = !statusStr.isEmpty }
            else { hasStatus = true }
            let final = role == "user" || hasStatus
            parsed.append(ChatMessage(id: key, role: role, text: text, seq: seq, pending: !final))
        }
        if let floor {
            // Merge: keep optimistic/local messages that history has not caught up with yet.
            let local = messages.filter { $0.seq > floor || $0.id.hasPrefix("local-") }
            let historyIds = Set(parsed.map(\.id))
            let stillLocal = local.filter { m in
                if m.id.hasPrefix("local-") {
                    return !parsed.contains { $0.role == m.role && $0.text == m.text }
                }
                return !historyIds.contains(m.id)
            }
            let merged = parsed + stillLocal.filter { m in !parsed.contains { $0.role == m.role && $0.text == m.text } }
            messages = merged.sorted { ($0.seq == 0 ? Int.max : $0.seq) < ($1.seq == 0 ? Int.max : $1.seq) }
            lastHistorySeq = max(lastHistorySeq, parsed.map(\.seq).max() ?? 0)
        } else {
            messages = parsed
            lastHistorySeq = parsed.map(\.seq).max() ?? 0
        }
    }

    private static func clean(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
        let patterns = [
            "[ \\t]*\\[\\[?hatch_widget:[^\\]\\s]+\\]\\]?",
            "[ \\t]*\\[(?:image|video|audio|file|document):[^\\]\\s]+ [^\\]]+\\]"
        ]
        for p in patterns {
            s = s.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending, let gateway else { return }
        errorText = nil
        sending = true
        let baseline = lastHistorySeq
        let localId = "local-\(UUID().uuidString)"
        messages.append(ChatMessage(id: localId, role: "user", text: text, seq: 0, pending: false))
        var body: [String: Any] = [
            "items": [["type": "text", "text": text]],
            "node_id": account.nodeId,
            "capabilities": [String: Any]()
        ]
        if let sid = selectedThreadId { body["session_id"] = sid }

        do {
            try await gateway.openStreamCall(path: "/chat/stream", body: body)
        } catch {
            messages.removeAll { $0.id == localId }
            sending = false
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }

        // Poll history until the assistant reply for this turn is final.
        let deadline = Date().addingTimeInterval(240)
        var sawFinal = false
        var lastText = ""
        var stableTicks = 0
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { break }
            do {
                var params: [String: Any] = ["limit": 40]
                if let sid = selectedThreadId { params["session_id"] = sid }
                let result = try await gateway.call(http: "GET", path: "/chat/history", body: params)
                applyHistory(result, floor: baseline)
                let replies = messages.filter { $0.role == "assistant" && $0.seq > baseline }
                if let last = replies.last {
                    if last.text == lastText { stableTicks += 1 } else { stableTicks = 0; lastText = last.text }
                    if !last.pending { sawFinal = true; break }
                    // Some accounts stream text without a status field; settle after 5 quiet seconds.
                    if stableTicks >= 5 && !last.text.isEmpty { sawFinal = true; break }
                }
            } catch {
                // Keep polling: the message is already submitted; do not resend.
                continue
            }
        }
        if !sawFinal, errorText == nil {
            // One last read; leave what we have on screen.
            var finalParams: [String: Any] = ["limit": 40]
            if let sid = selectedThreadId { finalParams["session_id"] = sid }
            if let result = try? await gateway.call(http: "GET", path: "/chat/history", body: finalParams) {
                applyHistory(result, floor: baseline)
            }
        }
        sending = false
        await loadThreads()
    }

    func cancelGeneration() async {
        guard let gateway else { return }
        var body: [String: Any] = [:]
        if let sid = selectedThreadId { body["session_id"] = sid }
        _ = try? await gateway.call(http: "POST", path: "/chat/cancel", body: body)
        sending = false
    }

    func loadSpaces() async {
        guard let gateway else { return }
        loadingSpaces = true
        defer { loadingSpaces = false }
        do {
            let result = try await gateway.call(http: "GET", path: "/spaces/v2")
            let obj = result as? [String: Any] ?? [:]
            let rows = obj["spaces"] as? [[String: Any]] ?? []
            spaces = rows.compactMap { row in
                let slug = row["slug"] as? String ?? ""
                let sid = row["space_id"] as? String ?? ""
                guard !slug.isEmpty || !sid.isEmpty else { return nil }
                return MuseSpace(
                    spaceId: sid,
                    slug: slug,
                    name: (row["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? slug,
                    runtime: row["runtime"] as? String ?? "—",
                    status: row["construction_status"] as? String ?? "ready",
                    shared: (row["is_shared"] as? Bool) == true,
                    published: (row["is_current_build_published"] as? Bool) == true,
                    updatedAtMs: (row["updated_at_ms"] as? NSNumber)?.doubleValue ?? 0
                )
            }
            errorText = nil
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

@MainActor
final class MuseStore: ObservableObject {
    @Published var accounts: [MuseAccount] = []
    @Published var activeAccountId: UUID?

    private var sessions: [UUID: AccountSession] = [:]
    private let saveURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MuseMux", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        saveURL = dir.appendingPathComponent("accounts.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: saveURL),
              let decoded = try? JSONDecoder().decode([MuseAccount].self, from: data) else { return }
        accounts = decoded
        if activeAccountId == nil { activeAccountId = accounts.first?.id }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(accounts) {
            try? data.write(to: saveURL, options: [.atomic])
        }
    }

    func session(for account: MuseAccount) -> AccountSession {
        if let existing = sessions[account.id] {
            if existing.account.name != account.name || existing.account.cookie != account.cookie {
                existing.account = account
            }
            return existing
        }
        let s = AccountSession(account: account)
        sessions[account.id] = s
        return s
    }

    func addAccount(name: String, cookie: String, vmId: String) -> MuseAccount {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let node = Self.randomHex(16)
        let account = MuseAccount(
            name: cleanName.isEmpty ? "Muse 账号 \(accounts.count + 1)" : cleanName,
            cookie: MuseREST.normalizeCookie(cookie),
            vmId: vmId,
            nodeId: node
        )
        accounts.append(account)
        if activeAccountId == nil { activeAccountId = account.id }
        save()
        return account
    }

    func updateAccount(_ account: MuseAccount) {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[idx] = account
        sessions[account.id]?.account = account
        save()
    }

    func deleteAccount(_ account: MuseAccount) {
        if let s = sessions.removeValue(forKey: account.id) {
            Task { await s.disconnect() }
        }
        accounts.removeAll { $0.id == account.id }
        if activeAccountId == account.id { activeAccountId = accounts.first?.id }
        save()
    }

    var activeAccount: MuseAccount? {
        accounts.first { $0.id == activeAccountId } ?? accounts.first
    }

    static func randomHex(_ count: Int) -> String {
        var out = ""
        for _ in 0..<count {
            out += String(format: "%02x", UInt8.random(in: 0...255))
        }
        return String(out.prefix(count))
    }
}