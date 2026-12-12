import SwiftUI

struct ServerSettingsView: View {
    @Environment(AppContainer.self) private var app

    @State private var response: ServerSettingsResponse?
    @State private var draft: ServerSettingsData?
    @State private var retentionText: String = ""
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isConflictError = false
    @State private var showAdvancedAI = false
    @State private var showRestoreDefaultsConfirm = false
    @State private var barkStatus: BarkStatusResponse?
    @State private var isTestingBark = false
    @State private var barkTestMessage: String?
    @State private var barkTestIsError = false

    private var retentionValidationError: String? {
        let trimmed = retentionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed), (1...3650).contains(parsed) else {
            return "数据库摘要保留天数需为 1–3650 之间的整数"
        }
        return nil
    }

    private var validationErrors: [String] {
        guard let draft else { return [] }
        var errors = draft.normalized().validationErrors()
        if let retErr = retentionValidationError {
            errors.removeAll { $0.contains("保留天数") }
            errors.append(retErr)
        }
        return errors
    }

    private var hasUnsavedChanges: Bool {
        guard let draft, let original = response?.data else { return false }
        return draft.normalized() != original.normalized()
    }

    var body: some View {
        Form {
            if response?.invalid == true {
                Section {
                    Label("服务端已保存的设置格式无效，当前已回退默认值，重新保存即可修复。", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(MailTheme.warnFg)
                }
                .listRowBackground(MailTheme.surface)
            }

            if let errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(MailTheme.dangerRed)
                        if isConflictError {
                            Button("载入最新配置") {
                                Task { await load() }
                            }
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(MailTheme.accent)
                        }
                    }
                }
                .listRowBackground(MailTheme.surface)
            }

            if let current = draft {
                if !validationErrors.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(validationErrors, id: \.self) { err in
                                Text("• \(err)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(MailTheme.dangerRed)
                            }
                        }
                    }
                    .listRowBackground(MailTheme.surface)
                }

                Section {
                    Picker("分类模式", selection: enumBinding(\.classifierMode, fallback: .tiered)) {
                        ForEach(ClassifierMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    Text(current.classifierMode.subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.secondaryInk)

                    DisclosureGroup("模型与 AI Gateway 进阶参数", isExpanded: $showAdvancedAI) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("复核大模型 ID")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MailTheme.secondaryInk)
                            TextField("@cf/meta/llama-3.3-70b-instruct-fp8-fast", text: stringBinding(\.llmModel))
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.vertical, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("快速提取模型 ID")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MailTheme.secondaryInk)
                            TextField("@cf/cloudflare/clairic", text: stringBinding(\.clairicModel))
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.vertical, 2)

                        Stepper(
                            value: intBinding(\.maxBodyChars, fallback: 6000, min: 500, max: 50_000),
                            in: 500...50_000,
                            step: 500
                        ) {
                            HStack {
                                Text("大模型正文上限")
                                Spacer()
                                Text("\(current.maxBodyChars) 字")
                                    .foregroundStyle(MailTheme.secondaryInk)
                                    .monospacedDigit()
                            }
                        }

                        Stepper(
                            value: intBinding(\.clairicMaxBodyChars, fallback: 2500, min: 500, max: 50_000),
                            in: 500...50_000,
                            step: 500
                        ) {
                            HStack {
                                Text("快速模型正文上限")
                                Spacer()
                                Text("\(current.clairicMaxBodyChars) 字")
                                    .foregroundStyle(MailTheme.secondaryInk)
                                    .monospacedDigit()
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cloudflare AI Gateway ID（可选）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MailTheme.secondaryInk)
                            TextField("mail-assistant", text: stringBinding(\.aiGatewayId))
                                .font(.system(size: 13.5, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.vertical, 2)

                        Toggle(
                            "在 AI Gateway 日志中记录提示词与输出",
                            isOn: boolBinding(\.aiGatewayCollectLog)
                        )
                        .disabled(current.aiGatewayId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("AI 分类引擎")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Picker("邮件投递方式", selection: enumBinding(\.immediateDelivery, fallback: .summary)) {
                        ForEach(ImmediateDeliveryMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    Text(current.immediateDelivery.subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.secondaryInk)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("发件人显示名称")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MailTheme.secondaryInk)
                        TextField("邮件助手", text: stringBinding(\.senderName))
                        if let ro = response?.readonly {
                            let previewName = current.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
                            Text("\(previewName.isEmpty ? "…" : previewName) <\(ro.senderAddress)>")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                    }
                    .padding(.vertical, 2)

                    HStack {
                        Text("数据库摘要保留天数")
                        Spacer()
                        TextField("180", text: $retentionText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                            .monospacedDigit()
                            .onChange(of: retentionText) { _, newValue in
                                let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                if let num = Int(clean) {
                                    draft?.retentionDays = num
                                }
                            }
                        Text("天")
                            .foregroundStyle(MailTheme.secondaryInk)
                    }

                    Stepper(
                        value: Binding(
                            get: { min(max(draft?.retentionDays ?? 180, 1), 3650) },
                            set: { newDays in
                                draft?.retentionDays = newDays
                                retentionText = String(newDays)
                            }
                        ),
                        in: 1...3650,
                        step: 1
                    ) {
                        Text("快速微调保留天数")
                            .font(.system(size: 14))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([30, 90, 180, 365], id: \.self) { days in
                                let active = current.retentionDays == days && retentionValidationError == nil
                                Button("\(days) 天") {
                                    draft?.retentionDays = days
                                    retentionText = String(days)
                                }
                                .font(.system(size: 12.5, weight: .medium))
                                .monospacedDigit()
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    active ? MailTheme.ink : MailTheme.subtleSurface,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                        .stroke(active ? Color.clear : MailTheme.divider, lineWidth: 1)
                                )
                                .foregroundStyle(active ? MailTheme.surface : MailTheme.ink)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("邮件投递与数据保留")
                } footer: {
                    Text("非「仅客户端与通知」模式下，超过 10 MB 的原始邮件会自动改为原样转发；R2 原文按存储策略自动清理。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    if let status = barkStatus {
                        HStack {
                            Text("服务状态")
                            Spacer()
                            if status.configured {
                                Text(status.encryptAlgorithm ?? "明文模式")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(MailTheme.successGreen)
                            } else {
                                Text("未配置")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(MailTheme.secondaryInk)
                            }
                        }

                        LabeledContent("Bark 服务地址", value: status.serverUrl)

                        if let issue = status.issue, !issue.isEmpty {
                            Label(issue, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12.5))
                                .foregroundStyle(MailTheme.warnFg)
                        }
                    } else {
                        LabeledContent("服务状态", value: "后端暂不支持或未启用")
                    }

                    Toggle("焦点邮件秒级推送", isOn: boolBinding(\.barkSummaries))
                    Toggle("非紧急通知静默入列表", isOn: boolBinding(\.barkQuiet))
                    Toggle("验证码自动写入剪贴板", isOn: boolBinding(\.barkAutoCopyOtp))

                    if let status = barkStatus, !status.configured && current.barkSummaries {
                        Text("请先在 Worker 配置 BARK_DEVICE_KEY 与 BARK_ENCRYPT_KEY 后再开启推送。")
                            .font(.system(size: 12))
                            .foregroundStyle(MailTheme.warnFg)
                    }

                    Button {
                        Task { await sendBarkTest() }
                    } label: {
                        HStack {
                            if isTestingBark {
                                ProgressView()
                                    .padding(.trailing, 4)
                            }
                            Label(isTestingBark ? "正在发送测试推送…" : "发送测试推送", systemImage: "bell.badge")
                        }
                    }
                    .disabled(isTestingBark || barkStatus?.configured != true)

                    if let barkTestMessage {
                        Text(barkTestMessage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(barkTestIsError ? MailTheme.dangerRed : MailTheme.successGreen)
                    }
                } header: {
                    Text("Bark 秒级推送")
                } footer: {
                    Text("通过 Bark 官方 APNs 实现穿透专注模式的加密秒级触达；点击推送横幅可直达 MailBox 对应邮件。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Toggle("转发邮件时同步推送", isOn: boolBinding(\.telegramSummaries))
                    Toggle("非紧急通知静音投递", isOn: boolBinding(\.telegramQuiet))
                } header: {
                    Text("Telegram 同步推送")
                } footer: {
                    Text("开启静音投递后，普通消息静默送达，含验证码或高重要度来信仍正常响铃提醒；Bot Token 与 Chat ID 请在 Web 看板或 Wrangler 中配置。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Toggle("收到新邮件时自动刷新 AI 速览", isOn: boolBinding(\.glanceEnabled))

                    Stepper(
                        value: Binding(
                            get: { min(max(draft?.glanceWindowHours ?? 24, 1), 168) },
                            set: { draft?.glanceWindowHours = $0 }
                        ),
                        in: 1...168,
                        step: 1
                    ) {
                        HStack {
                            Text("速览回溯窗口")
                            Spacer()
                            Text("\(current.glanceWindowHours) 小时")
                                .foregroundStyle(MailTheme.secondaryInk)
                                .monospacedDigit()
                        }
                    }

                    Stepper(
                        value: Binding(
                            get: { min(max(draft?.glanceMaxMessages ?? 50, 5), 100) },
                            set: { draft?.glanceMaxMessages = $0 }
                        ),
                        in: 5...100,
                        step: 5
                    ) {
                        HStack {
                            Text("单次分析邮件上限")
                            Spacer()
                            Text("\(current.glanceMaxMessages) 封")
                                .foregroundStyle(MailTheme.secondaryInk)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text("AI 速览")
                } footer: {
                    Text("关闭自动刷新后，仍可在「AI 速览」页面手动触发生成或切换窗口；邮件范围限制为最近 1–168 小时、最多 100 封。")
                }
                .listRowBackground(MailTheme.surface)

                if let ro = response?.readonly {
                    Section {
                        LabeledContent("目标收件箱", value: ro.destination)
                        LabeledContent("系统发件地址", value: ro.senderAddress)
                        LabeledContent("显示时区", value: ro.timezone)
                        LabeledContent("可信鉴权后缀", value: ro.trustedAuthservSuffix)
                        LabeledContent(
                            "Access 团队域",
                            value: ro.accessTeamDomain.isEmpty ? "未配置" : ro.accessTeamDomain
                        )
                    } header: {
                        Text("只读部署绑定（wrangler.jsonc）")
                    }
                    .listRowBackground(MailTheme.surface)
                }

                Section {
                    if let meta = response?.meta {
                        LabeledContent("最近更新者", value: meta.updatedBy)
                        LabeledContent("更新时间", value: DateFormatting.fullTimestamp(meta.updatedAt))
                    } else {
                        LabeledContent("配置状态", value: "使用默认配置")
                    }

                    if response?.defaults != nil {
                        Button("载入默认设置草稿") {
                            showRestoreDefaultsConfirm = true
                        }
                        .foregroundStyle(MailTheme.dangerRed)
                    }
                } footer: {
                    if hasUnsavedChanges {
                        Text("当前存在未保存修改，请点击右上角「保存」同步至服务端。")
                    }
                }
                .listRowBackground(MailTheme.surface)
            } else if isLoading {
                ProgressView("加载服务端设置中…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowBackground(MailTheme.canvas)
            }
        }
        .mailFormCanvas()
        .navigationTitle("服务端偏好设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "保存中" : "保存") {
                    Task { await save() }
                }
                .disabled(draft == nil || isSaving || !validationErrors.isEmpty)
            }
        }
        .refreshable {
            await load()
        }
        .task {
            await load()
        }
        .confirmationDialog("将草稿恢复为系统默认设置？（需点击「保存」才会同步至服务端）", isPresented: $showRestoreDefaultsConfirm, titleVisibility: .visible) {
            Button("载入默认草稿", role: .destructive) {
                if let defaults = response?.defaults {
                    draft = defaults
                    retentionText = String(defaults.retentionDays)
                    errorMessage = nil
                    isConflictError = false
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func stringBinding(_ keyPath: WritableKeyPath<ServerSettingsData, String>) -> Binding<String> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? "" },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func boolBinding(_ keyPath: WritableKeyPath<ServerSettingsData, Bool>) -> Binding<Bool> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? false },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func intBinding(
        _ keyPath: WritableKeyPath<ServerSettingsData, Int>,
        fallback: Int,
        min minVal: Int,
        max maxVal: Int
    ) -> Binding<Int> {
        Binding(
            get: { Swift.min(Swift.max(draft?[keyPath: keyPath] ?? fallback, minVal), maxVal) },
            set: { draft?[keyPath: keyPath] = Swift.min(Swift.max($0, minVal), maxVal) }
        )
    }

    private func enumBinding<Value>(
        _ keyPath: WritableKeyPath<ServerSettingsData, Value>,
        fallback: Value
    ) -> Binding<Value> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? fallback },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        isConflictError = false
        barkTestMessage = nil
        defer { isLoading = false }
        do {
            async let settingsReq = app.session.client.fetchSettings()
            async let barkReq = app.session.client.fetchBarkStatus()
            let res = try await settingsReq
            let bark = try? await barkReq
            response = res
            draft = res.data
            retentionText = String(res.data.retentionDays)
            barkStatus = bark
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendBarkTest() async {
        isTestingBark = true
        barkTestMessage = nil
        barkTestIsError = false
        defer { isTestingBark = false }
        let sampleMessageId = try? app.database.fetchLatestMessageId()
        do {
            _ = try await app.session.client.sendBarkTest(kind: "summary", messageId: sampleMessageId)
            barkTestMessage = sampleMessageId == nil
                ? "测试推送已发出，点击通知可回到 MailBox。"
                : "测试推送已发出，点击通知可直达对应邮件详情。"
            app.showToast("Bark 测试推送已发出")
        } catch {
            barkTestIsError = true
            barkTestMessage = error.localizedDescription
        }
    }

    private func save() async {
        guard var current = draft else { return }
        if let trimmedDays = Int(retentionText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            current.retentionDays = trimmedDays
        }
        let normalized = current.normalized()
        if let firstErr = validationErrors.first {
            errorMessage = firstErr
            return
        }
        isSaving = true
        errorMessage = nil
        isConflictError = false
        defer { isSaving = false }
        do {
            let saved = try await app.session.client.saveSettings(
                baseUpdatedAt: response?.meta?.updatedAt,
                data: normalized
            )
            draft = normalized
            retentionText = String(normalized.retentionDays)
            if let old = response {
                response = ServerSettingsResponse(
                    kind: old.kind,
                    data: normalized,
                    meta: saved.meta,
                    invalid: false,
                    defaults: old.defaults,
                    readonly: old.readonly
                )
            }
            await app.session.refreshProfile()
            app.showToast("服务端设置已同步")
        } catch {
            isConflictError = (error as? MailAPIError)?.isConflict ?? false
            errorMessage = error.localizedDescription
        }
    }
}
