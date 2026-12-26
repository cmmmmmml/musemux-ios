import Foundation
import SwiftUI

// MARK: - Persisted models

/// 原生 API 账号：每个账号拥有独立的接口地址、Key、模型、系统提示词与用量统计。
/// 不再使用 WKWebView / Cookie 容器，所有界面与对话全部由 SwiftUI + URLSession 完成。
struct MuseAccount: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var alias: String = ""
    var tag: String = ""
    var note: String = ""
    var pinned: Bool = false
    var createdAt: Double = Date().timeIntervalSince1970

    var baseURL: String = ""
    var apiKey: String = ""
    var model: String = ""
    var systemPrompt: String = ""

    /// 月额度上限（token）。0 表示不限制，只累计展示。
    var quotaLimitTokens: Int = 0
    /// 已累计消耗 token（根据接口返回的 usage 或本地估算）。
    var quotaUsedTokens: Int = 0
    var quotaUpdatedAt: Double? = nil
    var lastUsedAt: Double = 0
    var lastError: String? = nil

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, alias, tag, note, pinned, createdAt
        case baseURL, apiKey, model, systemPrompt
        case quotaLimitTokens, quotaUsedTokens, quotaUpdatedAt, lastUsedAt, lastError
    }

    /// 兼容 v1 的旧 state.json：缺少的新字段全部使用默认值。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        alias = try c.decodeIfPresent(String.self, forKey: .alias) ?? ""
        tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        createdAt = try c.decodeIfPresent(Double.self, forKey: .createdAt) ?? Date().timeIntervalSince1970
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
        quotaLimitTokens = try c.decodeIfPresent(Int.self, forKey: .quotaLimitTokens) ?? 0
        quotaUsedTokens = try c.decodeIfPresent(Int.self, forKey: .quotaUsedTokens) ?? 0
        quotaUpdatedAt = try c.decodeIfPresent(Double.self, forKey: .quotaUpdatedAt)
        lastUsedAt = try c.decodeIfPresent(Double.self, forKey: .lastUsedAt) ?? 0
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
    }

    var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayName: String {
        alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名账号" : alias
    }

    var modelDisplay: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "默认模型" : model
    }

    /// 0...100；未设置月上限时返回 nil。
    var quotaPercent: Int? {
        guard quotaLimitTokens > 0 else { return nil }
        let p = Double(quotaUsedTokens) / Double(quotaLimitTokens) * 100.0
        return min(100, max(0, Int(p.rounded())))
    }

    var quotaRemainingPercent: Int? {
        guard let p = quotaPercent else { return nil }
        return max(0, 100 - p)
    }
}

/// 旧版留下的 API 成员模型（仅用于兼容历史群聊里的 api: 成员）。
struct APIMember: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var baseURL: String = ""
    var apiKey: String = ""
    var model: String = ""
    var systemPrompt: String = ""
}

struct ChatMessage: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var role: String = "assistant"
    var senderId: String = ""
    var senderName: String = ""
    var text: String = ""
    var ts: Double = Date().timeIntervalSince1970
    var status: String = "done"            // sending / done / error
    var error: String? = nil
    var channel: String? = nil             // api
}

struct ChatThread: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String = ""
    var memberKeys: [String] = []
    var mode: String = "parallel"          // parallel / relay / commander / direct
    var isGroup: Bool = true
    var messages: [ChatMessage] = []
    var createdAt: Double = Date().timeIntervalSince1970
    var updatedAt: Double = Date().timeIntervalSince1970
}

struct AppSettings: Codable, Equatable {
    var defaultBaseURL: String = "https://api.openai.com/v1"
    var defaultModel: String = "gpt-4o-mini"
    var streaming: Bool = true
    var requestTimeout: Int = 180
    var historyRounds: Int = 12

    init() {}

    enum CodingKeys: String, CodingKey {
        case defaultBaseURL, defaultModel, streaming, requestTimeout, historyRounds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultBaseURL = try c.decodeIfPresent(String.self, forKey: .defaultBaseURL) ?? "https://api.openai.com/v1"
        defaultModel = try c.decodeIfPresent(String.self, forKey: .defaultModel) ?? "gpt-4o-mini"
        streaming = try c.decodeIfPresent(Bool.self, forKey: .streaming) ?? true
        requestTimeout = try c.decodeIfPresent(Int.self, forKey: .requestTimeout) ?? 180
        historyRounds = try c.decodeIfPresent(Int.self, forKey: .historyRounds) ?? 12
    }
}

struct AppState: Codable {
    var accounts: [MuseAccount] = []
    var apiMembers: [APIMember] = []
    var threads: [ChatThread] = []
    var settings: AppSettings = AppSettings()
}

struct StoreError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct ChatResult {
    let text: String
    let tokens: Int
}

// MARK: - Theme

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

enum Theme {
    static let bg = Color(hex: 0x080E1A)
    static let bg2 = Color(hex: 0x0C1526)
    static let card = Color(hex: 0x121D31)
    static let card2 = Color(hex: 0x18263F)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(hex: 0x3B82F6)
    static let accent2 = Color(hex: 0x22D3EE)
    static let green = Color(hex: 0x22C55E)
    static let amber = Color(hex: 0xF59E0B)
    static let red = Color(hex: 0xEF4444)
    static let text = Color(hex: 0xECF2FF)
    static let sub = Color(hex: 0x8FA3C4)
    static let cardGradient = LinearGradient(colors: [Color(hex: 0x16243C), Color(hex: 0x101A2C)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct CardBackground: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.cardGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func cardStyle(radius: CGFloat = 18) -> some View { modifier(CardBackground(radius: radius)) }
}

func fmtTime(_ ts: Double) -> String {
    guard ts > 0 else { return "—" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "MM-dd HH:mm"
    return f.string(from: Date(timeIntervalSince1970: ts))
}

func fmtShortTime(_ ts: Double) -> String {
    guard ts > 0 else { return "" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "HH:mm"
    return f.string(from: Date(timeIntervalSince1970: ts))
}

func relativeTime(_ ts: Double) -> String {
    guard ts > 0 else { return "—" }
    let diff = Date().timeIntervalSince1970 - ts
    if diff < 60 { return "刚刚" }
    if diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
    if diff < 86400 { return "\(Int(diff / 3600)) 小时前" }
    return fmtTime(ts)
}

func fmtTokens(_ n: Int) -> String {
    if n >= 1_000_000 { return String(format: "%.2fM", Double(n) / 1_000_000.0) }
    if n >= 10_000 { return String(format: "%.1fK", Double(n) / 1000.0) }
    return "\(n)"
}