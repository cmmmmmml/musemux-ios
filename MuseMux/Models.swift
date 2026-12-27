import Foundation
import SwiftUI

struct MuseAccount: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var cookie: String
    var vmId: String
    var nodeId: String
    var createdAt: Date = Date()
}

struct ChatThread: Identifiable, Equatable {
    /// nil means the account's main chat.
    let sessionId: String?
    let title: String
    let updatedAtMs: Double
    let unread: Int
    let pinned: Bool

    var id: String { sessionId ?? "__main__" }
}

struct ChatMessage: Identifiable, Equatable {
    let id: String
    let role: String // "user" | "assistant"
    let text: String
    let seq: Int
    let pending: Bool
}

struct MuseSpace: Identifiable, Equatable {
    let spaceId: String
    let slug: String
    let name: String
    let runtime: String
    let status: String
    let shared: Bool
    let published: Bool
    let updatedAtMs: Double

    var id: String { spaceId.isEmpty ? slug : spaceId }
}

struct GatewayStatus: Equatable {
    var connected: Bool = false
    var connecting: Bool = false
    var label: String = "未连接"
}