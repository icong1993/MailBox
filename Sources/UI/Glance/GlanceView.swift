import SwiftUI

private enum GlanceMobileTab: String, Hashable {
    case report
    case todos
}

struct GlanceView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var onOpenMessageId: (String) -> Void
    var onOpenFocusInbox: (() -> Void)? = nil

    @State private var pendingHours: Int? = nil
    @State private var mobileTab: GlanceMobileTab = .report
    @State private var isLowExpanded: Bool = false
    @State private var showClosedTodos: Bool = false
    @State private var updatingTodoId: String? = nil
    @State private var isBatchPending: Bool = false
    @State private var isServerSettingsPresented: Bool = false
    @State private var snoozeTargetIds: [String]? = nil

    private var response: V1GlanceResponse? {
        app.syncEngine.glance
    }

    private var isRunning: Bool {
        app.syncEngine.isGlanceRunning
    }

    private var effectiveHours: Int {
        pendingHours ?? response?.state.windowHours ?? response?.config.windowHours ?? 24
    }

    private var shouldPollRunning: Bool {
        response?.state.status == .running && !app.isScreenshotDemo
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    controlsHeader
                    statusNoticeSection

                    if let response {
                        mainContentSection(response, proxy: proxy)
                    } else if app.syncEngine.glanceError != nil {
                        emptyFallbackCard
                    } else {
                        loadingPlaceholderCard
                    }
                }
                .padding(.horizontal, MailTheme.Spacing.pageH)
                .padding(.top, 10)
                .padding(.bottom, 22)
            }
        }
        .background(MailTheme.canvas)
        .navigationTitle("AI 速览")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await refreshOnline(windowHours: effectiveHours) }
                } label: {
                    if isRunning {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                }
                .disabled(isRunning)
                .accessibilityLabel("刷新 AI 速览")

                Button {
                    isServerSettingsPresented = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                .accessibilityLabel("AI 速览设置")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            classicGlanceBottomBar
        }
        .refreshable {
            await app.syncEngine.refreshGlanceStateOnly()
        }
        .onAppear {
            if !app.isScreenshotDemo {
                Task { await app.syncEngine.refreshGlanceStateOnly() }
            }
        }
        .task(id: shouldPollRunning) {
            guard shouldPollRunning else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2500))
                if Task.isCancelled { break }
                await app.syncEngine.refreshGlanceStateOnly()
            }
        }
        .sheet(isPresented: $isServerSettingsPresented, onDismiss: {
            if !app.isScreenshotDemo {
                Task { await app.syncEngine.refreshGlanceStateOnly() }
            }
        }) {
            NavigationStack {
                ServerSettingsView()
            }
            .tint(MailTheme.accent)
        }
        .confirmationDialog(
            "稍后提醒",
            isPresented: Binding(
                get: { snoozeTargetIds != nil },
                set: { if !$0 { snoozeTargetIds = nil } }
            ),
            presenting: snoozeTargetIds
        ) { ids in
            Button("3 小时后") {
                applySnooze(ids: ids, date: Date().addingTimeInterval(3 * 3600))
            }
            Button("今晚 20:00") {
                applySnooze(ids: ids, date: tonightDate())
            }
            Button("明早 09:00") {
                applySnooze(ids: ids, date: tomorrowMorningDate())
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Controls & Notices

    private var controlsHeader: some View {
        let presets = GlancePresentation.windowPresets(
            effectiveHours: effectiveHours,
            configHours: response?.config.windowHours
        )

        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { hours in
                        let isSelected = effectiveHours == hours
                        Button {
                            guard !isRunning, hours != effectiveHours else { return }
                            Task { await refreshOnline(windowHours: hours) }
                        } label: {
                            Text(GlancePresentation.shortRangeLabel(hours: hours))
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .monospacedDigit()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? MailTheme.ink : MailTheme.surface,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                        .stroke(isSelected ? Color.clear : MailTheme.divider, lineWidth: 1)
                                )
                                .foregroundStyle(isSelected ? MailTheme.surface : MailTheme.secondaryInk)
                        }
                        .buttonStyle(.plain)
                        .disabled(isRunning)
                    }
                }
                .opacity(isRunning ? 0.65 : 1)
            }

            if let state = response?.state {
                HStack(spacing: 6) {
                    if isRunning {
                        ProgressView()
                            .controlSize(.mini)
                        Text("整理中…")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MailTheme.digestPurple)
                    } else if let succeededAt = state.lastSucceededAt {
                        Text("\(DateFormatting.shortListTimestamp(succeededAt)) 更新")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(MailTheme.tertiaryInk)
                        if state.sourceCount > 0 {
                            Text("· 已扫描 \(state.sourceCount) 封未读")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                    } else {
                        Text("\(GlancePresentation.rangeLabel(hours: state.windowHours)) · 上限 \(state.windowMaxMessages) 封")
                            .font(.system(size: 12))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }
                    Spacer()
                }
                .padding(.horizontal, 2)
            }
        }
    }

    @ViewBuilder
    private var statusNoticeSection: some View {
        if let response, !response.config.enabled {
            HStack(spacing: 8) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(MailTheme.warnFg)
                Text("收到新邮件自动更新已暂停，仍可手动刷新或切换时间范围。")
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

        if let loadErr = app.syncEngine.glanceError, !loadErr.isEmpty {
            errorBanner(title: "读取 AI 速览失败", detail: loadErr) {
                Task { await app.syncEngine.refreshGlanceStateOnly() }
            }
        } else if !isRunning, let state = response?.state, state.status == .error {
            let desc = (state.lastError?.isEmpty == false) ? (state.lastError ?? "") : "未知错误"
            errorBanner(title: "本次 AI 汇总出错", detail: desc) {
                Task { await refreshOnline(windowHours: effectiveHours) }
            }
        }
    }

    private func errorBanner(title: String, detail: String, onRetry: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.dangerRed)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(MailTheme.dangerRed)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button("重试", action: onRetry)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.accent)
                .buttonStyle(.plain)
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

    // MARK: - Main Content

    @ViewBuilder
    private func mainContentSection(_ res: V1GlanceResponse, proxy: ScrollViewProxy) -> some View {
        let counts = GlancePresentation.summaryCounts(for: res.state.report)
        let hasReport = res.state.sourceCount > 0 && counts.hasReportSections && res.state.report != nil
        let hasTodos = !res.todos.isEmpty
        let openTodosCount = GlancePresentation.openTodosCount(in: res)

        GlanceSummaryBanner(state: res.state) { anchor in
            jump(to: anchor, proxy: proxy)
        }

        if hasReport && hasTodos {
            if horizontalSizeClass == .compact {
                mobileTabSwitcher(openTodosCount: openTodosCount)
                if mobileTab == .report, let report = res.state.report {
                    reportView(report, sources: res.sources)
                } else {
                    todoView(res.todos, sources: res.sources)
                }
            } else {
                HStack(alignment: .top, spacing: 14) {
                    if let report = res.state.report {
                        reportView(report, sources: res.sources)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .layoutPriority(1)
                    }
                    todoView(res.todos, sources: res.sources)
                        .frame(minWidth: 280, maxWidth: 350, alignment: .topLeading)
                }
            }
        } else if hasReport, let report = res.state.report {
            reportView(report, sources: res.sources)
        } else if hasTodos {
            if !isRunning && res.state.status == .ready && res.state.sourceCount == 0 {
                allClearCard(windowHours: res.state.windowHours)
            }
            todoView(res.todos, sources: res.sources)
        } else if isRunning {
            runningPlaceholderCard
        } else if res.state.status == .idle {
            idlePlaceholderCard(windowHours: res.config.windowHours)
        } else if res.state.status == .ready && res.state.sourceCount == 0 {
            allClearCard(windowHours: res.state.windowHours)
        }
    }

    private func mobileTabSwitcher(openTodosCount: Int) -> some View {
        HStack(spacing: 4) {
            mobileTabButton(
                title: "速览",
                isSelected: mobileTab == .report
            ) {
                mobileTab = .report
            }
            mobileTabButton(
                title: "待办 (\(openTodosCount))",
                isSelected: mobileTab == .todos
            ) {
                mobileTab = .todos
            }
        }
        .padding(3)
        .background(
            MailTheme.subtleSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control + 2, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.control + 2, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func mobileTabButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? MailTheme.ink : MailTheme.secondaryInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    isSelected ? MailTheme.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    private func reportView(_ report: V1GlanceReportDTO, sources: [String: V1GlanceSourcePreviewDTO]) -> some View {
        GlanceReportSections(
            report: report,
            sources: sources,
            isLowExpanded: $isLowExpanded,
            isBatchPending: isBatchPending,
            onOpenMessageId: onOpenMessageId,
            onCopiedText: { app.showToast($0) },
            onOTPCopied: { otp, singleMessageId in
                handleOTPCopied(otp: otp, singleMessageId: singleMessageId)
            },
            onBatchAction: { ids, op in
                let toastText: String
                switch op {
                case .archive:
                    toastText = "已归档 \(ids.count) 封邮件"
                case .delete:
                    toastText = "已删除 \(ids.count) 封邮件"
                default:
                    toastText = "已将 \(ids.count) 封邮件标为已读"
                }
                Task { await runBatch(ids: ids, op: op, successToast: toastText) }
            },
            onSnoozeMessages: { ids in
                snoozeTargetIds = ids
            }
        )
    }

    private func todoView(_ todos: [V1GlanceTodoDTO], sources: [String: V1GlanceSourcePreviewDTO]) -> some View {
        GlanceTodoSection(
            todos: todos,
            sources: sources,
            updatingTodoId: updatingTodoId,
            showClosed: $showClosedTodos,
            onPatchTodo: { todo, status, markRead in
                Task { await patchTodo(todo, status: status, markMessagesRead: markRead) }
            },
            onOpenMessageId: onOpenMessageId
        )
    }

    // MARK: - Placeholders

    private var loadingPlaceholderCard: some View {
        ProgressView("正在加载 AI 速览…")
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
            .mailCard(padding: 16)
    }

    private var emptyFallbackCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(MailTheme.tertiaryInk)
            Text("暂无速览缓存，下拉或点击右上角重试")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .mailCard(padding: 16)
    }

    private var runningPlaceholderCard: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("正在整理近期未读邮件与待办…")
                .font(.system(size: 14))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .mailCard(padding: 16)
    }

    private func idlePlaceholderCard(windowHours: Int) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(MailTheme.digestPurple)
            Text("暂未生成速览")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
            Text("分析最近未读来信，自动提取需要跟进的重点邮件与待办事项。")
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.secondaryInk)
                .multilineTextAlignment(.center)
            Button("开始整理") {
                Task { await refreshOnline(windowHours: windowHours) }
            }
            .buttonStyle(.borderedProminent)
            .tint(MailTheme.accent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .mailCard(padding: 24)
    }

    private func allClearCard(windowHours: Int) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(MailTheme.successGreen)
            Text("\(GlancePresentation.rangeLabel(hours: windowHours))没有未读邮件")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
            Button("重新整理") {
                Task { await refreshOnline(windowHours: windowHours) }
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(MailTheme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                MailTheme.accentSoft,
                in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
            )
            .buttonStyle(.plain)
            .disabled(isRunning)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .mailCard(padding: 16)
    }

    // MARK: - Bottom Bar

    private var classicGlanceBottomBar: some View {
        HStack {
            if let onOpenFocusInbox {
                Button(action: onOpenFocusInbox) {
                    HStack(spacing: 5) {
                        Image(systemName: "tray.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("焦点收件")
                            .font(.system(size: 13, weight: .semibold))
                        if app.syncEngine.counts.focusUnread > 0 {
                            Text("\(app.syncEngine.counts.focusUnread)")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(MailTheme.accentSoft, in: Capsule())
                        }
                    }
                    .foregroundStyle(MailTheme.accent)
                }
            } else {
                Color.clear
                    .frame(width: 24, height: 20)
            }

            Spacer()

            VStack(spacing: 1) {
                if isRunning {
                    Text("AI 正在整理速览…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.digestPurple)
                } else if let synced = response?.state.lastSucceededAt ?? response?.state.updatedAt {
                    Text("更新于 \(DateFormatting.shortListTimestamp(synced))")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.secondaryInk)
                } else {
                    Text("下拉刷新速览")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                }

                if app.syncEngine.openGlanceTodosCount > 0 {
                    Text("\(app.syncEngine.openGlanceTodosCount) 项待办未处理")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
            }

            Spacer()

            Button {
                app.presentNewCompose()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17.5, weight: .medium))
                    .foregroundStyle(MailTheme.accent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .mailBottomBarChrome()
    }

    // MARK: - Actions

    private func jump(to anchor: GlanceSectionAnchor, proxy: ScrollViewProxy) {
        if anchor == .low {
            isLowExpanded = true
        }
        if horizontalSizeClass == .compact {
            mobileTab = (anchor == .todos) ? .todos : .report
        }
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(anchor, anchor: .top)
            }
        }
    }

    private func refreshOnline(windowHours: Int?) async {
        guard app.session.isAuthenticated, !isRunning else { return }
        if let windowHours {
            pendingHours = windowHours
        }
        defer { pendingHours = nil }
        do {
            _ = try await app.syncEngine.triggerGlanceRefresh(windowHours: windowHours)
            app.showToast("已更新 AI 速览")
        } catch {
            app.showToast("刷新失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func patchTodo(
        _ todo: V1GlanceTodoDTO,
        status: GlanceTodoStatus,
        markMessagesRead: Bool
    ) async {
        guard updatingTodoId == nil else { return }
        updatingTodoId = todo.id
        defer { updatingTodoId = nil }
        do {
            let res = try await app.syncEngine.patchGlanceTodo(
                id: todo.id,
                status: status,
                markMessagesRead: markMessagesRead
            )
            if res.markedReadCount > 0 {
                app.showToast("已完成待办并标为已读（\(res.markedReadCount) 封）")
            } else if status == .done && !markMessagesRead {
                let targetSources = res.todo.sources.isEmpty ? todo.sources : res.todo.sources
                let unreadIds = targetSources.filter { !$0.isRead }.map(\.id)
                if !unreadIds.isEmpty {
                    app.showToast(
                        "已完成待办",
                        actionTitle: "标关联 \(unreadIds.count) 封已读"
                    ) {
                        Task {
                            await runBatch(
                                ids: unreadIds,
                                op: .markRead,
                                successToast: "已将关联邮件标为已读"
                            )
                        }
                    }
                } else {
                    app.showToast("已完成待办")
                }
            } else if status == .dismissed {
                app.showToast("已忽略待办")
            } else {
                app.showToast("已恢复待办")
            }
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }

    private func runBatch(ids: [String], op: BatchOp, successToast: String) async {
        guard !ids.isEmpty, !isBatchPending else { return }
        isBatchPending = true
        defer { isBatchPending = false }
        do {
            let count = try await app.syncEngine.applyGlanceBatch(ids: ids, op: op)
            if count > 0 {
                app.showToast(successToast)
            }
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }

    private func handleOTPCopied(otp: String, singleMessageId: String?) {
        if let singleMessageId,
           let msg = try? app.database.fetchMessage(id: singleMessageId) {
            app.handleOTPCopied(code: otp, for: msg)
        } else {
            app.showToast("已复制验证码 \(otp)")
        }
    }

    private func tonightDate() -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 20
        comps.minute = 0
        let target = Calendar.current.date(from: comps) ?? Date().addingTimeInterval(4 * 3600)
        return target > Date() ? target : Date().addingTimeInterval(3 * 3600)
    }

    private func tomorrowMorningDate() -> Date {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        comps.hour = 9
        comps.minute = 0
        return Calendar.current.date(from: comps) ?? tomorrow
    }

    private func applySnooze(ids: [String], date: Date) {
        guard !ids.isEmpty, !isBatchPending else { return }
        isBatchPending = true
        Task {
            defer { isBatchPending = false }
            do {
                try await app.syncEngine.snoozeMessages(ids: ids, until: date)
                app.showToast("已设置稍后提醒")
            } catch {
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }
}
