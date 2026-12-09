# MailBox 开发与真机交付踩坑记录

本文档沉淀 `MailBox` 从零搭建到真机验证全流程中真实踩过的工程坑，按「现象 → 根因 → 排查方法 → 解决方案 → 长期防回归约定」整理，供后续迭代和 Agent 协作查阅。

---

## 1. XcodeGen `info:` 配置静默覆写 `Resources/Info.plist`（导致上下黑边与配置全丢）

- **现象**
  - Build 1 与 Build 2 装上新款 iPhone 后，界面上下出现巨大黑边，字体与图标整体被放大糊掉（退回旧版兼容缩放模式）。
  - `UIDesignRequiresCompatibility = true` 与后台刷新配置未生效。
- **排查方法**
  - 直接从构建产出的 `.ipa` 解包检查编译后的二进制 plist：
    ```bash
    unzip -p MailBox.ipa Payload/MailBox.app/Info.plist \
      | python3 -c 'import plistlib, pprint, sys; pprint.pprint(plistlib.loads(sys.stdin.buffer.read()))'
    ```
  - 结果发现 `UILaunchStoryboardName`、`UIDesignRequiresCompatibility`、`UIBackgroundModes`、`BGTaskSchedulerPermittedIdentifiers` 全部为 `None`。
- **根因**
  - [project.yml](../project.yml) 中写了：
    ```yaml
    info:
      path: Resources/Info.plist
    ```
  - 在 XcodeGen 中，只要 target 声明了 `info:` 块且未在 `properties:` 中列出全部键值，`xcodegen generate` 就会用默认空模板**直接覆写磁盘上的 `Resources/Info.plist`**。
- **解决方案与防回归约定**
  - 删除 `project.yml` 中的 `info:` 块，仅保留 `settings.base.INFOPLIST_FILE: Resources/Info.plist`。
  - 在 [.github/workflows/build-ipa.yml](../.github/workflows/build-ipa.yml) 打包前增加 Python `plistlib` 硬断言，强制校验 `UILaunchStoryboardName`、`UIDesignRequiresCompatibility`、`BGTaskSchedulerPermittedIdentifiers` 必须存在，缺失直接失败。

---

## 2. 无效的 `UILaunchScreen` 触发 iOS 旧版 16:9 兼容缩放

- **现象**
  - 即使正常编译安装，最新款大屏 iPhone 仍以低分辨率 letterbox（上下黑边）模式运行。
- **根因**
  - 手写 `Info.plist` 时使用了带空字符串的 `<key>UILaunchScreen</key><dict><key>UIColorName</key><string></string></dict>`，而非标准自适应启动屏。iOS 判定缺少有效现代启动屏后会自动降级兼容模式。
- **解决方案与防回归约定**
  - 提供标准自适应 [Resources/LaunchScreen.storyboard](../Resources/LaunchScreen.storyboard)（背景色采用系统 `systemBackgroundColor` 自动适配浅色/深色），在 `Info.plist` 中配置 `UILaunchStoryboardName = LaunchScreen`。
  - **真机提示**：iOS 会激进缓存旧版启动屏尺寸；覆盖安装修复版后如仍见黑边，划掉后台或重启/卸载重装即可清掉启动屏缓存。

---

## 3. 新版 SideStore (`SideSign` + `libdeflate`) 对默认 macOS `zip` 报 `Archive appears to be corrupt`

- **现象**
  - Build 3（2.6 MB）在服务端 `unzip -t` 零错误、Tailnet 下载字节与 SHA-256 逐位一致，但导入真机 SideStore 始终报错：
    `Operation Failed — Archive appears to be corrupt: MailBox.ipa`。
