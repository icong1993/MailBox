# MailBox 方案设计与架构文档

## 1. 背景与设计约束

MailBox 是为自托管部署的 `cloudflare-mail-assistant` 打造的原生 iOS 邮件客户端。项目整体建立在既有基建与现实约束之上：

1. **后端零改造**：上游 `cloudflare-mail-assistant` 保持原样部署，看板 `/dashboard*` 受 Cloudflare Access 保护，`/api/v1/*` 不经过 Access，直接通过 `MAIL-SIG-V1` 设备公钥签名鉴权。客户端完全消费现有 `/api/v1/*` 契约，不侵入服务端源码。
2. **一期聚焦单源（CF 助手）**：Gmail / Outlook / 163 邮箱当前已通过旁路转发规则把副本投递至专用域名别名，一期客户端直接对接 CF 助手，通过收信别名识别来源（`Gmail` / `Outlook` / `163 邮箱` / `个人域名直收`），天然规避多账号并列导致的重复邮件与双倍红点问题；多邮箱直连与去重融合留作 v2.0 演进。
3. **彻底远离 Liquid Glass**：目标真机运行最新 iOS（iOS 26），但明确拒绝 Liquid Glass 悬浮玻璃视觉。采用 `UIDesignRequiresCompatibility = true` + 哑光实色经典设计系统双重保障。
4. **免费自签与云端构建约束**：
   - 无 Apple Developer 付费账号，通过 GitHub Actions 云端无签名打包 `.ipa`，真机经 SideStore（`LocalDevVPN`）自签安装与每 7 天续签；
   - 免费账号仅 3 个活跃槽位（SideStore 占 1 个），一期严格保持**单主 Target**，不建 Widget / Notification Service Extension 等 App Extension；
   - 无 APNs 远程推送 / iCloud / Associated Domains Entitlement：秒级强提醒继续复用后端已部署的 Telegram 推送，客户端以 `BGAppRefreshTask` + 本地通知补充；
   - SideStore 自签会改写 Bundle ID（附加 TeamID 后缀）：Keychain 不硬编码 `accessGroup`，避免权限隔离失效；
   - 私有仓库 macOS runner 按 10 倍分钟计费：第三方依赖极简（核心仅引入 1 个纯 Swift 包 `GRDB.swift`），启用 SwiftPM 缓存与按需触发构建。

---

## 2. 总体系统架构

```mermaid
flowchart TB
    subgraph UI["Sources/UI (SwiftUI + ClassicChrome)"]
        Glance["GlanceView / GlanceHeroCard / GlanceMiniBar<br/>AI 速览首页 · 摘要跳转 · 待办闭环"]
        Mailboxes["MailboxesView<br/>置顶 AI 速览 · 智能邮箱与来源渠道"]
        List["MessageListView<br/>顶部速览条 · 分类 · 搜索 · 手势"]
        Detail["ThreadDetailView<br/>会话流 · AI卡 · 净化WebView · QuickLook"]
        Compose["ComposeView & DraftDock<br/>写信 · AI起草/润色 · 附件 · 撤销发送"]
        Settings["Settings & RulesManager<br/>启动入口 · 配对信息 · 别名映射 · 规则同步"]
    end

    subgraph Core["Sources/Core (纯 Swift 业务逻辑)"]
        Session["SessionManager<br/>配对 · Profile · 吊销登出"]
        Sync["SyncEngine<br/>增量同步 · 乐观更新 · 统计"]
        Outbox["OutboxQueue<br/>可配置延迟 Undo Send"]
        BG["BackgroundSyncManager<br/>BGAppRefreshTask · 本地通知"]
        DB["MailDatabase (GRDB)<br/>SQLite WAL · FTS5 · BodyCache"]
        Client["CloudflareMailClient<br/>/api/v1/* · CLOCK_SKEW 自校准"]
        Sig["MailSigV1Signer & DeviceKeyManager<br/>SecureEnclave P-256 · Keychain"]
    end

    subgraph Server["Cloudflare Workers (mail-assistant)"]
        API["/api/v1/*<br/>MAIL-SIG-V1 验签"]
        D1["D1 (元数据 / 草稿 / 规则 / Nonce)"]
        R2["R2 (原始 .eml / 附件)"]
        WAI["Workers AI (分类 / 摘要 / 写作)"]
    end

    UI --> Session
    UI --> Sync
    UI --> Outbox
    Sync --> DB
    Sync --> Client
    Outbox --> Client
    BG --> Sync
    Session --> Client
    Session --> Sig
    Client --> Sig
    Client <--> API
    API --> D1
    API --> R2
    API --> WAI
```

