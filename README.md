# MailBox (iOS)

面向 `cloudflare-mail-assistant`（`/api/v1/*` + `MAIL-SIG-V1`）的原生 SwiftUI iOS 邮件客户端。  
对标经典 iOS 18 原生 Mail 的高对比、利落排版与顺手手势，明确回避 Liquid Glass 视觉风格，结合 Cloudflare Workers AI 的摘要、验证码提炼、分类纠错与 AI 写作能力，提供离线优先的移动端收发体验。

## 文档导航

- [产品使用指南](docs/user-guide.md)：面向使用者的全功能手册，从产品设计视角解析三通道降噪、设备签名配对、列表高效操作、安全 HTML 阅读、AI 写作与草稿坞、规则反馈闭环及常见使用疑问。
- [方案设计与架构文档](docs/architecture.md)：设计约束、总体架构、`MAIL-SIG-V1` 安全签名、GRDB + FTS5 离线同步、经典无 Liquid Glass UI 规范，以及真机构建与 SideStore 踩坑沉淀。
- [下一步演进规划与路线图](docs/roadmap.md)：MVP 验收基线、v1.1 体验与 CI 稳固、v1.2 效率特性，以及 v2.0 多邮箱统一（Gmail / Outlook + 旁路 AI 融合）预留演进路径。
- [开发与真机交付踩坑记录](docs/pitfalls.md)：按「现象 → 根因 → 排查 → 解决」记录 XcodeGen、LaunchScreen、SideStore (`SideSign`)、GitHub Actions macOS runner 与 Swift 编译踩坑。

## MVP 已验证能力

- **零改后端直连 CF 邮件助手**：完整对接 `/api/v1/*`，支持 `MAIL-SIG-V1`（优先 `SecureEnclave.P256`，降级 Keychain `P256`）设备公钥绑定、±300s 时钟漂移自动校正与主动吊销登出。
- **经典哑光无 Liquid Glass 界面**：配置 `UIDesignRequiresCompatibility = true` + 标准自适应 `LaunchScreen.storyboard` + 实色哑光导航栏与自定义底栏，在 iOS 26 真机下满屏原生分辨率运行。
- **离线优先与毫秒级检索**：`GRDB.swift`（SQLite WAL + FTS5 全文检索）+ `/api/v1/messages/sync` 增量同步（支持 `resyncRequired` 自动重建）与净化正文 LRU 缓存。
- **经典 Apple Mail 交互 + AI 增强**：
  - 邮箱总览：焦点收件箱、验证码与待办、待发早报队列、旗标、稍后提醒、草稿箱、已发送、归档、静默隔离，以及按转发别名自动识别的来源分组（`Gmail 转发` / `Outlook 转发` / `163 邮箱转发` / `个人域名直收`）。
  - 邮件列表：顶部分类筛选条、FTS5 搜索、仅未读筛选、**列表页验证码一键复制**、左右滑手势（已读/旗标/归档/删除）、长按菜单与多选批量操作。
  - 会话详情：折叠/展开会话流、可折叠 AI 情报卡（摘要/置信度/DMARC 盾牌/关键信息/一键纠错并建规则）、沙盒 `WKWebView` 净化正文（默认拦截远程图片，支持按需载入）、系统 QuickLook 附件预览与 `.eml` 导出。
  - 撰写与 AI 写作：下拉最小化草稿坞（Draft Dock）、相册/文件附件上传、AI 一键起草回复与多语气润色、可配置延迟的撤销发送（Undo Send）与 `Idempotency-Key` 幂等发信。
  - 移动端规则与后台刷新：发件人规则/AI 提示词同步编辑、`BGAppRefreshTask` 后台拉取与验证码快捷复制本地通知。

## 构建与交付流程

本项目面向 Linux 开发机 + 无 Apple Developer 付费账号场景，使用声明式 [project.yml](project.yml)（XcodeGen）+ GitHub Actions 云端无签名构建 + SideStore 真机自签安装：

1. 触发 GitHub Actions 工作流 [.github/workflows/build-ipa.yml](.github/workflows/build-ipa.yml)（默认 `macos-26-intel`，使用 Xcode 26 / iOS 26 SDK 编译；可选开启 `run_tests` 或 `capture_screenshots` 输出亮/暗双色模拟器 UI 截图）。
2. 工作流通过 [scripts/package_ipa.py](scripts/package_ipa.py) 校验 `Info.plist` 关键配置（`UILaunchStoryboardName`、`UIDesignRequiresCompatibility`、`BGTaskSchedulerPermittedIdentifiers`）并生成纯 `ZIP_STORED`（`method=0`、零 extra fields）兼容 SideStore 的 `MailBox-<shortsha>.ipa`（Tag 触发为 `MailBox-<tag>.ipa`），自动发布至私有 Release（`latest` 仅保留当次最新包并清理旧资产）。
3. 手机浏览器登录 GitHub 后直接从私有 Release 下载裸 `.ipa`（无需解压、无需切换 Tailscale），打开 SideStore 点左上角 `+` 从「文件」App 导入安装。

## 目录结构

```text
MailBox/
├── project.yml                         # XcodeGen 声明式工程配置
├── .github/workflows/build-ipa.yml     # 云端无签名构建、单测、截图验收与私有 Release 发布
├── scripts/
│   ├── package_ipa.py                  # 纯 ZIP_STORED IPA 打包与字节级/Info.plist 自检脚本
│   └── test_package_ipa.py             # 打包与自检脚本单元测试
├── Resources/
│   ├── Info.plist                      # 手工维护（禁止 XcodeGen 覆写）
│   ├── LaunchScreen.storyboard         # 自适应全屏启动屏
│   └── Assets.xcassets/                # AccentColor 与 Light/Dark AppIcon
├── Sources/
│   ├── Core/                           # Models / Security / Network / Storage / Services
│   └── UI/                             # Theme / Components / Onboarding / Mailboxes / MessageList / ThreadDetail / Compose / Digest / Settings / App
├── Tests/                              # MAIL-SIG-V1、Base64URL、GRDB FTS5 与来源识别单测
└── docs/                               # 产品使用指南、架构设计与路线图文档
```
