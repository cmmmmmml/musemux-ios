# MuseMux for iOS（v2.1 多账号登录版）

非官方第三方 iOS 多账号工作台，参考 [zgyi9023/musemux](https://github.com/zgyi9023/musemux) 与「叠号」的使用方式：同时登录多个 Muse 账号，点哪个账号就用哪个号发消息。

- **多账号独立登录**：每个账号使用独立的 `WKWebsiteDataStore(forIdentifier:)` 容器保存 Cookie / 登录态，互不串号；可随时切换。
- **点账号即聊天**：已登录账号点进去直接进入原生聊天界面（消息列表、输入框、流式显示、删除等均为原生 SwiftUI）；只有未登录或登录过期时才显示 muse.ai 登录页，登录成功后自动切回原生聊天。
- **群聊调度**：多个 Muse 账号 + OpenAI 兼容 API 成员进同一个群聊，支持并行、接力、指挥官（汇总）三种模式与「续议一轮」。
- **额度看板**：读取各账号用量百分比，≥90% 标红并标记最佳额度账号，可一键刷新。
- **备份与同步**：支持导出/粘贴导入本地备份 JSON，以及 WebDAV 上传 / 恢复（账号、API 成员、聊天记录、设置）。
- **离线可用**：账号、额度缓存、群聊 / 单聊历史、设置全部保存在本地；离线可查看，发消息时才联网。

## 构建

GitHub Actions（macOS + XcodeGen）自动打包未签名 IPA，推送 `main` 即触发，产物在 Actions artifact 和 `dist/MuseMux.ipa`。