- **根因**
  - 查阅 `SideStore/SideSign` 源码 `Sources/Archiver/Archive.swift`：新版 SideStore 已将底层解压器从 `minizip` 切换为自研 ZIP 解析器 + `libdeflate`，且自身写入归档固定采用纯 `STORE`（`compressionMethod = 0`，零 extra fields）。
  - `macos-26-intel` 上 `zip -qr` 默认生成的 `deflate` + Unix extra fields 归档在真机 `SideSign` 中会触发 `Archive.Error.corruptArchive`；同时从 Safari 分享菜单直接跳转导入也更容易撞上同名旧文件缓存。
- **解决方案与防回归约定**
  - 改用纯 **`ZIP_STORED`（`method = 0`，零 deflate，零 extra fields）** 打包 `.ipa`，显式设置 `Payload/MailBox.app/MailBox` POSIX 权限为 `0o755`、其余常规文件 `0o644`、目录 `0o040755`。实测生成的 `MailBox-v3-store.ipa`（9.5 MB）一次通过 SideStore 安装。
  - 导入时推荐打开 SideStore 点左上角 `+`，直接从「文件」App 选取 `.ipa`。
  - 已通过 [scripts/package_ipa.py](../scripts/package_ipa.py) 将纯 `ZIP_STORED` 打包、POSIX 权限设定、Local File Header 字节级自检及 `Info.plist` 断言固化至 [.github/workflows/build-ipa.yml](../.github/workflows/build-ipa.yml)（配套单测见 [scripts/test_package_ipa.py](../scripts/test_package_ipa.py)）。

---

## 4. GitHub Actions Artifact 外层 `.zip` 套壳导致 `Archive missing valid Payload/*.app/Info.plist`

- **现象**
  - 直接将 GitHub Actions 下载的 `MailBox-unsigned-ipa.zip` 导入 SideStore，报错：
    `The app is in an invalid format: Archive missing valid Payload/*.app/Info.plist`。
- **根因**
  - `actions/upload-artifact` 永远会把上传文件再包一层 `.zip`，顶层是 `MailBox.ipa` 而不是 `Payload/`，SideStore 找不到 `Payload/*.app/Info.plist`。
- **解决方案与防回归约定**
  - CI 构建完成后自动将裸 `MailBox.ipa` 覆盖上传至私有 GitHub Release（`latest` prerelease）。手机浏览器登录 GitHub 后直接下载裸 `.ipa`，无需解压，也省去在 Tailscale 与 `LocalDevVPN` 之间来回切换 VPN。

---

## 5. GitHub Actions Runner 拥堵、Homebrew 源码编译与冷模拟器耗时

- **现象**
  - `macos-latest`（arm64）排队 15 分钟后因 `The job was not acquired by Runner of type hosted even after multiple attempts` 自动失败，GitHub 官方 annotation 明确提示 arm64 runner 容量受限；另一次 `workflow_dispatch` 偶发卡死在 `queued` 状态近 6 小时且 `jobs` 为空。
  - 自 2026 年 9 月起 Homebrew 停止为 Intel macOS (`x86_64`) 提供预编译 bottle，`xcodegen` 等更新后 `brew install xcodegen` 会退化为本机 `swift build --configuration release` 从头编译，耗时超过 7 分钟。
  - 环境探针中的 `xcrun simctl list` 在冷机上会触发 `CoreSimulatorService` 挂载多套运行时，偶发额外拖慢 2–3 分钟。
  - `MailBoxTests` 原配置以 `MailBox.app` 作为 `TEST_HOST` 在 iOS Simulator 中运行，虽然单测本身仅跑 ~0.5 秒，但 Intel 节点冷启动 iOS Simulator 常耗时 ~7.5 分钟。
