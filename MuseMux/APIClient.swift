import Foundation

enum APIClient {
    static func endpoint(_ base: String) -> URL? {
        var s = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/chat/completions") { return URL(string: s) }
        if s.contains("/v1/") || s.hasSuffix("/v1") { return URL(string: s + "/chat/completions") }
        return URL(string: s + "/v1/chat/completions")
    }

    static func chat(member: APIMember, messages: [(String, String)]) async throws -> String {
        let req = try buildRequest(member: member, messages: messages, stream: false)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw StoreError("API 无响应")
        }
        if http.statusCode >= 400 {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw StoreError("API \(http.statusCode)：\(raw.prefix(300))")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw StoreError("API 返回格式无法解析")
        }
        if let content = message["content"] as? String {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { throw StoreError("API 返回了空内容") }
            return trimmed
        }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            let trimmed = joined.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        throw StoreError("API 返回内容为空")
    }

    /// Streaming (SSE) chat; falls back to non-streaming when the endpoint doesn't emit SSE chunks.
    static func chatStream(member: APIMember, messages: [(String, String)], onDelta: @escaping (String) -> Void) async throws -> String {
        let req = try buildRequest(member: member, messages: messages, stream: true)
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw StoreError("API 无响应")
        }
        if http.statusCode >= 400 {
            throw StoreError("API \(http.statusCode)（流式请求失败）")
        }
        var full = ""
        do {
            for try await line in bytes.lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.hasPrefix("data:") { continue }
                let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = json["choices"] as? [[String: Any]],
                      let first = choices.first,
                      let delta = first["delta"] as? [String: Any] else { continue }
                if let c = delta["content"] as? String, !c.isEmpty {
                    full += c
                    onDelta(full)
                }
            }
        } catch {
            if full.isEmpty {
                // Streaming unsupported / interrupted before any token -> fallback
                return try await chat(member: member, messages: messages)
            }
            throw error
        }
        let trimmed = full.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await chat(member: member, messages: messages)
        }
        return trimmed
    }

    private static func buildRequest(member: APIMember, messages: [(String, String)], stream: Bool) throws -> URLRequest {
        guard let url = endpoint(member.baseURL) else {
            throw StoreError("API 成员的 Base URL 不正确")
        }
        var out: [[String: Any]] = []
        if !member.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append(["role": "system", "content": member.systemPrompt])
        }
        for (role, content) in messages where !content.isEmpty {
            out.append(["role": role, "content": content])
        }
        let model = member.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "gpt-4o-mini" : member.model

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        if !member.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            req.setValue("Bearer \(member.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "model": model,
            "messages": out,
            "stream": stream
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }
}