import SwiftUI

struct AccountWorkspaceView: View {
    @ObservedObject var session: AccountSession
    let embedded: Bool
    @State private var input = ""
    @State private var showAccountMenu = false

    var body: some View {
        ZStack {
            if !embedded { AppBackground() }
            VStack(spacing: 0) {
                statusHeader
                threadStrip
                Divider().overlay(Color.white.opacity(0.08))
                messageList
                inputBar
            }
        }
        .navigationTitle(session.account.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embedded {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await session.connectIfNeeded()
                            await session.loadThreads()
                            await session.loadHistory(threadId: session.selectedThreadId)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task(id: session.accountId) {
            await session.connectIfNeeded()
            if session.threads.isEmpty { await session.loadThreads() }
            if session.messages.isEmpty { await session.loadHistory(threadId: session.selectedThreadId) }
        }
    }

    private var statusHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.account.name).font(.headline)
                HStack(spacing: 6) {
                    StatusPill(text: session.status.label, ok: session.status.connected)
                    if session.sending {
                        Text("Muse 正在回复…").font(.caption2).foregroundStyle(Color(red: 0.58, green: 0.8, blue: 1.0))
                    }
                }
            }
            Spacer()
            Button {
                Task { await session.newChat() }
            } label: {
                Label("新对话", systemImage: "square.and.pencil")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.09)))
            }
            .disabled(!session.status.connected)
        }
        .padding(.horizontal, 16)
        .padding(.top, embedded ? 8 : 4)
        .padding(.bottom, 10)
    }

    private var threadStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if session.threads.isEmpty {
                    threadChip(title: "主聊天 · Muse", selected: session.selectedThreadId == nil) {
                        Task { await session.selectThread(nil) }
                    }
                } else {
                    ForEach(session.threads) { t in
                        threadChip(title: (t.unread > 0 ? "● " : "") + t.title, selected: session.selectedThreadId == t.sessionId) {
                            Task { await session.selectThread(t.sessionId) }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private func threadChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(selected ? Color(red: 0.24, green: 0.5, blue: 1.0) : Color.white.opacity(0.07)))
                .foregroundStyle(selected ? .white : Color.white.opacity(0.72))
        }
        .buttonStyle(.plain)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let err = session.errorText, !err.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(err).font(.caption).foregroundStyle(.white.opacity(0.85))
                            Spacer()
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
                        .padding(.horizontal, 14)
                    }
                    if session.loadingMessages && session.messages.isEmpty {
                        ProgressView("读取对话记录…").padding(.top, 40)
                    } else if session.messages.isEmpty && session.status.connected {
                        VStack(spacing: 10) {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(.white.opacity(0.35))
                            Text("直接发消息给这个 Muse 账号").font(.subheadline.weight(.medium))
                            Text("消息通过加密 Noise 网关直接提交到 Muse，不使用 DOM 注入。")
                                .font(.caption2).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center)
                        }
                        .padding(.top, 50)
                        .padding(.horizontal, 30)
                    } else {
                        ForEach(session.messages) { msg in
                            MessageBubble(message: msg)
                                .id(msg.id)
                        }
                        if session.sending {
                            HStack(spacing: 8) {
                                ProgressView().scaleEffect(0.75).tint(.white.opacity(0.7))
                                Text("Muse 正在思考…").font(.caption).foregroundStyle(.white.opacity(0.55))
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    Color.clear.frame(height: 2).id("bottom")
                }
                .padding(.vertical, 14)
            }
            .onChange(of: session.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: session.sending) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("给 \(session.account.name) 发消息…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.09)))
                .foregroundStyle(.white)
                .disabled(!session.status.connected)
            if session.sending {
                Button {
                    Task { await session.cancelGeneration() }
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.red.opacity(0.85)))
                        .foregroundStyle(.white)
                }
            } else {
                Button {
                    let text = input
                    input = ""
                    Task { await session.send(text) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(canSend ? Color(red: 0.24, green: 0.52, blue: 1.0) : Color.white.opacity(0.12)))
                        .foregroundStyle(.white)
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private var canSend: Bool {
        session.status.connected && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom) {
            if message.role == "user" { Spacer(minLength: 46) }
            VStack(alignment: message.role == "user" ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 15.5))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(message.role == "user"
                                  ? LinearGradient(colors: [Color(red: 0.22, green: 0.48, blue: 1.0), Color(red: 0.18, green: 0.38, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                  : LinearGradient(colors: [Color.white.opacity(0.11), Color.white.opacity(0.075)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .stroke(Color.white.opacity(message.role == "user" ? 0.0 : 0.07), lineWidth: 1)
                    )
                if message.pending {
                    Text("生成中…").font(.caption2).foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 4)
                }
            }
            if message.role != "user" { Spacer(minLength: 46) }
        }
        .padding(.horizontal, 14)
    }
}