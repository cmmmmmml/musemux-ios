# MuseMux for iOS（v2.0 全原生 API 多账号版）

纯原生 SwiftUI 多账号 AI 工作台，**不包含任何 WebView / WebKit / 网页套壳**，不连接 muse.ai。参考 [zgyi9023/musemux](https://github.com/zgyi9023/musemux) 的多账号调度思路，把每个账号做成独立配置的原生 OpenAI 兼容接口。

## 功能

- **多账号**：每个账号独立配置 Base URL、API Key、模型、系统提示词、月 token 上限与备注；互不干扰，全部保存在本机。
- **原生单聊**：URLSession 直连接口，SSE 流式逐字输出，接口不支持流式时自动回退普通请求。
- **群聊调度**：把多个账号拉进同一个群聊，支持并行、接力、指挥官（全员并行后由首位成员综合汇总）三种模式，支持「续议一轮」。
- **额度看板**：累计每个账号的 token 用量（优先读取接口返回的 usage，没有则本地估算），设置月上限后显示百分比，≥90% 标红并标记最佳额度账号，可一键重置。
- **完全离线可用**：账号、对话历史、群聊记录、用量统计、设置全部本地持久化；离线时可查看和管理全部数据，仅发消息时需要联网访问你配置的接口。
- **本地备份**：导出 JSON，清空本地数据。

## 构建

GitHub Actions（macOS + XcodeGen）自动打包未签名 IPA，推送 `main` 即触发，产物在 Actions artifact 和 `dist/MuseMux.ipa`。

```bash
xcodegen generate
xcodebuild archive -project MuseMux.xcodeproj -scheme MuseMux -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -archivePath build/MuseMux.xcarchive CODE_SIGNING_ALLOWED=NO
```