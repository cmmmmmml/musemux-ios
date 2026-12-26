import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var showExport = false
    @State private var showClearConfirm = false

    private var defaultBaseURL: Binding<String> {
        Binding(
            get: { store.state.settings.defaultBaseURL },
            set: { store.state.settings.defaultBaseURL = $0 }
        )
    }

    private var defaultModel: Binding<String> {
        Binding(
            get: { store.state.settings.defaultModel },
            set: { store.state.settings.defaultModel = $0 }
        )
    }

    private var streaming: Binding<Bool> {
        Binding(
            get: { store.state.settings.streaming },
            set: { store.state.settings.streaming = $0 }
        )
    }

    private var timeoutText: Binding<String> {
        Binding(
            get: { String(store.state.settings.requestTimeout) },
            set: { store.state.settings.requestTimeout = max(10, min(600, Int($0) ?? 180)) }
        )
    }

    private var roundsText: Binding<String> {
        Binding(
            get: { String(store.state.settings.historyRounds) },
            set: { store.state.settings.historyRounds = max(1, min(50, Int($0) ?? 12)) }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        aboutCard
                        engineCard
                        dataCard
                        disclaimerCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: store.state.settings) { _, _ in
                store.settingsChanged()
            }
            .sheet(isPresented: $showExport) {
                ExportSheet(json: store.exportJSONString())
            }
            .confirmationDialog("清空全部本地数据？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空账号、对话和设置", role: .destructive) {
                    store.clearAllData()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会删除本机所有账号（含 API Key）、群聊记录和设置，无法恢复。")
            }
        }
    }

    private var aboutCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("MuseMux for iOS")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                Text("版本 2.0.0 · 全原生 SwiftUI · 零网页容器")
                    .font(.caption)
                    .foregroundColor(Theme.sub)
                Text("界面、账号、群聊、用量统计全部本地化，离线可用")
                    .font(.caption2)
                    .foregroundColor(Theme.sub)
            }
            Spacer()
        }
        .padding(16)
        .cardStyle()
    }

    private var engineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("接口默认设置")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.text)
            VStack(alignment: .leading, spacing: 7) {
                Text("默认 Base URL").font(.caption).foregroundColor(Theme.sub)
                TextField("https://api.openai.com/v1", text: defaultBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("默认模型").font(.caption).foregroundColor(Theme.sub)
                TextField("gpt-4o-mini", text: defaultModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            Toggle(isOn: streaming) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("流式输出（SSE）").foregroundColor(Theme.text)
                    Text("逐字显示回答；接口不支持时自动回退普通请求")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
            }
            .tint(Theme.accent)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("请求超时（秒）").font(.caption).foregroundColor(Theme.sub)
                    TextField("180", text: timeoutText)
                        .keyboardType(.numberPad)
                        .padding(12)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(Theme.text)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("携带历史轮数").font(.caption).foregroundColor(Theme.sub)
                    TextField("12", text: roundsText)
                        .keyboardType(.numberPad)
                        .padding(12)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(Theme.text)
                }
            }
        }
        .padding(16)
        .cardStyle()
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("本地数据")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.text)
            HStack(spacing: 10) {
                statBox("账号", "\(store.state.accounts.count)")
                statBox("已配置", "\(store.state.accounts.filter { $0.isConfigured }.count)")
                statBox("对话", "\(store.state.threads.count)")
                statBox("消息", "\(store.state.threads.reduce(0) { $0 + $1.messages.count })")
            }
            Button {
                showExport = true
            } label: {
                Label("导出本地备份 JSON", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.accent.opacity(0.16))
                    .foregroundColor(Theme.accent2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Button(role: .destructive) {
                showClearConfirm = true
            } label: {
                Label("清空全部本地数据", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.red.opacity(0.12))
                    .foregroundColor(Theme.red)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(16)
        .cardStyle()
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            Text(title)
                .font(.caption2)
                .foregroundColor(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.card2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var disclaimerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundColor(Theme.amber)
                Text("使用说明")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.text)
            }
            Text("• 本应用是纯原生 SwiftUI 编写的多账号 AI 工作台，不加载任何网页，不再连接 muse.ai。\n• 每个账号可配置任意 OpenAI 兼容接口（Base URL / Key / 模型 / 系统提示词），互不干扰。\n• 群聊支持并行、接力、指挥官三种调度模式，另支持续议一轮与复制对话。\n• API Key、账号与聊天记录只保存在本机，不会上传到任何第三方服务器。\n• 离线时可查看和管理全部本地数据；发消息时需要网络访问你配置的接口。")
                .font(.caption)
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let json: String

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    Text(json)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Theme.text)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(14)
                }
            }
            .navigationTitle("本地备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: json) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}