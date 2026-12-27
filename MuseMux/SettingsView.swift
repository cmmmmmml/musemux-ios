import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var showExport = false
    @State private var showImport = false
    @State private var showClearConfirm = false
    @State private var syncBusy = false
    @State private var syncStatus = ""

    private var webdavURL: Binding<String> {
        Binding(
            get: { store.state.settings.webdavURL ?? "" },
            set: { store.state.settings.webdavURL = $0 }
        )
    }

    private var webdavUser: Binding<String> {
        Binding(
            get: { store.state.settings.webdavUser ?? "" },
            set: { store.state.settings.webdavUser = $0 }
        )
    }

    private var webdavPassword: Binding<String> {
        Binding(
            get: { store.state.settings.webdavPassword ?? "" },
            set: { store.state.settings.webdavPassword = $0 }
        )
    }

    private var museURL: Binding<String> {
        Binding(
            get: { store.state.settings.museURL },
            set: { store.state.settings.museURL = $0 }
        )
    }

    private var autoApprove: Binding<Bool> {
        Binding(
            get: { store.state.settings.autoApprove },
            set: { store.state.settings.autoApprove = $0 }
        )
    }

    private var preferAlways: Binding<Bool> {
        Binding(
            get: { store.state.settings.preferAlways },
            set: { store.state.settings.preferAlways = $0 }
        )
    }

    private var allowAllTools: Binding<Bool> {
        Binding(
            get: { store.state.settings.allowAllTools },
            set: { store.state.settings.allowAllTools = $0 }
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
                        syncCard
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
            .sheet(isPresented: $showImport) {
                ImportSheet()
            }
            .confirmationDialog("清空全部本地数据？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空账号、对话和设置", role: .destructive) {
                    store.clearAllData()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会删除本机所有账号（含独立容器数据）、API 成员、群聊记录和设置，无法恢复。")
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
                Text("版本 2.2.0 · 原生 SwiftUI · 多账号独立登录")
                    .font(.caption)
                    .foregroundColor(Theme.sub)
                Text("界面与数据完全本地化，离线可查看账号、额度和聊天记录")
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
            Text("Muse 页面设置")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.text)
            VStack(alignment: .leading, spacing: 7) {
                Text("Muse 网址").font(.caption).foregroundColor(Theme.sub)
                TextField("https://muse.ai/", text: museURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            Toggle(isOn: autoApprove) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动批准工具确认卡").foregroundColor(Theme.text)
                    Text("风险自担：确认卡不会自动批准账号安全相关操作")
                        .font(.caption2)
                        .foregroundColor(Theme.sub)
                }
            }
            .tint(Theme.accent)

            if autoApprove.wrappedValue {
                Toggle(isOn: preferAlways) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("优先选择「总是允许」").foregroundColor(Theme.text)
                        Text("遇到工具授权弹窗时优先点总是允许")
                            .font(.caption2)
                            .foregroundColor(Theme.sub)
                    }
                }
                .tint(Theme.accent)

                Toggle(isOn: allowAllTools) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("允许全部工具/网络权限").foregroundColor(Theme.text)
                        Text("包含删除、覆盖、网络等敏感操作，务必确认风险")
                            .font(.caption2)
                            .foregroundColor(Theme.amber)
                    }
                }
                .tint(Theme.accent)
            }
        }
        .padding(16)
        .cardStyle()
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "icloud.and.arrow.up")
                    .foregroundColor(Theme.accent2)
                Text("WebDAV 记忆备份同步")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.text)
            }
            Text("把账号列表、API 成员、聊天记录和设置备份到自己的 WebDAV（如坚果云、Nextcloud）。填目录地址即可，文件名为 MuseMux-backup.json。")
                .font(.caption2)
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("WebDAV 目录地址").font(.caption).foregroundColor(Theme.sub)
                TextField("https://dav.example.com/dav/backup", text: webdavURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(Theme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(Theme.text)
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("账号").font(.caption).foregroundColor(Theme.sub)
                    TextField("WebDAV 用户名", text: webdavUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(Theme.text)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("密码 / 应用密码").font(.caption).foregroundColor(Theme.sub)
                    SecureField("仅保存在本机", text: webdavPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(Theme.text)
                }
            }
            HStack(spacing: 10) {
                Button {
                    guard !syncBusy else { return }
                    syncBusy = true
                    syncStatus = "正在上传…"
                    Task {
                        let msg = await store.uploadWebDAV()
                        await MainActor.run {
                            syncBusy = false
                            syncStatus = msg
                            store.showToast(msg)
                        }
                    }
                } label: {
                    Text(syncBusy ? "请稍候…" : "上传到 WebDAV")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.accent.opacity(0.18))
                        .foregroundColor(Theme.accent2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(syncBusy || (store.state.settings.webdavURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    guard !syncBusy else { return }
                    syncBusy = true
                    syncStatus = "正在从云端恢复…"
                    Task {
                        let msg = await store.downloadWebDAV()
                        await MainActor.run {
                            syncBusy = false
                            syncStatus = msg
                            store.showToast(msg)
                        }
                    }
                } label: {
                    Text("从 WebDAV 恢复")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.green.opacity(0.14))
                        .foregroundColor(Theme.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(syncBusy || (store.state.settings.webdavURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !syncStatus.isEmpty {
                Text(syncStatus)
                    .font(.caption2)
                    .foregroundColor(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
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
                statBox("API 成员", "\(store.state.apiMembers.count)")
                statBox("对话", "\(store.state.threads.count)")
                statBox("消息", "\(store.state.threads.reduce(0) { $0 + $1.messages.count })")
            }
            Button {
                showImport = true
            } label: {
                Label("导入本地备份 JSON", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.green.opacity(0.14))
                    .foregroundColor(Theme.green)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                Text("使用说明与风险提示")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.text)
            }
            Text("• 本应用是非官方第三方工具，与 Meta / Muse 无关。\n• 每个 Muse 账号使用独立登录态，互不串号；登录时显示 muse.ai 登录页，登录成功后点账号直接进入原生聊天界面。\n• 多账号、自动发送与群聊调度属于非官方用法，可能触发平台风控（限流、验证或封号），请自行评估、自担风险。\n• API 成员的 Key 仅保存在本机，不会上传。\n• 聊天界面需要网络连接才能向 Muse 或 API 发消息；其余界面和本地历史完全离线可用。")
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
struct ImportSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Text("粘贴之前导出的备份 JSON，或把内容复制到剪贴板后点下方按钮。导入会覆盖当前账号、API 成员、聊天记录和设置。")
                        .font(.caption)
                        .foregroundColor(Theme.sub)
                        .padding(.horizontal, 14)
                    TextEditor(text: $text)
                        .font(.system(size: 12, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14)
                    Button {
                        if let s = UIPasteboard.general.string { text = s }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.card2)
                            .foregroundColor(Theme.text)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    if !errorText.isEmpty {
                        Text(errorText)
                            .font(.caption)
                            .foregroundColor(Theme.red)
                            .padding(.horizontal, 14)
                    }
                    Spacer()
                }
                .padding(.top, 12)
            }
            .navigationTitle("导入本地备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("导入") {
                        if let err = store.importJSON(text) {
                            errorText = err
                        } else {
                            store.showToast("导入成功")
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
