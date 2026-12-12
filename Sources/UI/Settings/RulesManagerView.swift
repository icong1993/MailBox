import SwiftUI

struct RulesManagerView: View {
    @Environment(AppContainer.self) private var app

    @State private var rulesResponse: RulesResponse?
    @State private var draftRules: RulesData?
    @State private var editMode: EditMode = .inactive
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var showAddRule = false
    @State private var showTestSheet = false
    @State private var showRestoreDefaultsConfirm = false
    @State private var newMatch: SenderMatchType = .domain
    @State private var newValue: String = ""
    @State private var newAction: SenderRuleAction = .trust
    @State private var newNote: String = ""
    @State private var errorMessage: String?
    @State private var isConflictError = false

    private var hasUnsavedChanges: Bool {
        guard let draftRules, let original = rulesResponse?.data else { return false }
        return draftRules.normalized() != original.normalized()
    }

    private var draftValidationErrors: [String] {
        draftRules?.normalized().validationErrors() ?? []
    }

    private var newRuleCandidate: SenderRule {
        let safeAction: SenderRuleAction = (newMatch == .subject && newAction == .trust) ? .inbox : newAction
        return SenderRule(
            id: "preview001",
            enabled: true,
            match: newMatch,
            value: newValue,
            action: safeAction,
            note: newNote
        )
    }

    private var newRuleErrors: [String] {
        newRuleCandidate.validationErrors(index: 0)
    }