- **解决方案与防回归约定**
  - CI 默认继续使用 **`macos-26-intel`**（队列通常秒接单），并保留 `macos-26` / `macos-15-intel` 作为手动备选；若新触发的 run 超过 3–5 分钟仍未生成 job（`jobs: []`），直接重新触发一次。
  - **预编译 XcodeGen**：工作流改用 `curl` 直接下载固定版本 GitHub Release 的 universal `xcodegen.zip`（含 `x86_64`/`arm64` 双切片与 `share/xcodegen/SettingPresets`），配合 `shasum -a 256` 硬校验与 `actions/cache@v6` 缓存，耗时从 7+ 分钟降至数秒。
  - **移除无效 `simctl` 探针**：构建和无宿主单测不再需要列举模拟器，直接删除环境信息步骤中的 `xcrun simctl list`（仅保留显式 `capture_screenshots=true` 截图步骤按需操作模拟器）。
  - **无宿主 macOS 单测（`MailBoxCoreTests`）**：[ComposeModel.swift](../Sources/Core/Models/ComposeModel.swift) 已下沉至 `Sources/Core/`，在 [project.yml](../project.yml) 中新增无宿主的 macOS unit-test target `MailBoxCoreTests`（排除 `BackgroundSync.swift`，保留 `MailBox.app` 单主 Target 不变以兼容 SideStore），并使用 ad-hoc 签名 `CODE_SIGN_IDENTITY="-"` 兼容 Intel 与 Apple Silicon。日常 `run_tests=false` 可跳过测试直出包，开启 `run_tests=true` 时直接原生跑 `MailBoxCoreTests`，彻底免除 iOS Simulator 冷启动。

---

## 6. SideStore 免费自签环境限制（单 VPN 互斥 / Bundle ID 重写 / 3 槽位）

- **约束与坑点**
  1. **单 VPN 互斥**：iOS 同时只能开一个 VPN 隧道，开启 `LocalDevVPN` 装包/续签时 Tailscale 会断开，导致无法边开 `LocalDevVPN` 边从 Tailnet 拉取 `.ipa`。
  2. **Bundle ID 自动改写**：免费账号自签时 SideStore 会给 `PRODUCT_BUNDLE_IDENTIFIER` 追加 TeamID 后缀。若硬编码 Keychain `accessGroup` 或引入强校验 `msauth.<CFBundleIdentifier>` 的第三方 SDK（如 MSAL），运行时会直接报错。
  3. **3 槽位上限**：SideStore 自身占 1 个槽位，留给自研 App（含 Extension）仅剩 2 个。
- **防回归约定**
  - 保持单主 Target，一期不建 Widget / Extension；
  - Keychain 不硬编码 `accessGroup`；
  - 交付优先走私有 GitHub Release 裸 `.ipa`，绕开 Tailscale 与 `LocalDevVPN` 互斥；
  - 未来如接入 OAuth（Gmail / Outlook），坚持纯 Swift `ASWebAuthenticationSession` + PKCE + 固定 Custom URL Scheme，不引入 MSAL。

---

## 7. 无本地 Xcode 环境下的 Swift / XcodeGen 编译坑

- **`@Observable` 与 `@State` 投影**：`@State private var app = AppContainer()` 不能直接写 `$app.activeCompose` 生成 `Binding`，必须改用 `@Bindable` 或显式 `Binding(get:set:)`。
- **XcodeGen iOS 单测配置**：
  - iOS 目标的 `TEST_HOST` 必须写 `$(BUILT_PRODUCTS_DIR)/MailBox.app/MailBox`（不要套用 macOS 路径变量 `$(BUNDLE_EXECUTABLE_FOLDER_PATH)`）；
  - 必须在 `project.yml` 中显式声明 `schemes:` 并将 `MailBoxTests` 加入 `test.targets`，否则 `xcodebuild test -scheme MailBox` 找不到测试 target。
- **`GRDB.swift` 动态参数构造**：动态拼接 SQL 参数时优先使用 `var arguments = StatementArguments()` + `arguments += [...]`，避免 `[DatabaseValueConvertible]` existential 数组在不同 Swift / GRDB 7 小版本下的重载歧义。
- **`XCTAssertEqual` 与 `Substring`**：`String.split(separator:)` 返回 `[Substring]`，与 `String` 直接比较会报 `conflicting arguments to generic parameter 'T'`，需先 `.map(String.init)`。
