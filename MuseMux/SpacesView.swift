import SwiftUI

struct SpacesView: View {
    @EnvironmentObject private var store: MuseStore

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                if let account = store.activeAccount {
                    SpacesContent(session: store.session(for: account))
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 40, weight: .light)).foregroundStyle(.white.opacity(0.5))
                        Text("先添加 Muse 账号").font(.headline)
                        Text("空间列表直接调用当前账号的 Muse 接口。")
                            .font(.footnote).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .navigationTitle("Muse 空间")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

struct SpacesContent: View {
    @ObservedObject var session: AccountSession
    @State private var selected: MuseSpace?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if !session.status.connected && !session.status.connecting {
                    VStack(spacing: 10) {
                        Text("正在准备当前账号…").font(.footnote).foregroundStyle(.white.opacity(0.6))
                        Button("重新连接") { Task { await session.connectIfNeeded() } }
                            .font(.footnote.weight(.semibold))
                    }
                    .padding(.top, 40)
                }
                if let err = session.errorText, !err.isEmpty {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(Color(red: 1.0, green: 0.6, blue: 0.6))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.12)))
                }
                if session.loadingSpaces && session.spaces.isEmpty {
                    ProgressView("读取 Muse 空间…").padding(.top, 40)
                } else if session.spaces.isEmpty && session.status.connected {
                    VStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 38, weight: .light)).foregroundStyle(.white.opacity(0.4))
                        Text("这个账号还没有空间").font(.subheadline.weight(.medium))
                        Text("接口：GET /spaces/v2").font(.caption2).foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(.top, 50)
                } else {
                    ForEach(session.spaces) { space in
                        Button {
                            selected = space
                        } label: {
                            SpaceCard(space: space)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .refreshable {
            await session.connectIfNeeded()
            await session.loadSpaces()
        }
        .task(id: session.accountId) {
            await session.connectIfNeeded()
            await session.loadSpaces()
        }
        .sheet(item: $selected) { space in
            SpaceDetailSheet(space: space, session: session)
        }
    }
}

struct SpaceCard: View {
    let space: MuseSpace

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.26, green: 0.5, blue: 1.0).opacity(0.85), Color(red: 0.35, green: 0.28, blue: 0.85).opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 46, height: 46)
                Image(systemName: "square.grid.2x2.fill").foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(space.name).font(.headline).lineLimit(1)
                Text("/\(space.slug)").font(.caption2.monospaced()).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                HStack(spacing: 6) {
                    StatusPill(text: space.status, ok: space.status.lowercased().contains("ready") || space.status.lowercased().contains("complete"))
                    if space.published { StatusPill(text: "已发布", ok: true) }
                    if space.shared { StatusPill(text: "共享", ok: true) }
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.4))
        }
        .glassCard()
    }
}

struct SpaceDetailSheet: View {
    let space: MuseSpace
    @ObservedObject var session: AccountSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(space.name).font(.title2.weight(.bold))
                            Text("/\(space.slug)").font(.footnote.monospaced()).foregroundStyle(.white.opacity(0.55))
                        }
                        VStack(spacing: 0) {
                            row("Space ID", space.spaceId.isEmpty ? "—" : space.spaceId)
                            Divider().overlay(Color.white.opacity(0.08))
                            row("Runtime", space.runtime)
                            Divider().overlay(Color.white.opacity(0.08))
                            row("构建状态", space.status)
                            Divider().overlay(Color.white.opacity(0.08))
                            row("共享", space.shared ? "是" : "否")
                            Divider().overlay(Color.white.opacity(0.08))
                            row("已发布", space.published ? "是" : "否")
                            Divider().overlay(Color.white.opacity(0.08))
                            row("更新时间", formattedDate)
                        }
                        .glassCard()
                        Text("空间数据由 Muse 原生网关 GET /spaces/v2 直接返回。")
                            .font(.caption2).foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(18)
                }
            }
            .navigationTitle("空间详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.55))
            Spacer()
            Text(value).font(.caption.monospaced()).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
    }

    private var formattedDate: String {
        guard space.updatedAtMs > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: space.updatedAtMs / 1000)
        return Self.formatter.string(from: date)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}