### 模块职责边界

- **`Sources/Core/Models`**：严格映射服务端 `/api/v1/*` 契约的不可变 `Sendable` 模型（`DomainTypes`、`APIModels`、`PolicyModels`）。
- **`Sources/Core/Security`**：零外部加密库，纯 `CryptoKit` + `Security` 实现 `Base64URL`、`KeychainStore`、`DeviceKeyManager`、`MailSigV1Signer`。
- **`Sources/Core/Network`**：`CloudflareMailClient` 统一封装全部 `/api/v1/*` 端点、错误信封解析（`V1ErrorEnvelope`）、`CLOCK_SKEW` 自动重试与 `Idempotency-Key` 幂等发信。
- **`Sources/Core/Storage`**：`MailDatabase` 封装 GRDB `DatabaseQueue`（WAL 模式）、Schema 迁移、FTS5 虚拟表维护、离线多视图查询与正文 LRU 缓存。
- **`Sources/Core/Services`**：面向 UI 的 `@MainActor @Observable` 状态协调层（`SessionManager`、`SyncEngine`、`OutboxQueue`、`BackgroundSyncManager`）。
- **`Sources/UI`**：SwiftUI 视图层与极薄的 UIKit 桥接（`ClassicChrome`、`SanitizedHTMLWebView`、`QuickLookPreviewSheet`）。

---

## 3. 安全认证与 `MAIL-SIG-V1` 协议实现

### 3.1 设备密钥生命周期

- **硬件优先，优雅降级**：`DeviceKeyManager` 在真机优先生成 `SecureEnclave.P256.Signing.PrivateKey`（私钥永不离开安全隔区）；在模拟器或受限环境自动降级为存储在 Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）中的 `P256.Signing.PrivateKey`。
- **公钥导出**：导出 65 字节非压缩点（`0x04 || X || Y`，即 `x963Representation`），编码为无 `=` 填充的 Base64URL。
- **签名格式**：使用 `signature(for:).rawRepresentation` 输出 **64 字节定长 `r || s`**（严禁 ASN.1 DER）。
- **无痛配对流程**：
  1. App 启动自动准备 P-256 密钥对，在 `PairingView` 展示并支持一键复制公钥；
  2. 用户跳转 `https://<domain>/dashboard`（经 Cloudflare Access 登录）签发绑定该公钥的 `mt_live_...` API Token；
  3. 回到 App 粘贴 Token，`SessionManager` 并发请求 `GET /api/v1/me` 与 `GET /api/v1/capabilities` 完成首次签名握手后持久化 Token。
- **主动退登**：退出登录时先发送已签名的 `POST /api/v1/auth/logout` 吊销服务端令牌，再销毁本地密钥、清空 Keychain 与本地 SQLite 数据。

### 3.2 请求签名与时钟漂移自愈

每次 `/api/v1/*` 请求均按 `MAIL-SIG-V1` 规范构造 7 行 LF 分隔规范串：

```text
MAIL-SIG-V1
<HTTP 方法大写>
<percentEncodedPath + ?percentEncodedQuery>
<X-Mail-Timestamp (校准后的 Unix 秒)>
<X-Mail-Nonce (18 字节随机数 Base64URL)>
<SHA-256(原始请求体字节) Base64URL>
<SHA-256(rawToken) Base64URL>
```

- **时钟漂移自校准**：当服务端返回 `401` 且 `details.reason == "CLOCK_SKEW"` 时，客户端提取 `details.metadata.server_time` 更新内存 `clockOffsetSeconds`，重新生成 `X-Mail-Nonce` 与 `X-Mail-Timestamp` 重新签名并自动重试一次。
- **会话失效感知**：当收到 `401` 且 `reason` 为 `SESSION_ENDED` 或 `DEVICE_BINDING_REQUIRED` 时，自动清理失效凭据并引导回配对页。

---

## 4. 离线存储与增量同步设计

