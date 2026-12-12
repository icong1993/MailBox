import SwiftUI

struct RuleTestSheet: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.dismiss) private var dismiss

    let rules: RulesData

    @State private var candidates: [MessageEntity] = []
    @State private var searchText: String = ""
    @State private var selectedMessageId: String?
    @State private var isRunning = false
    @State private var result: RuleTestResponse?
    @State private var errorMessage: String?

    private var normalizedRules: RulesData {
        rules.normalized()
    }

    private var validationErrors: [String] {
        normalizedRules.validationErrors()
    }

    private var filteredCandidates: [MessageEntity] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return candidates }
        return candidates.filter { msg in
            msg.subject.lowercased().contains(q)
                || msg.fromAddress.lowercased().contains(q)
                || msg.senderDisplayName.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if candidates.isEmpty {
                        Text("本地暂无保留 .eml 原文的近期入站邮件可供试跑。请先下拉同步最新邮件，或检查服务端的原文保留策略。")
                            .font(.system(size: 13.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .padding(.vertical, 4)
                    } else {
                        TextField("搜索邮件主题或发件人", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        ScrollView {
                            LazyVStack(spacing: 0) {
                                if filteredCandidates.isEmpty {
                                    Text("没有匹配的近期入站邮件")
                                        .font(.system(size: 13))
                                        .foregroundStyle(MailTheme.secondaryInk)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 12)
                                } else {
                                    ForEach(filteredCandidates) { msg in
                                        candidateRow(msg)
                                        if msg.id != filteredCandidates.last?.id {
                                            Divider()
                                                .overlay(MailTheme.divider)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                    }
                } header: {
                    Text("选择测试邮件（\(candidates.count)）")
                } footer: {
                    Text("使用当前未保存的规则草稿与 AI 提示词在后端重跑（不发信、不修改数据库）。")
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    if !validationErrors.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("请先修正草稿中的校验错误后再试跑：")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(MailTheme.dangerRed)
                            ForEach(validationErrors.prefix(3), id: \.self) { err in
                                Text("• \(err)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(MailTheme.dangerRed)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Button {
                        Task { await executeTest() }
                    } label: {
                        HStack(spacing: 8) {
                            if isRunning {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "flask.fill")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            Text(isRunning ? "AI 判断中（约 5–15 秒）…" : "开始试跑")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(
                            canRun ? MailTheme.accent : MailTheme.tertiaryInk,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canRun)
                }
                .listRowBackground(MailTheme.surface)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(MailTheme.dangerRed)
                    }
                    .listRowBackground(MailTheme.surface)
                }

                if let result {
                    Section("试跑结果对比") {
                        resultComparisonView(result)
                    }
                    .listRowBackground(MailTheme.surface)
                }
            }
            .mailFormCanvas()
            .navigationTitle("历史邮件试跑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                loadCandidates()
            }
        }
    }

    private var canRun: Bool {
        selectedMessageId != nil && !isRunning && validationErrors.isEmpty && !candidates.isEmpty
    }

    @ViewBuilder
    private func candidateRow(_ msg: MessageEntity) -> some View {
        let isSelected = msg.id == selectedMessageId
        Button {
            selectedMessageId = msg.id
            result = nil
            errorMessage = nil
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(isSelected ? MailTheme.accent : MailTheme.tertiaryInk)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(msg.senderDisplayName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(MailTheme.ink)
                            .lineLimit(1)
                        Spacer()
                        Text(DateFormatting.shortListTimestamp(msg.receivedAt))
                            .font(.system(size: 11.5))
                            .foregroundStyle(MailTheme.tertiaryInk)
                        actionBadge(action: msg.storedAction.displayName, color: color(for: msg.storedAction))
                    }

                    Text(msg.subject.isEmpty ? "（无主题）" : msg.subject)
                        .font(.system(size: 13.5))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func resultComparisonView(_ res: RuleTestResponse) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(res.isChanged ? "处理结果有变化" : "处理结果一致")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        res.isChanged ? MailTheme.warnBg : MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .foregroundStyle(res.isChanged ? MailTheme.warnFg : MailTheme.secondaryInk)

                Text(String(format: "耗时 %.1f 秒", Double(res.durationMs) / 1000.0))
                    .font(.system(size: 12))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .monospacedDigit()

                Spacer()
            }

            outcomeCard(
                title: "当时结果",
                action: res.before.action,
                category: res.before.category,
                reason: res.before.reason,
                path: res.before.path,
                confidence: res.before.confidence,
                senderRule: nil,
                highlight: false
            )

            outcomeCard(
                title: "新规则结果",
                action: res.after.action,
                category: res.after.category,
                reason: res.after.reason,
                path: res.after.path,
                confidence: res.after.confidence,
                senderRule: res.after.senderRule,
                highlight: res.isChanged
            )

            if let summary = res.after.summary, !summary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("新摘要")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MailTheme.secondaryInk)
                    Text(summary)
                        .font(.system(size: 13))
                        .foregroundStyle(MailTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MailTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if let escalation = res.after.trace?.escalation, !escalation.isEmpty {
                Label("升级复核原因：\(escalation)", systemImage: "arrow.up.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(MailTheme.secondaryInk)
            }

            if let steps = res.after.trace?.steps, !steps.isEmpty {
                DisclosureGroup("AI 判断步骤（\(steps.count) 步）") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                            HStack(spacing: 6) {
                                Image(systemName: step.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(step.ok ? MailTheme.successGreen : MailTheme.dangerRed)
                                Text("\(idx + 1). \(step.classifier)")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(MailTheme.ink)
                                if let cat = step.category {
                                    Text(cat.displayName)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(MailTheme.color(for: cat))
                                }
                                if let conf = step.confidence {
                                    Text("\(Int((conf * 100).rounded()))%")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(MailTheme.secondaryInk)
                                        .monospacedDigit()
                                }
                                Spacer()
                            }
                            if let err = step.error, !err.isEmpty {
                                Text(err)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(MailTheme.dangerRed)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MailTheme.ink)
            }

            if let aiErr = res.after.error, !aiErr.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(MailTheme.dangerRed)
                    Text("AI 调用异常：\(aiErr)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.dangerRed)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MailTheme.dangerRed.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func outcomeCard(
        title: String,
        action: MailAction,
        category: MailCategory?,
        reason: String,
        path: String,
        confidence: Double?,
        senderRule: MatchedSenderRule?,
        highlight: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(MailTheme.secondaryInk)

            HStack(spacing: 6) {
                actionBadge(action: action.displayName, color: color(for: action))
                if let category {
                    Text(category.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            MailTheme.color(for: category).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .foregroundStyle(MailTheme.color(for: category))
                }
            }

            if !reason.isEmpty {
                Text(reason)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Text(ClassifierPathFormatter.displayName(for: path))
                if let confidence {
                    Text("· 把握 \(Int((confidence * 100).rounded()))%")
                }
                if let senderRule {
                    Text("· 命中：\(senderRule.label)")
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(MailTheme.secondaryInk)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            highlight ? MailTheme.warnBg : MailTheme.subtleSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(highlight ? MailTheme.flagOrange.opacity(0.55) : MailTheme.divider, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func actionBadge(action: String, color: Color) -> some View {
        Text(action)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
            .foregroundStyle(color)
    }

    private func color(for action: MailAction) -> Color {
        switch action {
        case .forward: return MailTheme.successGreen
        case .inbox: return MailTheme.digestPurple
        case .quarantine: return MailTheme.dangerRed
        }
    }

    private func color(for action: StoredAction) -> Color {
        switch action {
        case .forward, .sent: return MailTheme.successGreen
        case .inbox: return MailTheme.digestPurple
        case .quarantine: return MailTheme.dangerRed
        }
    }

    private func loadCandidates() {
        let fetched = (try? app.database.fetchTestableMessages(limit: 50)) ?? []
        candidates = fetched
        if selectedMessageId == nil {
            selectedMessageId = fetched.first?.id
        }
    }

    private func executeTest() async {
        guard let messageId = selectedMessageId, validationErrors.isEmpty else { return }
        isRunning = true
        errorMessage = nil
        defer { isRunning = false }
        do {
            result = try await app.session.client.testRules(messageId: messageId, rules: normalizedRules)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
