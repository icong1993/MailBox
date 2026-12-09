# Repository Instructions

`MailBox` 是面向 `cloudflare-mail-assistant`（`/api/v1/*` + `MAIL-SIG-V1`）的原生 SwiftUI iOS 客户端。

## 必读文档

- `docs/architecture.md`：系统架构、安全签名、本地存储、视觉规范与真机踩坑沉淀。
- `docs/roadmap.md`：MVP 验收基线与后续迭代路线图。
- `docs/pitfalls.md`：XcodeGen、LaunchScreen、SideStore (`SideSign`)、CI runner 与 Swift 编译踩坑记录（修改构建或工程配置前必看）。
- `../cloudflare-mail-assistant/docs/request-signing.md` 与 `../cloudflare-mail-assistant/src/api/`：服务端 `/api/v1/*` 契约事实来源（仅只读对照，禁止修改上游后端仓库）。

## 硬性约束

1. **视觉风格（严禁 Liquid Glass）**
   - 保持 `Resources/Info.plist` 中 `UIDesignRequiresCompatibility = true` 与 `UILaunchStoryboardName = LaunchScreen`（配合 `Resources/LaunchScreen.storyboard` 保证新款 iPhone 原生满屏无黑边）。
   - 沿用 `Sources/UI/Theme/MailTheme.swift` 与 `ClassicChrome.swift` 的哑光实色设计系统和自定义贴边底栏；禁止使用 `.glassEffect()` 或透明悬浮大胶囊。
2. **XcodeGen 与工程管理**
   - 工程由 `project.yml` 声明并在 CI 动态生成，仓库不提交 `.xcodeproj` / `.xcworkspace`。
   - **严禁**在 `project.yml` 中添加 `info:` 块（XcodeGen 会用空模板覆写 `Resources/Info.plist`）；只能通过 `settings.base.INFOPLIST_FILE: Resources/Info.plist` 引用手工维护的 plist。
3. **SideStore 免费自签边界**
   - 保持单主 Target，**不要**新增 Widget / Notification Service / Share Extension（避免消耗免费账号 3 槽位限额）。
   - Keychain 存取不得硬编码 `accessGroup`（SideStore 自签会给 Bundle ID 追加 TeamID 后缀）。
   - 不引入依赖 Apple Developer 付费 Entitlement 的能力（APNs、iCloud/CloudKit、Associated Domains 等）。
4. **安全与协议契约**
   - 所有 `/api/v1/*` 请求必须走 `MAIL-SIG-V1`（65 字节非压缩 `x963Representation` 公钥、64 字节定长 `rawRepresentation` 签名，严禁 DER），并保留 `CLOCK_SKEW` 自动时钟校准与 `Idempotency-Key` 发信防重。
   - 严禁向仓库写入 API Token、私钥、Apple ID、个人邮箱或私有凭据。
5. **云端 CI 与产物交付**
   - `.github/workflows/build-ipa.yml` 采用无签名构建，不托管任何 Apple 证书或密码；默认使用 `macos-26-intel`（避开 arm64 队列拥堵），默认 `workflow_dispatch` 按需触发以节省私有仓库 macOS runner 额度。
   - 严格控制第三方 SwiftPM 依赖体积（当前核心仅 `GRDB.swift`）。
   - 打包步骤必须保留 `Info.plist` 关键字段断言；对外（私有）分发给 SideStore 时优先产出裸 `.ipa` 至私有 Release，且兼容新版 SideStore (`SideSign`) 优先使用纯 `STORE`（`method = 0`、零 extra fields）归档。

## 代码与验证约定

- 保持 `Sources/Core/`（模型、加密、网络、GRDB 存储、同步服务）与 `Sources/UI/`（SwiftUI 视图）分层清晰。
- 对 `@Observable` 状态生成 SwiftUI `Binding` 时使用 `@Bindable` 或显式 `Binding(get:set:)`，不要对 `@State` 实例直接使用 `$state.prop`。
- 涉及签名、DTO 编解码、SQLite 迁移或 FTS5 检索的改动，同步补充 `Tests/MailBoxTests.swift` 并在 CI 中开启 `run_tests=true` 验证。