### 4.1 为什么选用 `GRDB.swift` 而非 SwiftData

邮件客户端存在高频批量增量 upsert、多条件复合视图过滤、跨字段全文检索与后台并发写入需求。`GRDB.swift`（v7.x）编译轻量、无 ObjC 依赖、原生掌控 SQLite WAL 事务与 **FTS5** 虚拟表，可靠性与查询性能明显优于 SwiftData。

### 4.2 本地数据表结构

- **`messages`**：完整镜像 `V1MessageSummaryDTO`（含 `syncSeq`、`threadId`、`direction`、`action`、`category`、`keyInfo` 拆列字段 `verificationCode` / `amount` / `deadline` / `trackingNumber`、`isRead`、`isStarred`、`archivedAt`、`snoozedUntil` 等），建立 `receivedAt`、`threadId`、`action`、`isRead` 复合索引。
- **`messages_fts`**（FTS5 `unicode61`）：索引 `subject`、`fromName`、`fromAddress`、`toAddress`、`summary`、`snippet`、`verificationCode`、`trackingNumber`，支持离线毫秒级前缀搜索（并配合 `LIKE` 兜底中文任意子串匹配）。
- **`body_cache`**：按需缓存净化后的 `html`、`text`、`hasRemoteImages`、`attachmentsJson` 与 `allowRemoteImages` 状态，内置 LRU 上限（默认 300 封自动淘汰最旧记录）。
- **`sync_meta`**：保存 `last_sync_seq` 与 `last_synced_at`。

### 4.3 增量同步与乐观更新

- **增量拉取**：`SyncEngine.syncNow()` 从本地 `last_sync_seq` 出发分页调用 `GET /api/v1/messages/sync?afterSeq=&cursor=&limit=100`，单事务批量写入 `updated` 与删除 `deletedIds` 并推进检查点。
- **墓碑过期兜底**：若服务端返回 `resyncRequired == true`，自动清空本地表并从 `afterSeq = 0` 重建，保证数据最终一致。
- **乐观交互**：已读/未读、旗标、归档、稍后提醒、删除均先立即更新本地数据库与 UI，后台请求服务端 `PATCH` / `DELETE`，若网络或服务端失败则自动回滚原记录并弹出错误 Toast。

---

## 5. 经典无 Liquid Glass 视觉与交互设计

### 5.1 反 Liquid Glass 工程规范

1. **系统级退回**：`Resources/Info.plist` 显式声明 `UIDesignRequiresCompatibility = true`，在 iOS 26 SDK 编译下抑制系统自动注入的悬浮大胶囊和透明折射层。
2. **UIKit 外观加固**：`ClassicChrome.apply()` 在应用启动时将 `UINavigationBarAppearance` 与 `UIToolbarAppearance` 全局配置为 `configureWithOpaqueBackground()` 实色背景 + 清晰发丝分割线。
3. **经典蓝白旗舰哑光设计系统 (`MailTheme`)**：
   - 日间：画布 `#F3F5F9`、卡片/列表 `#FFFFFF`、次级底面 `#EAEFF6`、分割线 `#DCE3EE`、墨黑主字 `#101726`、主强调深钴蓝 `#1B5AE0`；
   - 夜间：画布 `#0A0E16`、卡片/列表 `#121824`、次级底面 `#1B2333`、分割线 `#273247`、主字 `#F1F5FB`、主强调天蓝 `#5CA3FF`；
   - 统一圆角体系（卡片 `12pt` / 控件 `8pt` / 徽章 `6pt` / 紧凑徽章 `5pt`）与低饱和单色瓷白头像；全部底部操作栏采用 `safeAreaInset(edge: .bottom)` + 自定义贴边实色条 + 0.5pt 顶部分割线，复刻经典 iOS 18 Apple Mail 手感。

### 5.2 核心交互亮点

