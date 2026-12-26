# MuseMux for iOS

非官方第三方 iOS 客户端，参考 [zgyi9023/musemux](https://github.com/zgyi9023/musemux) 的核心思路实现（原生 SwiftUI，不使用网页套壳界面）：

- **多账号隔离**：每个 Muse 账号使用独立的 `WKWebsiteDataStore(forIdentifier:)` 持久化容器，Cookie / localStorage 互不互通，可随时切换。
- **额度看板**：从 muse.ai 页面读取用量百分比，展示已用 / 剩余额度，≥90% 标红并标记最佳额度账号。
- **群聊调度**：多个 Muse 账号 + OpenAI 兼容 API 成员进同一个群聊，支持并行、接力两种模式；Muse 账号走页面 DOM 通道（复用上游 `muse_bridge.js`，含状态检测、自动批准开关、对话提取），API 成员走原生网络请求。
- **单聊 & API 成员**：Muse 账号单聊 / 任意 OpenAI 兼容 API（Base URL、Key、模型、系统提示词）。
- **离线可用**：账号、额度缓存、群聊 / 单聊历史、设置全部保存在本地；发消息时才需要联网。
- **本地备份**：导出 JSON，清空本地数据。

## 构建

GitHub Actions（macOS 15 + XcodeGen）自动打包未签名 IPA，推送 `main` 即触发，产物在 Actions artifact 和 `dist/MuseMux.ipa`。

```bash
xcodegen generate
xcodebuild archive -project MuseMux.xcodeproj -scheme MuseMux -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -archivePath build/MuseMux.xcarchive CODE_SIGNING_ALLOWED=NO
```

## 风险提示

多账号与页面自动填写属于非官方用法，可能触发平台风控（限流、验证或封号），请自行评估、自担风险。本项目与 Meta / Muse 无关。`muse_bridge.js` 来自上游 MIT/Apache-2.0 项目，许可证见 `LICENSE`、`LICENSE-APACHE-2.0`、`NOTICE`。