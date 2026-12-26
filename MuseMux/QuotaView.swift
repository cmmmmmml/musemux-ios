import SwiftUI

struct QuotaRing: View {
    let used: Int?
    let size: CGFloat

    private var fraction: CGFloat {
        guard let used = used else { return 0 }
        return CGFloat(min(100, max(0, used))) / 100.0
    }

    private var color: Color {
        guard let used = used else { return Theme.sub.opacity(0.4) }
        if used >= 90 { return Theme.red }
        if used >= 70 { return Theme.amber }
        return Theme.accent
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.card2, lineWidth: 7)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let used = used {
                VStack(spacing: 0) {
                    Text("\(used)%")
                        .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)
                    Text("已用")
                        .font(.system(size: size * 0.13))
                        .foregroundColor(Theme.sub)
                }
            } else {
                Text("--")
                    .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.sub)
            }
        }
        .frame(width: size, height: size)
    }
}

struct QuotaView: View {
    @EnvironmentObject var store: AppStore

    private var accounts: [MuseAccount] {
        store.state.accounts
    }

    private var bestId: String? {
        let judged = accounts.filter { $0.quotaPercent != nil }
        guard !judged.isEmpty else { return nil }
        return judged.min { ($0.quotaPercent ?? 0) < ($1.quotaPercent ?? 0) }?.id
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        topCard
                        if accounts.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "chart.bar.xaxis")
                                    .font(.system(size: 38))
                                    .foregroundColor(Theme.accent)
                                Text("还没有账号用量")
                                    .font(.headline)
                                    .foregroundColor(Theme.text)
                                Text("到「账号」页添加 API 账号后，每次对话的 token 用量会自动统计到这里。")
                                    .font(.caption)
                                    .foregroundColor(Theme.sub)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity)
                            .cardStyle()
                        } else {
                            ForEach(accounts) { acc in
                                QuotaCard(account: acc, isBest: acc.id == bestId)
                            }
                            Text("用量为本机累计统计（优先取接口返回的 usage，没有则按字数估算）；给账号设置月上限后显示百分比，≥90% 标红。")
                                .font(.caption2)
                                .foregroundColor(Theme.sub)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 10)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("额度看板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.refreshAllQuotas()
                    } label: {
                        Label("说明", systemImage: "info.circle")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }

    private var topCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.16)).frame(width: 48, height: 48)
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Theme.accent2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("全部账号额度")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                if let best = accounts.first(where: { $0.id == bestId }), let rem = best.quotaRemainingPercent {
                    Text("当前最充足：\(best.displayName)（剩余 \(rem)%）")
                        .font(.caption)
                        .foregroundColor(Theme.green)
                } else {
                    Text("给账号设置月额度上限后显示用量百分比")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                }
            }
            Spacer()
        }
        .padding(16)
        .cardStyle()
    }
}

struct QuotaCard: View {
    @EnvironmentObject var store: AppStore
    let account: MuseAccount
    let isBest: Bool

    private var used: Int? { account.quotaPercent }

    private var statusText: String {
        account.isConfigured ? "接口已配置" : "未配置接口"
    }

    private var statusColor: Color {
        account.isConfigured ? Theme.green : Theme.amber
    }

    var body: some View {
        HStack(spacing: 14) {
            QuotaRing(used: used, size: 76)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(account.displayName)
                        .font(.headline)
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    if isBest {
                        Text("最佳额度")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.green.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    if let used = used, used >= 90 {
                        Text("接近上限")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(Theme.red)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.red.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }
                if let used = used, let rem = account.quotaRemainingPercent {
                    Text("已用 \(used)% · 剩余 \(rem)% · \(fmtTokens(account.quotaUsedTokens)) / \(fmtTokens(account.quotaLimitTokens))")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(used >= 90 ? Theme.red : (used >= 70 ? Theme.amber : Theme.accent2))
                        .lineLimit(2)
                } else {
                    Text("已用 \(fmtTokens(account.quotaUsedTokens)) tokens · 未设月上限")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                }
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText).font(.caption).foregroundColor(statusColor)
                    if let ts = account.quotaUpdatedAt {
                        Text("· 更新于 \(relativeTime(ts))")
                            .font(.caption)
                            .foregroundColor(Theme.sub)
                    }
                }
                HStack(spacing: 8) {
                    NavigationLink(destination: AccountDetailView(accountId: account.id)) {
                        Text("查看账号")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Theme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.resetQuota(for: account)
                    } label: {
                        Text("重置用量")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Theme.card2)
                            .foregroundColor(Theme.text)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .cardStyle()
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(isBest ? Theme.green.opacity(0.45) : Color.clear, lineWidth: 1.2)
        )
    }
}