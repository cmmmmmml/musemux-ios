import Foundation

/// 原生 OpenAI 兼容接口客户端：URLSession + SSE 流式解析，完全不依赖 WebKit。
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

    static func buildMessages(systemPrompt: String, messages: [(String, String)]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        let sys = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty {
            out.append(["role": "system", "content": sys])
        }
        for (role, content) in messages where !content.isEmpty {
            out.append(["role": role, "content": content])
        }
        return out
    }

    /// 非流式请求，返回回答与 token 用量。
    static func chat(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        messages: [(String, String)],
        timeout: Int
    ) async throws -> ChatResult {
        let req = try buildRequest(
            baseURL: baseURL, apiKey: apiKey, model: model, systemPrompt: systemPrompt,
            messages: messages, stream: false, timeout: timeout
        )
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw StoreError("API 无响应")
        }
        if http.statusCode >= 400 {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw StoreError("API \(http.statusCode)：\(cleanErrorBody(raw).prefix(300))")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw StoreError("API 返回格式无法解析")
        }
        let usageTokens = parseUsage(json)
        var content = ""
        if let c = message["content"] as? String {
            content = c
        } else if let parts = message["content"] as? [[String: Any]] {
            content = parts.compactMap { $0["text"] as? String }.joined()
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw StoreError("API 返回了空内容") }
        let tokens = usageTokens ?? estimateTokens(messages: messages, systemPrompt: systemPrompt, output: trimmed)
        return ChatResult(text: trimmed, tokens: tokens)
    }

    /// 流式（SSE）请求；接口不支持流式或还没吐出内容就中断时自动回退非流式。
    static func chatStream(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        messages: [(String, String)],
        timeout: Int,
        onDelta: @escaping (String) -> Void
    ) async throws -> ChatResult {
        let req = try buildRequest(
            baseURL: baseURL, apiKey: apiKey, model: model, systemPrompt: systemPrompt,
            messages: messages, stream: true, timeout: timeout
        )
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw StoreError("API 无响应")
        }
        if http.statusCode >= 400 {
            // 回退非流式以取得详细错误信息
            return try await chat(
                baseURL: baseURL, apiKey: apiKey, model: model,
                systemPrompt: systemPrompt, messages: messages, timeout: timeout
            )
        }
        var full = ""
        var usageTokens: Int? = nil
        do {
            for try await line in bytes.lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.hasPrefix("data:") { continue }
                let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let u = parseUsage(json) { usageTokens = u }
                guard let choices = json["choices"] as? [[String: Any]],
                      let first = choices.first,
                      let delta = first["delta"] as? [String: Any] else { continue }
                if let c = delta["content"] as? String, !c.isEmpty {
                    full += c
                    onDelta(full)
                }
            }
        } catch {
            if full.isEmpty {
                return try await chat(
                    baseURL: baseURL, apiKey: apiKey, model: model,
                    systemPrompt: systemPrompt, messages: messages, timeout: timeout
                )
            }
            throw error
        }
        let trimmed = full.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await chat(
                baseURL: baseURL, apiKey: apiKey, model: model,
                systemPrompt: systemPrompt, messages: messages, timeout: timeout
            )
        }
        let tokens = usageTokens ?? estimateTokens(messages: messages, systemPrompt: systemPrompt, output: trimmed)
        return ChatResult(text: trimmed, tokens: tokens)
    }

    /// 让接口在流式结束时附带 usage；部分兼容接口不识别该参数时会直接忽略，不影响对话。
    private static func buildRequest(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        messages: [(String, String)],
        stream: Bool,
        timeout: Int
    ) throws -> URLRequest {
        guard let url = endpoint(baseURL) else {
            throw StoreError("接口 Base URL 不正确")
        }
        let out = buildMessages(systemPrompt: systemPrompt, messages: messages)
        let modelName = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "gpt-4o-mini" : model.trimmingCharacters(in: .whitespacesAndNewlines)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = TimeInterval(max(10, timeout))
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        var body: [String: Any] = [
            "model": modelName,
            "messages": out,
            "stream": stream
        ]
        if stream {
            body["stream_options"] = ["include_usage": true]
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private static func parseUsage(_ json: [String: Any]) -> Int? {
        if let usage = json["usage"] as? [String: Any] {
            if let total = usage["total_tokens"] as? Int, total > 0 { return total }
            if let total = usage["total_tokens"] as? Double, total > 0 { return Int(total) }
            let p = (usage["prompt_tokens"] as? Int) ?? 0
            let c = (usage["completion_tokens"] as? Int) ?? 0
            if p + c > 0 { return p + c }
        }
        return nil
    }

    static func estimateTokens(messages: [(String, String)], systemPrompt: String, output: String) -> Int {
        var chars = systemPrompt.count + output.count
        for (_, m) in messages { chars += m.count }
        return max(1, Int(Double(chars) * 0.7))
    }

    private static func cleanErrorBody(_ raw: String) -> String {
        if let data = raw.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                return msg
            }
            if let msg = json["message"] as? String { return msg }
            if let detail = json["detail"] as? String { return detail }
        }
        return raw
    }
}