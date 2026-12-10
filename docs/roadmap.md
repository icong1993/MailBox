# MailBox 下一步演进规划与路线图

## 1. 当前基线：MVP (v1.0) 已完成并真机验收

截至当前版本，已完成从 Linux 编写 SwiftUI → GitHub Actions 云端无签名构建 → SideStore 真机自签安装 → 绑定个人 Cloudflare 邮件助手并收发阅读的完整闭环：

- [x] `MAIL-SIG-V1` 硬件级请求签名、设备配对向导与主动吊销登出
- [x] `GRDB.swift`（SQLite WAL + FTS5 全文搜索）与 `/api/v1/messages/sync` 增量同步
- [x] 无 Liquid Glass 经典哑光设计系统 + `LaunchScreen.storyboard` 真机满屏适配
- [x] 智能邮箱总览、转发来源渠道识别（Gmail / Outlook / 域名直收）、分类筛选条与未读筛选
- [x] 高密度列表、列表页验证码一键复制、左/右滑手势、长按菜单与多选批量操作
- [x] 会话折叠详情、AI 情报卡、AI 分类纠错建规则、净化 `WKWebView`、QuickLook 附件与 `.eml` 导出
- [x] Compose 撰写页、Draft Dock 最小化草稿坞、附件上传、AI 起草回复/润色与撤销发送
- [x] 每日早报待汇总视图、移动端发件人规则管理、`BGAppRefreshTask` 与本地通知基础框架

---

## 2. 短期计划：v1.1 — 工程稳固与日常体验精磨（已完成）

目标：把每天高频使用的阅读、检索、归类与更新构建链路打磨到“可长期主力使用”。

### 2.1 构建与交付链路固化（P0）
- [x] **CI 原生纯 STORE IPA 打包**：新增 [scripts/package_ipa.py](../scripts/package_ipa.py)（及单测 [scripts/test_package_ipa.py](../scripts/test_package_ipa.py)），并在 [.github/workflows/build-ipa.yml](../.github/workflows/build-ipa.yml) 中以纯 `ZIP_STORED`（`method = 0`、零 extra fields、精确保留主程序 `0o755` 权限）替换 `zip -qr`；构建后立即执行字节级 Local File Header + Central Directory + `Info.plist` 双重校验，按短 Commit Hash（`MailBox-<shortsha>.ipa`）或 Tag（`MailBox-<tag>.ipa`）命名产出并自动清理 `latest` Release 中的旧包。
- [x] **升级 GitHub Actions 依赖版本**：将工作流中 `actions/checkout`（`v7`）、`actions/cache`（`v6`）、`actions/upload-artifact`（`v7`）全部升级至原生支持 Node 24 的最新版本，消除 CI 弃用警告。
- [x] **可选真机/模拟器 UI 截图验收 Job**：工作流增加手动开关 `capture_screenshots`（默认 `false`），配合仅 `#if DEBUG` 编译的演示夹具（[ScreenshotFixture.swift](../Sources/UI/App/ScreenshotFixture.swift)）在 iOS 模拟器上自动采集 `pairing` / `mailboxes` / `list` / `detail` 亮暗双色 8 张 PNG 截图并作为 Artifact 输出，Release 产物零代码侵入。

### 2.2 阅读与列表高频细节优化（P0）
- [x] **邮件详情暗黑模式与宽表排版适配**：针对带固定白色背景或内联深色字体的商业 HTML 邮件，在 [SanitizedHTMLWebView.swift](../Sources/UI/Components/SanitizedHTMLWebView.swift) 支持单封切换「浅色纸面 / 跟随深色」，并对超宽表格支持等比缩屏与「原始比例（可横滑）」切换及首次进入零高度跳动渲染。
- [x] **长发件人地址与主题排版优化**：新增 `SenderDisplayFormatter` 在无 `fromName` 时智能提炼发件名并在详情页自动去除重复邮箱副标题；列表长按菜单支持「查看该发件人全部邮件」。
- [x] **通知点击深链直达**：补全 [BackgroundSyncManager](../Sources/Core/Services/BackgroundSync.swift) 本地通知点击路由，点开通知直达对应邮件详情页；通知快捷动作补充「标为已读」「归档」。
- [x] **离线写操作队列持久化**：新增本地 `pending_mutations` 表与 `NWPathMonitor` 自动回放，弱网/离线时执行已读/星标/归档/稍后提醒/删除先落库排队，恢复网络或下次同步前自动顺序回放。
- [x] **撰写多发件身份与 Draft Dock 持久化**：基于 `/api/v1/identities` 支持切换发件人别名，最小化或交互下滑关闭自动将草稿持久化防丢。