    var body: some View {
        List {
            if rulesResponse?.invalid == true {
                Section {
                    Label("服务端已保存的规则格式无效，当前已回退默认配置，重新保存即可修复。", systemImage: "exclamationmark.triangle.fill")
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

            if let rules = draftRules {
                Section {
                    Button {
                        showTestSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "flask.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(MailTheme.accent)
                                .frame(width: 28, height: 28)
                                .background(
                                    MailTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("用历史邮件试跑当前草稿")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(MailTheme.ink)
                                Text(hasUnsavedChanges ? "含未保存改动 · 保存前先对比新旧分类结果" : "选择近期保留原文的邮件对比规则效果")
                                    .font(.system(size: 12))
                                    .foregroundStyle(MailTheme.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    if rules.senderRules.isEmpty {
                        Text("暂无自定义发件人规则，可点击右上角 + 添加。")
                            .foregroundStyle(MailTheme.secondaryInk)
                    } else {
                        ForEach(rules.senderRules) { rule in
                            ruleRow(rule)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        deleteRule(id: rule.id)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                        .onMove { source, destination in
                            draftRules?.senderRules.move(fromOffsets: source, toOffset: destination)
                        }
                    }
                } header: {
                    HStack {
                        Text("发件人规则（\(rules.senderRules.count)）")
                        Spacer()
                        if rules.senderRules.count > 1 {
                            Button(editMode.isEditing ? "完成排序" : "调整顺序") {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    editMode = editMode.isEditing ? .inactive : .active
                                }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.accent)
                        }
                    }
                } footer: {
                    Text("按从上到下顺序在 AI 调用前匹配，命中首条即生效。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Toggle("包含验证码的邮件总是立即转发", isOn: boolBinding(\.forwardVerification))
                    Toggle("高重要度邮件总是立即转发", isOn: boolBinding(\.forwardHighImportance))
                    Toggle("高重要度邮件推送前经大模型复核", isOn: boolBinding(\.reviewHighImportance))

                    Stepper(
                        value: confidenceBinding(\.quarantineMinConfidence),
                        in: 0...1,
                        step: 0.05
                    ) {
                        HStack {
                            Text("拦截垃圾最低把握度")
                            Spacer()
                            Text("\(Int((rules.quarantineMinConfidence * 100).rounded()))%")
                                .foregroundStyle(MailTheme.secondaryInk)
                                .monospacedDigit()
                        }
                    }

                    Stepper(
                        value: confidenceBinding(\.escalationConfidence),
                        in: 0...1,
                        step: 0.05
                    ) {
                        HStack {
                            Text("升级复核阈值")
                            Spacer()
                            Text("\(Int((rules.escalationConfidence * 100).rounded()))%")
                                .foregroundStyle(MailTheme.secondaryInk)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text("复核与转发偏好")
                } footer: {
                    Text("已被高把握判定为垃圾或钓鱼的邮件不受转发偏好影响；低于拦截把握度的疑似垃圾将转入普通收件。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    TextEditor(text: Binding(
                        get: { draftRules?.guidance ?? "" },
                        set: { draftRules?.guidance = $0 }
                    ))
                    .frame(minHeight: 96)
                    .font(.system(size: 14))
                } header: {
                    Text("AI 分流偏好提示词")
                } footer: {
                    HStack {
                        Text("每行一条业务偏好，不会绕过拦截规则")
                        Spacer()
                        Text("\(rules.guidance.count)/1000")
                            .monospacedDigit()
                            .foregroundStyle(rules.guidance.count > 1000 ? MailTheme.dangerRed : MailTheme.tertiaryInk)
                    }
                }
                .listRowBackground(MailTheme.surface)

                if rulesResponse?.defaults != nil || rulesResponse?.meta != nil {
                    Section {
                        if let meta = rulesResponse?.meta {
                            LabeledContent("最近更新者", value: meta.updatedBy)
                            LabeledContent("更新时间", value: DateFormatting.fullTimestamp(meta.updatedAt))
                        } else {
                            LabeledContent("配置状态", value: "使用默认配置")
                        }

                        if rulesResponse?.defaults != nil {
                            Button("载入默认规则草稿") {
                                showRestoreDefaultsConfirm = true
                            }
                            .foregroundStyle(MailTheme.dangerRed)
                        }
                    }
                    .listRowBackground(MailTheme.surface)
                }
            } else if isLoading {
                ProgressView("加载规则中…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowBackground(MailTheme.canvas)
            }
        }
        .mailFormCanvas()
        .environment(\.editMode, $editMode)
        .navigationTitle("AI 分流规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showTestSheet = true
                } label: {
                    Image(systemName: "flask")
                }
                .disabled(draftRules == nil)

                Button {
                    showAddRule = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(draftRules == nil)

                Button(isSaving ? "保存中" : "保存") {
                    Task { await save() }
                }
                .disabled(draftRules == nil || isSaving || !draftValidationErrors.isEmpty)
            }
        }
        .refreshable {
            await load()
        }
        .task { await load() }
        .sheet(isPresented: $showAddRule) {
            addRuleSheet
        }
        .sheet(isPresented: $showTestSheet) {
            if let draftRules {
                RuleTestSheet(rules: draftRules)
            }
        }
        .confirmationDialog("将规则、阈值与提示词草稿重置为系统默认值？（需点击「保存」才会同步到服务端）", isPresented: $showRestoreDefaultsConfirm, titleVisibility: .visible) {
            Button("载入默认草稿", role: .destructive) {
                if let defaults = rulesResponse?.defaults {
                    draftRules = defaults
                    errorMessage = nil
                    isConflictError = false
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: SenderRule) -> some View {
        let hitCount = rulesResponse?.hits?[rule.id] ?? 0
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.match.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            MailTheme.subtleSurface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                        )
                        .foregroundStyle(MailTheme.secondaryInk)
                    Text(rule.value)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(rule.enabled ? MailTheme.ink : MailTheme.tertiaryInk)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Text(rule.action.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(rule.enabled ? color(for: rule.action) : MailTheme.tertiaryInk)

                    if hitCount > 0 {
                        Text("命中 \(hitCount)")
                            .font(.system(size: 11))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .monospacedDigit()
                    }

                    if !rule.note.isEmpty {
                        Text(rule.note)
                            .font(.system(size: 11.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            Toggle("启用规则", isOn: ruleEnabledBinding(rule.id))
                .labelsHidden()
        }
    }

    private var addRuleSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("匹配类型", selection: $newMatch) {
                        ForEach(SenderMatchType.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .onChange(of: newMatch) { _, match in
                        if match == .subject && newAction == .trust {
                            newAction = .inbox
                        }
                    }

                    TextField(newMatch == .address ? "boss@corp.com" : (newMatch == .domain ? "github.com" : "主题关键词"), text: $newValue)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Picker("动作", selection: $newAction) {
                        ForEach(SenderRuleAction.allCases) { act in
                            if !(newMatch == .subject && act == .trust) {
                                Text(act.displayName).tag(act)
                            }
                        }
                    }

                    TextField("备注（可选）", text: $newNote)
                }
                .listRowBackground(MailTheme.surface)

                if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let firstErr = newRuleErrors.first {
                    Section {
                        Text(firstErr)
                            .font(.system(size: 13))
                            .foregroundStyle(MailTheme.dangerRed)
                    }
                    .listRowBackground(MailTheme.surface)
                }
            }
            .mailFormCanvas()
            .navigationTitle("新增规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAddRule = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        appendRule()
                        showAddRule = false
                    }
                    .disabled(!newRuleErrors.isEmpty)
                }
            }
        }
    }

    private func boolBinding(_ keyPath: WritableKeyPath<RulesData, Bool>) -> Binding<Bool> {
        Binding(
            get: { draftRules?[keyPath: keyPath] ?? false },
            set: { draftRules?[keyPath: keyPath] = $0 }
        )
    }

    private func confidenceBinding(_ keyPath: WritableKeyPath<RulesData, Double>) -> Binding<Double> {
        Binding(
            get: { draftRules?[keyPath: keyPath] ?? 0 },
            set: { draftRules?[keyPath: keyPath] = min(max(($0 * 100).rounded() / 100, 0), 1) }
        )
    }

    private func ruleEnabledBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: {
                draftRules?.senderRules.first(where: { $0.id == id })?.enabled ?? true
            },
            set: { enabled in
                guard var list = draftRules?.senderRules,
                      let idx = list.firstIndex(where: { $0.id == id }) else { return }
                list[idx].enabled = enabled
                draftRules?.senderRules = list
            }
        )
    }

    private func color(for action: SenderRuleAction) -> Color {
        switch action {
        case .trust: return MailTheme.successGreen
        case .inbox: return MailTheme.digestPurple
        case .quarantine: return MailTheme.dangerRed
        }
    }

    private func appendRule() {
        guard var current = draftRules else { return }
        let safeAction: SenderRuleAction = (newMatch == .subject && newAction == .trust) ? .inbox : newAction
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12)
        let rule = SenderRule(
            id: String(id),
            enabled: true,
            match: newMatch,
            value: newValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            action: safeAction,
            note: newNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        current.senderRules.insert(rule, at: 0)
        draftRules = current
        newValue = ""
        newNote = ""
    }

    private func deleteRule(id: String) {
        draftRules?.senderRules.removeAll { $0.id == id }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        isConflictError = false
        defer { isLoading = false }
        do {
            let res = try await app.session.client.fetchRules()
            rulesResponse = res
            draftRules = res.data
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        guard let rawData = draftRules else { return }
        let normalized = rawData.normalized()
        if let firstErr = normalized.validationErrors().first {
            errorMessage = firstErr
            return
        }
        isSaving = true
        errorMessage = nil
        isConflictError = false
        defer { isSaving = false }
        do {
            let saved = try await app.session.client.saveRules(
                baseUpdatedAt: rulesResponse?.meta?.updatedAt,
                data: normalized
            )
            draftRules = normalized
            if let old = rulesResponse {
                rulesResponse = RulesResponse(
                    kind: old.kind,
                    data: normalized,
                    meta: saved.meta,
                    invalid: false,
                    defaults: old.defaults,
                    hits: old.hits
                )
            }
            app.showToast("规则已同步至 Worker")
        } catch {
            isConflictError = (error as? MailAPIError)?.isConflict ?? false
            errorMessage = error.localizedDescription
        }
    }
}
