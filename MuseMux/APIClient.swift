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
        if !member.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            req.setValue("Bearer \(member.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "model": model,
            "messages": out,
            "stream": false
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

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
}