### 2.3 CF 助手管理能力补全（P1）
- [x] **移动端规则历史试跑**：对接 `POST /api/v1/rules/test`（[RuleTestSheet.swift](../Sources/UI/Settings/RuleTestSheet.swift) + [RulesManagerView.swift](../Sources/UI/Settings/RulesManagerView.swift)），支持用未保存的规则草稿与 AI 提示词选取本地保留 `.eml` 原文的入站邮件实时试跑，对比新旧处理动作、分类、把握度、耗时与判断步骤。
- [x] **服务端偏好设置页**：对接 `GET / PUT /api/v1/settings`（[ServerSettingsView.swift](../Sources/UI/Settings/ServerSettingsView.swift)），支持在手机端查看/调整分类模式、即时转发格式、发件人显示名、摘要保留天数、Telegram 同步推送开关、进阶模型与 AI Gateway 参数及只读部署绑定信息。
- [x] **发信受限友好提示**：当后端因未开通 Workers Paid 返回 `402 PLAN_RESTRICTED` 或能力关闭时，在撰写页展示清晰说明并保留草稿一键保存。

---

## 3. 中期计划：v1.2 — 重要邮件秒级时效闭环（CF 助手私有版 + Bark + MailBox）

### 定位与技术选型说明
- **核心场景**：聚焦“多账号收信消费、几乎不发信、强在意重要邮件时效与隐私安全”的日常诉求，基于私有后端仓库（`cloudflare-mail-assistant-private`）与 `MailBox` 客户端端云协同落地。
- **推送选型**：采用 **Bark 官方服务（`https://api.day.app`）+ AES-256-CBC 端到端加密（`ciphertext` + 随机 `iv`）**。在免费自签无 APNs 权限的约束下，合法借力 Bark 的正式 APNs 与 `timeSensitive` 权限实现重要邮件穿透专注模式的秒级触达，同时保证推送明文对 Bark 服务器与 Apple APNs 全程不可见；继续保留 Telegram 作为跨端留档与冗余通知通道。
- **明确不纳入 v1.2**：稍后提醒（Snooze）本地闹钟、`deadline` 写入日历/提醒事项、撰写/发信增强项（签名模板、文档扫描、iPad 快捷键），以及端云安全深度加固与多账号纯收信 UI 重塑（移入 v1.3 备选）。

### 3.1 Phase 1：Bark 加密秒级推送 + 一键直达 MailBox + 消除推送盲区（P0，已完成）

#### CF 助手私有仓库（`cloudflare-mail-assistant-private`）
- [x] **新增 `BarkChannel` 加密推送通道**：在 `src/notify/factory.ts` 的 `createChannels()` 接入 Bark 通道，支持 `BARK_SERVER_URL`（默认 `https://api.day.app`）、`BARK_DEVICE_KEY` 与 `BARK_ENCRYPT_KEY`（均作为 Wrangler Secret 管理）；Worker 内基于原生 Web Crypto `AES-256-CBC` + 每条消息随机生成 16 字节 IV 输出 `ciphertext`（零第三方依赖）。
- [x] **分级推送模板与来源透出**：
  - 验证码：`level=timeSensitive`、`group=MailBox-验证码`、`copy=<otp>`、`ttl=600`（10 分钟后自动从通知中心和历史记录销毁）、`url=mailbox://message/<id>`；
  - 高重要 / 兜底告警 / 白名单疑似冒充：`level=timeSensitive`、`group=MailBox-重要`、`url=mailbox://message/<id>`；
  - 普通焦点：根据 `barkQuiet` 切换 `passive` 或 `active`；
  - `subtitle` 直接展示「发件人 · 来源账号」（如识别为 `Gmail` / `Outlook` 转发或域名直收），不展开推送即可辨别来源。
- [x] **设置模型与测试推送接口**：在 `src/policy/schema.ts` 的 `Settings` 新增 `barkSummaries`、`barkDigests`、`barkQuiet`、`barkAutoCopyOtp`（默认关闭，避免静默覆写剪贴板），并提供 Bark 测试推送接口用于端到端验证加解密与跳转。
- [x] **消除 `handle-email.ts` 推送盲区**：当 `classification == null`（Workers AI 超时/故障、MIME 解析失败、超大邮件走兜底转发）或 `allowlistSpoofSuspected == true`（命中信任规则但 DMARC/ARC 校验未通过）时，不再跳过 `broadcast()`，强制推送高优提醒。
- [x] **适配私有仓本地部署脚本**：更新 `deploy.local.ts`，默认从 `private-origin` 部署，并与同步上游 `origin` 解耦。