- **AI 速览闭环与全局突出入口**：默认优先进入「AI 速览」页面（支持在设置切换为「焦点收件箱」或「邮箱总览」），同步在邮箱总览顶部置顶 `GlanceHeroCard` 摘要卡、在收件列表顶部内嵌 `GlanceMiniBar`；速览页支持 24 小时 / 3 天 / 7 天窗口切换、摘要跳转胶囊（兼容服务端动态投影后隐藏过时摘要）、`需要跟进` 单封直达与一键标已读、`可略过` 折叠降噪批操作，以及待办完成后通过可操作 Toast 一键将关联未读邮件标为已读。
- **三栏自适应导航**：`NavigationSplitView` 在 iPhone 折叠为经典的「邮箱总览 → AI 速览 / 邮件列表 → 会话详情」Push 栈，在 iPad 原生展开为三栏工作台。
- **验证码零跳转复制**：列表行直接渲染 `KeyInfoBadgesView`，轻点验证码胶囊立即写入剪贴板、触发轻触觉反馈并显示顶部 Toast，无需点进正文。
- **安全 HTML 沙盒渲染**：`SanitizedHTMLWebView` 关闭页面 JavaScript、注入严格 CSP（`default-src 'none'`）、自适应内容高度并随系统浅色/深色主题切换样式；外链统一交由 `SFSafariViewController` 打开；默认遵守服务端防追踪净化策略，当 `hasRemoteImages == true` 时展示「已阻止加载远程追踪图片 · 载入图片」横幅。
- **Draft Dock 与 Undo Send**：撰写页支持一键最小化吸附于底部草稿坞，随时切回其他邮件查阅上下文；点击发送进入 `OutboxQueue` 本地倒计时队列（默认 8 秒，可在设置调整 0/5/8/10 秒），撤回时自动恢复编辑态，真正提交时附带稳定 `Idempotency-Key` 防止弱网重发。

---

## 6. 实战踩坑沉淀与工程硬约定

MVP 真机闭环验证中解决的 4 个关键坑点，已固化为项目长期约定：

1. **严禁在 `project.yml` 中配置 `info: { path: ... }`**
   - *现象*：`xcodegen generate` 遇到 `info:` 块时会用默认空模板覆写磁盘上的 `Resources/Info.plist`，导致 `UILaunchStoryboardName`、`UIDesignRequiresCompatibility`、`UIBackgroundModes` 全部丢失，进而使 App 在新款 iPhone 上退回上下黑边的兼容缩放模式。
   - *约定*：仅保留 `settings.base.INFOPLIST_FILE: Resources/Info.plist`，同时在 CI 打包阶段用 Python `plistlib` 强断言关键键存在，缺失即构建失败。
2. **必须提供标准 `LaunchScreen.storyboard`**
   - *现象*：手写不规范的 `UILaunchScreen` 字典会在最新 iOS 上触发 16:9 兼容缩放黑边。
   - *约定*：保留自适应 `Resources/LaunchScreen.storyboard` 与 `UILaunchStoryboardName = LaunchScreen`，确保任意新款 iPhone / iPad 原生满屏渲染。
3. **CI Runner 选型优先 `macos-26-intel`**
   - *现象*：GitHub Actions 的 `macos-latest` / `macos-26`（arm64）在高峰期常因产能受限排队超 15 分钟被取消。
   - *约定*：默认使用 `macos-26-intel`（预装最新 Xcode 26 / iOS 26 SDK 且队列稳定），并保留 `macos-26` / `macos-15-intel` 手动切换选项。
4. **SideStore (`SideSign`) 归档兼容性与裸 `.ipa` 分发**
   - *现象*：
     1. GitHub Actions Artifact 外层自带 `.zip` 包裹，直接导入 SideStore 会报 `Archive missing valid Payload/*.app/Info.plist`；
     2. 新版 SideStore 底层 `SideSign/Sources/Archiver/Archive.swift` 已从 `minizip` 切换为自研解析器 + `libdeflate`，对 `macOS zip` 默认压缩与扩展属性存在偶发 `Archive appears to be corrupt` 兼容风险，而纯 `STORE`（`method = 0`、零 extra fields）与 `SideSign` 自身写入格式完全一致，可稳定通过。
   - *约定*：通过私有 GitHub Release（`latest`）直接分发裸 `.ipa`（手机浏览器登录 GitHub 后直下免解压、免切 Tailscale）；CI 已通过 [scripts/package_ipa.py](../scripts/package_ipa.py) 固化纯 `STORE`（`method = 0`、零 extra fields）打包与字节级校验流程（参见 [roadmap.md](roadmap.md) 与 [pitfalls.md](pitfalls.md)）。
