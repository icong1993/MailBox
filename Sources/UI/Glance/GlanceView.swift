import SwiftUI

struct GlanceView: View {
    @Environment(AppContainer.self) private var app

    var onOpenMessageId: (String) -> Void

    @State private var response: V1GlanceResponse? = nil
    @State private var isLoading: Bool = false
    @State private var isRefreshing: Bool = false
    @State private var updatingTodoId: String? = nil
    @State private var showClosedTodos: Bool = false
    @State private var expandedLowGroups: Set<String> = []
    @State private var errorMessage: String? = nil

    private let quickWindows = [6, 12, 24, 48, 72]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let errorMessage {
                    errorBanner(errorMessage)
                }

                if let response {
                    if !response.config.enabled {
                        disabledNoticeCard
                    }
                    summaryCard(response)
                    todosSection(response)

                    if let report = response.state.report {
                        importantSection(report.importantItems, sources: response.sources)
                        normalSection(report.normalItems, sources: response.sources)
                        lowPrioritySection(report.lowPriorityGroups, sources: response.sources)
                    } else if response.state.status == .running {
                        generatingPlaceholderCard
                    } else if response.state.status == .idle {
                        idlePlaceholderCard
                    }
                } else if isLoading {
                    ProgressView("正在加载 AI 速览…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                } else {
                    emptyPlaceholderCard
                }
            }
            .padding(14)
        }
        .background(MailTheme.canvas)
        .navigationTitle("AI 速览")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refreshOnline(windowHours: response?.state.windowHours) }
                } label: {
                    if isRefreshing {
                        ProgressView()
                    } else {
                        Label("立即刷新", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isRefreshing)
            }
        }
        .refreshable {
            await loadOnline()
        }
        .task {
            response = try? app.database.fetchGlanceCache()
            await loadOnline()
        }
    }

    // MARK: - Banners & Placeholders

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.dangerRed)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.dangerRed)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(12)
        .background(
            MailTheme.surface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(MailTheme.dangerRed.opacity(0.35), lineWidth: 1)
        )
    }

    private var disabledNoticeCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.warnFg)
            Text("自动 AI 速览刷新已暂停，你仍可点击右上角手动立即总结。")
                .font(.system(size: 12.5))
                .foregroundStyle(MailTheme.warnFg)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MailTheme.warnBg,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
    }

    private var generatingPlaceholderCard: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("AI 正在整理未读来信与待办，请稍候下拉刷新…")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .mailCard(padding: 0)
    }

    private var idlePlaceholderCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(MailTheme.digestPurple)
            Text("尚未生成 AI 速览")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
            Text("点击右上角刷新或下方按钮，立即分析最近未读邮件并提取重点与待办。")
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.secondaryInk)
                .multilineTextAlignment(.center)
            Button("立即生成速览") {
                Task { await refreshOnline(windowHours: response?.config.windowHours) }
            }
            .buttonStyle(.borderedProminent)
            .tint(MailTheme.accent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .mailCard(padding: 24)
    }

    private var emptyPlaceholderCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(MailTheme.tertiaryInk)
            Text("暂无速览缓存，下拉可从服务端加载")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    // MARK: - Summary Card

    private func summaryCard(_ res: V1GlanceResponse) -> some View {
        let state = res.state
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        statusPill(state.status)
                        Text("最近 \(state.windowHours) 小时 · 上限 \(state.windowMaxMessages) 封")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                    Text("更新于 \(DateFormatting.shortListTimestamp(state.updatedAt)) · \(state.triggerReason.displayName)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
                Spacer()
                Image(systemName: "sparkles")
                    .font(.system(size: 22))
                    .foregroundStyle(MailTheme.digestPurple)
            }

            if let overview = state.report?.overview, !overview.isEmpty {
                Text(overview)
                    .font(.system(size: 14.5))
                    .foregroundStyle(MailTheme.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let lastError = state.lastError, !lastError.isEmpty {
                Text("上次生成失败：\(lastError)")
                    .font(.system(size: 12))
                    .foregroundStyle(MailTheme.dangerRed)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)

                HStack(spacing: 0) {
                    metricCell(title: "未读扫描", value: state.sourceCount, color: MailTheme.ink)
                    Rectangle()
                        .fill(MailTheme.divider)
                        .frame(width: 0.5, height: 34)
                    metricCell(title: "焦点直达", value: state.focusCount, color: MailTheme.accent)
                    Rectangle()
                        .fill(MailTheme.divider)
                        .frame(width: 0.5, height: 34)
                    metricCell(title: "普通收件", value: state.normalCount, color: MailTheme.digestPurple)
                }
                .padding(.vertical, 10)

                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)
            }

            windowSwitcherRow(activeHours: state.windowHours)
        }
        .mailCard(padding: MailTheme.Spacing.cardPad)
    }

    private func windowSwitcherRow(activeHours: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("窗口")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .padding(.trailing, 2)

                ForEach(quickWindows, id: \.self) { hours in
                    let isSelected = activeHours == hours
                    Button("\(hours) 小时") {
                        Task { await refreshOnline(windowHours: hours) }
                    }
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        isSelected ? MailTheme.ink : MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            .stroke(isSelected ? Color.clear : MailTheme.divider, lineWidth: 1)
                    )
                    .foregroundStyle(isSelected ? MailTheme.surface : MailTheme.secondaryInk)
                    .buttonStyle(.plain)
                    .disabled(isRefreshing)
                }
            }
        }
    }

    private func statusPill(_ status: GlanceStatus) -> some View {
        let fg: Color
        let bg: Color
        switch status {
        case .ready:
            fg = MailTheme.successGreen
            bg = MailTheme.successBg
        case .running:
            fg = MailTheme.accent
            bg = MailTheme.accentSoft
        case .error:
            fg = MailTheme.dangerRed
            bg = MailTheme.urgentBg
        case .idle:
            fg = MailTheme.secondaryInk
            bg = MailTheme.subtleSurface
        }
        return Text(status.displayName)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous))
            .foregroundStyle(fg)
    }

    private func metricCell(title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(MailTheme.secondaryInk)
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
    }

    // MARK: - Todos Section

    @ViewBuilder
    private func todosSection(_ res: V1GlanceResponse) -> some View {
        let openTodos = res.todos.filter { $0.status == .open }
        let closedTodos = res.todos.filter { $0.status != .open }

        if !openTodos.isEmpty || !closedTodos.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("待办清单（\(openTodos.count)）", systemImage: "checklist")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(MailTheme.ink)
                    Spacer()
                }
                .padding(.horizontal, 2)

                if openTodos.isEmpty {
                    Text("当前没有待处理的待办事项。")
                        .font(.system(size: 13))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mailCard(padding: 14)
                } else {
                    ForEach(openTodos) { todo in
                        openTodoCard(todo, sourcesMap: res.sources)
                    }
                }

                if !closedTodos.isEmpty {
                    DisclosureGroup("已处理待办（\(closedTodos.count)）", isExpanded: $showClosedTodos) {
                        VStack(spacing: 8) {
                            ForEach(closedTodos) { todo in
                                closedTodoRow(todo)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .mailCard(padding: 12)
                }
            }
        }
    }

    private func openTodoCard(
        _ todo: V1GlanceTodoDTO,
        sourcesMap: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        let isBusy = updatingTodoId == todo.id
        let isHigh = todo.priority == .high

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Text(isHigh ? "高优先" : "普通")
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isHigh ? MailTheme.urgentBg : MailTheme.warnBg,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    )
                    .foregroundStyle(isHigh ? MailTheme.urgentFg : MailTheme.warnFg)

                if let dueAt = todo.dueAt, !dueAt.isEmpty {
                    Label(dueAt, systemImage: "calendar")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(MailTheme.flagOrange)
                        .lineLimit(1)
                }
                Spacer()
                if isBusy {
                    ProgressView()
                }
            }

            Text(todo.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !todo.detail.isEmpty {
                Text(todo.detail)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            sourcePreviewLinks(
                messageIds: todo.sourceMessageIds,
                inlineSources: todo.sources,
                sourcesMap: sourcesMap
            )

            HStack(spacing: 8) {
                Button {
                    Task { await patchTodo(todo, status: .done, markMessagesRead: true) }
                } label: {
                    Label("完成并标为已读", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            MailTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .foregroundStyle(MailTheme.accent)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)

                Button {
                    Task { await patchTodo(todo, status: .done, markMessagesRead: false) }
                } label: {
                    Text("完成")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            MailTheme.subtleSurface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(MailTheme.ink)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)

                Button {
                    Task { await patchTodo(todo, status: .dismissed, markMessagesRead: false) }
                } label: {
                    Text("忽略")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            MailTheme.subtleSurface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)

                Spacer()
            }
            .padding(.top, 2)
        }
        .mailCard(padding: 13)
    }

    private func closedTodoRow(_ todo: V1GlanceTodoDTO) -> some View {
        let isBusy = updatingTodoId == todo.id
        return HStack(spacing: 10) {
            Image(systemName: todo.status == .done ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 15))
                .foregroundStyle(todo.status == .done ? MailTheme.successGreen : MailTheme.tertiaryInk)

            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .strikethrough(todo.status == .done)
                    .lineLimit(2)
                if let firstId = todo.sourceMessageIds.first {
                    Button("查看原邮件") {
                        onOpenMessageId(firstId)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(MailTheme.accent)
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            Button("恢复") {
                Task { await patchTodo(todo, status: .open, markMessagesRead: false) }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(MailTheme.accent)
            .buttonStyle(.plain)
            .disabled(isBusy)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Report Sections

    @ViewBuilder
    private func importantSection(
        _ items: [V1GlanceImportantItemDTO],
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("重点关注（\(items.count)）", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                    .padding(.horizontal, 2)

                ForEach(items) { item in
                    importantItemCard(item, sourcesMap: sources)
                }
            }
        }
    }

    private func importantItemCard(
        _ item: V1GlanceImportantItemDTO,
        sourcesMap: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        let badgeColors: (fg: Color, bg: Color) = {
            switch item.urgency {
            case .urgent: return (MailTheme.urgentFg, MailTheme.urgentBg)
            case .action: return (MailTheme.warnFg, MailTheme.warnBg)
            case .info: return (MailTheme.accent, MailTheme.accentSoft)
            }
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(item.urgency.displayName)
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(badgeColors.bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
                    .foregroundStyle(badgeColors.fg)

                if !item.tag.isEmpty {
                    Text(item.tag)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(MailTheme.subtleSurface, in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(MailTheme.secondaryInk)
                }

                Spacer()

                if !item.senderSummary.isEmpty {
                    Text(item.senderSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(MailTheme.tertiaryInk)
                        .lineLimit(1)
                }
            }

            Text(item.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13.5))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !item.keyInfo.isEmpty {
                KeyInfoBadgesView(
                    keyInfo: item.keyInfo,
                    compact: true,
                    onCopied: { app.showToast($0) }
                )
            }

            sourcePreviewLinks(messageIds: item.messageIds, inlineSources: [], sourcesMap: sourcesMap)
        }
        .mailCard(padding: 13)
    }

    @ViewBuilder
    private func normalSection(
        _ items: [V1GlanceNormalItemDTO],
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("常规来信（\(items.count)）", systemImage: "tray")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                    .padding(.horizontal, 2)

                ForEach(items) { item in
                    normalItemCard(item, sourcesMap: sources)
                }
            }
        }
    }

    private func normalItemCard(
        _ item: V1GlanceNormalItemDTO,
        sourcesMap: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        let catColor = MailTheme.color(for: item.category)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(item.category.displayName)
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(catColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .foregroundStyle(catColor)

                Spacer()

                if !item.senderSummary.isEmpty {
                    Text(item.senderSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(MailTheme.tertiaryInk)
                        .lineLimit(1)
                }
            }

            Text(item.title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !item.keyInfo.isEmpty {
                KeyInfoBadgesView(
                    keyInfo: item.keyInfo,
                    compact: true,
                    onCopied: { app.showToast($0) }
                )
            }

            sourcePreviewLinks(messageIds: item.messageIds, inlineSources: [], sourcesMap: sourcesMap)
        }
        .mailCard(padding: 13)
    }

    @ViewBuilder
    private func lowPrioritySection(
        _ groups: [V1GlanceLowPriorityGroupDTO],
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("低优折叠（\(groups.reduce(0) { $0 + $1.count })）", systemImage: "rectangle.stack")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .padding(.horizontal, 2)

                ForEach(groups) { group in
                    lowPriorityCard(group, sourcesMap: sources)
                }
            }
        }
    }

    private func lowPriorityCard(
        _ group: V1GlanceLowPriorityGroupDTO,
        sourcesMap: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        let isExpanded = expandedLowGroups.contains(group.id)
        let catColor = MailTheme.color(for: group.category)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    if isExpanded {
                        expandedLowGroups.remove(group.id)
                    } else {
                        expandedLowGroups.insert(group.id)
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(group.label)
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(catColor.opacity(0.14), in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
                            .foregroundStyle(catColor)
                        Text("\(group.count) 封")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(MailTheme.secondaryInk)
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }

                    if !group.summary.isEmpty {
                        Text(group.summary)
                            .font(.system(size: 13))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(13)
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .overlay(MailTheme.divider)
                sourcePreviewLinks(messageIds: group.messageIds, inlineSources: [], sourcesMap: sourcesMap)
                    .padding(13)
            }
        }
        .background(
            MailTheme.surface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func sourcePreviewLinks(
        messageIds: [String],
        inlineSources: [V1GlanceSourcePreviewDTO],
        sourcesMap: [String: V1GlanceSourcePreviewDTO]
    ) -> some View {
        let resolved: [V1GlanceSourcePreviewDTO] = {
            if !inlineSources.isEmpty { return inlineSources }
            return messageIds.compactMap { sourcesMap[$0] }
        }()

        if !resolved.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(resolved) { src in
                    Button {
                        onOpenMessageId(src.id)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(src.isRead ? Color.clear : MailTheme.unreadBlue)
                                .frame(width: 6, height: 6)
                            Text(src.senderDisplayName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MailTheme.ink)
                                .lineLimit(1)
                            Text(src.subject.isEmpty ? "（无主题）" : src.subject)
                                .font(.system(size: 12))
                                .foregroundStyle(MailTheme.secondaryInk)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            MailTheme.subtleSurface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if !messageIds.isEmpty {
            HStack(spacing: 6) {
                ForEach(messageIds, id: \.self) { id in
                    Button("打开关联邮件") {
                        onOpenMessageId(id)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MailTheme.accent)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadOnline() async {
        guard app.session.isAuthenticated else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res = try await app.session.client.fetchGlance()
            response = res
            app.syncEngine.updateCachedGlance(res)
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                app.session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            if response == nil {
                errorMessage = error.localizedDescription
            } else {
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    private func refreshOnline(windowHours: Int?) async {
        guard app.session.isAuthenticated, !isRefreshing else { return }
        isRefreshing = true
        errorMessage = nil
        defer { isRefreshing = false }
        do {
            let res = try await app.session.client.refreshGlance(windowHours: windowHours)
            response = res
            app.syncEngine.updateCachedGlance(res)
            app.showToast("AI 速览已更新")
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                app.session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            app.showToast("刷新失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func patchTodo(
        _ todo: V1GlanceTodoDTO,
        status: GlanceTodoStatus,
        markMessagesRead: Bool
    ) async {
        updatingTodoId = todo.id
        defer { updatingTodoId = nil }
        do {
            let res = try await app.session.client.patchGlanceTodo(
                id: todo.id,
                status: status,
                markMessagesRead: markMessagesRead
            )
            if let current = response {
                let nextTodos = current.todos.map { $0.id == res.todo.id ? res.todo : $0 }
                var nextSources = current.sources
                for src in res.todo.sources {
                    nextSources[src.id] = src
                }
                let updated = V1GlanceResponse(
                    state: current.state,
                    todos: nextTodos,
                    sources: nextSources,
                    config: current.config
                )
                response = updated
                app.syncEngine.updateCachedGlance(updated)
            }
            if res.markedReadCount > 0 {
                app.showToast("已完成待办并标为已读（\(res.markedReadCount) 封）")
                Task { await app.syncEngine.syncNow() }
            } else {
                app.showToast("已更新待办状态")
            }
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}