#### MailBox iOS 客户端
- [x] **注册 `mailbox://` URL Scheme 并打通深链直达**：在 [Resources/Info.plist](../Resources/Info.plist) 注册 `CFBundleURLTypes`（`mailbox`），并在 [.github/workflows/build-ipa.yml](../.github/workflows/build-ipa.yml) 的打包校验脚本补充对应断言；在 [MailBoxApp.swift](../Sources/UI/App/MailBoxApp.swift) 通过 `.onOpenURL` 解析 `mailbox://message/<id>` 写入 `pendingDeepLinkMessageId`，无缝复用 [RootView.swift](../Sources/UI/App/RootView.swift) 中的 `openDeepLinkedMessage` 秒开对应邮件详情（本地尚未同步时自动在线拉取）。
- [x] **服务端偏好页接入 Bark 控制**：在 [ServerSettingsView.swift](../Sources/UI/Settings/ServerSettingsView.swift) 新增 Bark 推送分区，支持配置摘要/日报/静音/自动复制验证码开关及一键测试推送。

### 3.2 Phase 2：验证码与高优邮件前台快车道（P0）
- [x] **列表页时效视觉分层**：在 [MessageRowView.swift](../Sources/UI/MessageList/MessageRowView.swift) 对未读急件显示左缘 3pt 细竖条（10 分钟内新鲜验证码蓝色、高重要邮件橙红色；已读或过期后自动撤条），并在 [KeyInfoBadges.swift](../Sources/UI/Components/KeyInfoBadges.swift) 与列表行内高亮实色新鲜验证码胶囊（附相对时间）及「高重要」徽章，打开焦点收件箱一眼锁定急件。
- [x] **验证码复制后自动流转**（默认自动标为已读）：在 [SettingsView.swift](../Sources/UI/Settings/SettingsView.swift) 支持切换「复制验证码后」动作（`仅复制` / `自动标为已读` / `自动归档`），在列表与详情页复制验证码后自动复用离线队列完成状态流转；「等验证码快刷」前台轮询本轮暂缓。

### 3.3 Phase 3：降噪去重、快捷指令与防断档保障（P1）

#### CF 助手私有仓库
- [x] **新增 `notify_only` 投递模式**：在 `immediateDelivery` 增加 `notify_only`——正常识别的焦点邮件与每日早报仅存入 D1/R2 并秒推 Bark / Telegram，不再向备用邮箱发邮件（解析失败、AI 异常、超限或入库失败等异常兜底仍保留原邮件转发，确保不丢信；同步适配 Web 看板与 [ServerSettingsView.swift](../Sources/UI/Settings/ServerSettingsView.swift)）。
- [x] **已读 / 归档 / 删除联动撤回 Bark 通知**：在 `/api/v1/messages/*`（含 Web 看板代理路由）的 `PATCH`（已读/归档）、`DELETE` 与 `batch`（`mark_read` / `archive` / `delete`）时异步发送明文顶层 `{ id, delete: "1" }`，按 `barkSummaries` 开关与近 7 天焦点/规则告警范围自动清理手机通知中心已处理提醒。
- [ ] **服务端统一来源别名标签映射**（本轮暂缓）：在服务端配置中维护转发别名到来源标签（如 `Gmail` / `Outlook`）的映射，Bark 与 Telegram 推送直接复用，避免多端重复维护。

#### MailBox iOS 客户端
- [ ] **本地 VIP 关注 + 规则联动**（本轮暂缓）：支持将重要发件人或域名加入 VIP，提供独立「VIP 收件箱」及一键同步为 CF 助手「信任直达」规则（确保必推 Bark）；后台刷新本地通知支持「仅提醒 VIP / 验证码 / 高重要」。
- [ ] **iOS 快捷指令（`AppIntents`）**（本轮暂缓）：在主 Target 原生内置（不新增 Extension、不占 SideStore 3 槽位限额），提供「获取并复制最新验证码」「立即同步高重要未读」指令，可绑定操作按钮、背面轻点或定时自动化。
- [ ] **SideStore 7 天续签倒计时提醒**（本轮暂缓）：记录最近安装/续签时间，在第 5、6 天发送本地通知提醒续签，防止证书过期导致无法打开 App 造成收信断档。

---

## 4. 后续备选：v1.3 — 端云安全深化与收信体验精修（待定）

