import Foundation
import SwiftUI

// MARK: - Persisted models

struct MuseAccount: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var alias: String = ""
    var tag: String = ""
    var note: String = ""
    var pinned: Bool = false
    var createdAt: Double = Date().timeIntervalSince1970
    var quotaUsed: Int? = nil
    var quotaRemaining: Int? = nil
    var quotaUpdatedAt: Double? = nil
    var authState: String = "unknown"      // authenticated / logged_out / unknown
    var botState: String = "idle"          // idle / working / needs_auth
    var lastSeenAt: Double = 0
}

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
    var channel: String? = nil             // dom / api
}

struct ChatThread: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String = ""
    var memberKeys: [String] = []
    var mode: String = "parallel"          // parallel / relay / direct
    var isGroup: Bool = true
    var messages: [ChatMessage] = []
    var createdAt: Double = Date().timeIntervalSince1970
    var updatedAt: Double = Date().timeIntervalSince1970
}

struct AppSettings: Codable, Equatable {
    var museURL: String = "https://muse.ai/"
    var autoApprove: Bool = false
    var preferAlways: Bool = true
    var allowAllTools: Bool = false
    var webdavURL: String? = nil
    var webdavUser: String? = nil
    var webdavPassword: String? = nil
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