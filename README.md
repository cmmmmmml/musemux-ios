# MuseMux iOS（v3.0 原生协议版）

非官方第三方工具，与 Meta / Muse 无关。多账号使用与私有协议接入可能触发平台风控，请自行评估。

## 这一版是什么

- **纯 SwiftUI 原生界面**：没有 WKWebView、没有网页壳、没有 DOM 注入，安装包里不包含任何 HTML/JS。
- **直接调用 Muse 接口**：
  - 登录验证：`POST https://muse.ai/api/auth/check` → `GET https://muse.ai/api/session` → `POST https://muse.ai/api/hatch/token`
  - 原生加密网关：`wss://hatch.metaaivm.com/v1/noise`，在 Swift 内实现 `Noise_XX_25519_AESGCM_SHA256`（CryptoKit X25519 + AES-GCM + SHA-256）与 protobuf 封包
  - 聊天：`/chat/history` 读取、`/chat/stream` 发送、`/chat/cancel` 停止、`/api/session/*` 会话管理
  - 空间：`/spaces/v2` 直接读取账号空间列表
- **多账号**：每个账号独立保存 hatch_sess 会话密钥与 node_id，各自建立独立 Noise 网关连接；点哪个账号就进入哪个账号的原生聊天并发消息。
- **离线可用**：App 本体与账号列表、已拉取的对话/空间缓存在本机，无网也能打开界面。

## 登录说明

Muse（muse.ai）的网页登录是 Meta 账号中心加密流程，第三方客户端没有公开登录 API。本 App 不使用网页容器，而是采用「会话密钥原生验证」：
在已登录 muse.ai 的浏览器里复制 `hatch_sess` Cookie 值（或整段 Cookie），粘贴到 App 的添加账号页，App 直接调用 Muse 的三个 HTTPS 接口验证并登录。验证通过后所有功能都不再依赖浏览器。

## 构建

GitHub Actions 自动生成未签名 IPA：`.github/workflows/build-ipa.yml`（`macos-15-intel`）。
产物：`dist/MuseMux.ipa`，artifact 名 `MuseMux-ipa`。