以下能力为后续演进备选池，明确不在 v1.2 实施范围内，待 v1.2 时效闭环稳定运行后再按需排期：

- **端云安全深化**：
  - 安全外链守护（Link Safety Guard）：拦截外链点击，检测明文 HTTP、IP 直连、Punycode（`xn--`）、短链、锚文本域名与真实 `href` 不一致及跨域跳转；默认剥离常见追踪参数，提供全文链接审计面板，高危/隔离邮件默认锁定外链并支持纯文本安全阅读。
  - 发件人全量鉴权与钓鱼横幅：在列表与详情页充分展示 `SPF / DKIM / DMARC / ARC / replyTo` 校验结果，针对钓鱼、显示名伪装及异域 `Reply-To` 展示顶部高危横幅。
  - 本机防窥与凭据最小化：Face ID / Touch ID 应用锁与切后台模糊遮罩、验证码剪贴板 2 分钟过期及 `localOnly` 防跨设备同步、高危附件警示与临时文件自动清理、Token 最小权限审计（提示收信专用去 `mail:send` 权限）与多设备令牌管理。
  - CF 助手安全信号补充：`allowlistSpoofSuspected` 落库与接口透出、修复 `HELO` SPF pass 掩盖 `MAIL FROM` SPF fail 的解析高估问题、可选部署级禁用出站发信开关。
- **多账号纯收信体验精修**：
  - 收信专注模式：默认折叠草稿箱/已发送/常驻写信按钮，将详情底栏重排为高频收信消费动作（删除、归档、标旗、纠错、上下封切换），并支持自定义列表左右滑手势。
  - 可扩展多来源别名与转发健康度：突破固定 3 来源限制，支持自定义多来源标签、实时未读数与最近收信时间（快速发现某邮箱转发断流）。
  - 手机端全量分流管理与隔离巡检：在 [RulesManagerView.swift](../Sources/UI/Settings/RulesManagerView.swift) 补齐 9 大分类完整动作与复核开关配置，并新增按拦截原因分组的近 7 天隔离区快速巡检。

---

## 5. 远期规划：v2.0 — 多邮箱统一与架构演进（按需触发）

以下方向不在当前 MVP 范围内，仅当实际需求明确超出“CF 旁路助手”边界时启动：

### 5.1 原生多账号协议抽象（Gmail + Outlook）
当需要直接在 MailBox 中**回写原邮箱已读/归档/文件夹状态**、**检索历史老邮件**或**直接以 Gmail/Outlook 身份对外自由发信**时：
1. 在 `Sources/Core/Providers/` 抽离统一 `MailProvider` 协议，将现有 `CloudflareMailClient` 封装为首个 Provider；
2. 采用纯 Swift `ASWebAuthenticationSession` + OAuth 2.0 PKCE（零 GoogleSignIn / MSAL ObjC SDK，免疫 SideStore Bundle ID 重写）：
   - **Gmail Provider**：对接 Gmail REST API v1（`historyId` 增量同步），Google Cloud OAuth Consent Screen 切 `In Production`（不提交公开审核）规避 Testing 模式 7 天过期；
   - **Outlook Provider**：对接 Microsoft Graph API v1.0（Delta Query），Entra ID 注册应用配置固定 Custom URL Scheme；
3. 落地 **Cross-Account 旁路去重与 AI 情报融合引擎**：将原本存储在 `messages` 中的 AI 字段拆分为独立 `ai_enrichments` 表，按 `Message-ID`（优先）与「转发别名 + 发件人 + 主题 + 时间窗」软指纹，把 CF 助手的 AI 分类/摘要/验证码直接叠加到 Gmail/Outlook 原邮件上，并在「所有收件箱」自动折叠旁路副本。

### 5.2 付费 Apple Developer 账号升级路径
若未来决定开通 Apple Developer 付费会员（$99/年），现有原生 SwiftUI 架构可零改写平滑解锁以下能力：
- **真 APNs 远程推送**：对接后端已预留的 `/api/v1/devices` 注册表，实现秒级原生弹窗推送与角标实时同步；
- **系统级扩展**：新增桌面/锁屏 Widget（焦点未读数与最近验证码）与 Share Extension；
- **免 7 天续签分发**：切换为 TestFlight 或 Tailnet Ad-Hoc OTA（1 年有效），不再受 SideStore 3 槽位与 7 天刷新限制。

### 5.3 开发效率升级路径
当进入高频 UI 精调阶段、云端单次构建耗时成为瓶颈时，可评估接入本地或远程 macOS 机器执行增量 `xcodebuild`，实现秒级编译与模拟器实时调试。
