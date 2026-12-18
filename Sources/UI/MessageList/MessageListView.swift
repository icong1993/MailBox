import SwiftUI

struct MessageListView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    let destination: MailboxDestination
    @Binding var selectedMessage: MessageEntity?
    var onOpenMessage: ((MessageEntity) -> Void)? = nil
    var onOpenGlance: (() -> Void)? = nil

    @State private var messages: [MessageEntity] = []
    @State private var clockNow: Date = Date()
    @State private var searchText: String = ""
    @State private var unreadOnly: Bool = false
    @State private var selectedCategory: MailCategory? = nil
    @State private var isEditing: Bool = false
    @State private var multiSelectedIds: Set<String> = []
    @State private var feedbackTarget: MessageEntity? = nil
    @State private var snoozeTarget: MessageEntity? = nil
    @State private var senderFilterAddress: String? = nil
    @State private var senderFilterLabel: String? = nil

    private var baseViewKind: MailboxViewKind {
        switch destination {
        case .view(let kind): return kind
        case .keyInfoOnly, .origin: return .all
        case .drafts, .glance: return .all
        }
    }

    private var originFilter: ForwardOrigin? {
        if case .origin(let origin) = destination { return origin }
        return nil
    }

    private var keyInfoOnly: Bool {
        if case .keyInfoOnly = destination { return true }
        return false
    }

    private var navigationTitleText: String {
        switch destination {
        case .view(let kind): return kind.title
        case .keyInfoOnly: return "验证码与待办"
        case .origin(let origin): return origin.displayName
        case .drafts: return "草稿箱"
        case .glance: return "AI 速览"
        }
    }

    private let quickCategories: [MailCategory] = [
        .verification, .actionRequired, .personal, .transaction, .notification, .newsletter, .promotion
    ]

    private var hasActiveFilter: Bool {
        selectedCategory != nil
            || unreadOnly
            || senderFilterAddress != nil
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasFreshOTPMessages: Bool {
        messages.contains { $0.urgencyState(now: clockNow).hasFreshOTP }
    }

    private var shouldTickFreshOTP: Bool {
        hasFreshOTPMessages && scenePhase == .active
    }

    var body: some View {
        observedMessageList
            .sheet(item: $feedbackTarget) { msg in
                FeedbackRuleSheet(message: msg)
            }
            .confirmationDialog("稍后提醒", isPresented: Binding(
                get: { snoozeTarget != nil },
                set: { if !$0 { snoozeTarget = nil } }
            ), presenting: snoozeTarget) { msg in
                Button("3 小时后") { applySnooze(msg, hours: 3) }
                Button("今晚 20:00") { applySnoozeTonight(msg) }
                Button("明天早上 09:00") { applySnoozeTomorrowMorning(msg) }
                if msg.snoozedUntil != nil {
                    Button("取消提醒") { applySnooze(msg, date: nil) }
                }
                Button("取消", role: .cancel) {}
            }
    }

    private var observedMessageList: some View {
        messageListContent
            .onAppear { reloadMessages() }
            .task(id: shouldTickFreshOTP) {
                await runFreshOTPClockLoop()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    clockNow = Date()
                }
            }
            .onChange(of: app.syncEngine.dataRevision) { _, _ in reloadMessages() }
            .onChange(of: searchText) { _, _ in reloadMessages() }
            .onChange(of: unreadOnly) { _, _ in reloadMessages() }
            .onChange(of: selectedCategory) { _, _ in reloadMessages() }
            .onChange(of: senderFilterAddress) { _, _ in reloadMessages() }
            .onChange(of: destination) { _, _ in
                selectedCategory = nil
                unreadOnly = false
                senderFilterAddress = nil
                senderFilterLabel = nil
                reloadMessages()
            }
    }

    private var messageListContent: some View {
        List(selection: isEditing ? $multiSelectedIds : .constant(Set<String>())) {
            glanceMiniBarRow

            categoryStrip
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(MailTheme.canvas)
                .selectionDisabled(true)

            if let senderAddress = senderFilterAddress {
                senderFilterBanner(label: senderFilterLabel ?? senderAddress, address: senderAddress)
                    .listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 6, trailing: 14))
                    .listRowSeparator(.hidden)
                    .listRowBackground(MailTheme.canvas)
                    .selectionDisabled(true)
            }

            ForEach(messages) { msg in
                rowContainer(for: msg)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(messages.isEmpty ? MailTheme.canvas : MailTheme.surface)
        .environment(\.editMode, .constant(isEditing ? .active : .inactive))
        .refreshable {
            await app.syncEngine.syncNow()
            reloadMessages()
        }
        .overlay(alignment: .center) {
            if messages.isEmpty {
                emptyStateView
            }
        }
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索主题、发件人、摘要或验证码")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "完成" : "选择") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isEditing.toggle()
                        if !isEditing { multiSelectedIds.removeAll() }
                    }
                }
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(MailTheme.secondaryInk)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isEditing {
                batchActionBar
            } else {
                classicListBottomBar
            }
        }
    }

    @ViewBuilder
    private func rowContainer(for msg: MessageEntity) -> some View {
        let origin = ForwardOrigin.detect(
            toAddress: msg.toAddress,
            gmailAlias: app.session.gmailAlias,
            outlookAlias: app.session.outlookAlias,
            neteaseAlias: app.session.neteaseAlias
        )
        let row = MessageRowView(
            message: msg,
            threadCount: app.syncEngine.threadCounts[msg.threadId] ?? 1,
            origin: origin,
            now: clockNow,
            onCopied: { text in app.showToast(text) },
            onOTPCopied: { otp in app.handleOTPCopied(code: otp, for: msg) }
        )

        Group {
            if isEditing {
                row
            } else {
                row
                    .onTapGesture {
                        if let onOpenMessage {
                            onOpenMessage(msg)
                        } else {
                            selectedMessage = msg
                        }
                    }
            }
        }
        .listRowBackground(selectedMessage?.id == msg.id ? MailTheme.selectedRowBg : MailTheme.surface)
        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 14))
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 74 }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                Task { try? await app.syncEngine.toggleRead(msg) }
            } label: {
                Label(msg.isRead ? "标为未读" : "标为已读", systemImage: msg.isRead ? "envelope.badge.fill" : "envelope.open.fill")
            }
            .tint(MailTheme.unreadBlue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                Task {
                    try? await app.syncEngine.deleteMessage(msg)
                    if selectedMessage?.id == msg.id { selectedMessage = nil }
                }
            } label: {
                Label("删除", systemImage: "trash.fill")
            }

            Button {
                Task {
                    try? await app.syncEngine.toggleArchive(msg)
                    app.showToast(msg.archivedAt == nil ? "已归档" : "已移回收件箱")
                }
            } label: {
                Label(msg.archivedAt == nil ? "归档" : "移回", systemImage: "archivebox.fill")
            }
            .tint(MailTheme.digestPurple)

            Button {
                Task { try? await app.syncEngine.toggleStar(msg) }
            } label: {
                Label(msg.isStarred ? "取消旗标" : "旗标", systemImage: msg.isStarred ? "flag.slash.fill" : "flag.fill")
            }
            .tint(MailTheme.flagOrange)
        }
        .contextMenu {
            Button {
                app.presentReply(to: msg)
            } label: {
                Label("回复", systemImage: "arrowshape.turn.up.left")
            }
            Button {
                Task { try? await app.syncEngine.toggleRead(msg) }
            } label: {
                Label(msg.isRead ? "标为未读" : "标为已读", systemImage: msg.isRead ? "envelope.badge" : "envelope.open")
            }
            Button {
                Task { try? await app.syncEngine.toggleStar(msg) }
            } label: {
                Label(msg.isStarred ? "移除旗标" : "添加旗标", systemImage: "flag")
            }
            Button {
                snoozeTarget = msg
            } label: {
                Label("稍后提醒", systemImage: "clock")
            }
            Button {
                feedbackTarget = msg
            } label: {
                Label("纠正 AI 分类 / 建规则", systemImage: "sparkles")
            }
            Button {
                senderFilterAddress = msg.fromAddress
                senderFilterLabel = msg.senderDisplayName
            } label: {
                Label("查看该发件人全部邮件", systemImage: "person.text.rectangle")
            }
            Divider()
            Button(role: .destructive) {
                Task { try? await app.syncEngine.deleteMessage(msg) }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var shouldShowGlanceMiniBar: Bool {
        guard !isEditing,
              onOpenGlance != nil,
              senderFilterAddress == nil,
              searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        switch destination {
        case .view(.focus), .view(.inbox), .view(.all):
            break
        default:
            return false
        }
        return GlancePresentation.miniBarMode(
            response: app.syncEngine.glance,
            isRefreshing: app.syncEngine.isGlanceRunning,
            fallbackUnreadCount: app.syncEngine.counts.totalUnread
        ) != .hidden
    }

    @ViewBuilder
    private var glanceMiniBarRow: some View {
        if shouldShowGlanceMiniBar, let onOpenGlance {
            GlanceMiniBar(
                glance: app.syncEngine.glance,
                isRefreshing: app.syncEngine.isGlanceRunning,
                fallbackUnreadCount: app.syncEngine.counts.totalUnread,
                onOpenGlance: onOpenGlance
            )
            .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 2, trailing: 14))
            .listRowSeparator(.hidden)
            .listRowBackground(MailTheme.canvas)
            .selectionDisabled(true)
        }
    }

    /// 经典平铺式顶部分类条（融入主列表，避免与下拉刷新脱离）
    private var categoryStrip: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    categoryChip(
                        title: "全部",
                        icon: "tray.full",
                        isSelected: selectedCategory == nil
                    ) {
                        selectedCategory = nil
                    }
                    ForEach(quickCategories, id: \.self) { cat in
                        categoryChip(
                            title: cat.displayName,
                            icon: cat.systemImage,
                            isSelected: selectedCategory == cat
                        ) {
                            selectedCategory = (selectedCategory == cat) ? nil : cat
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }

            if !messages.isEmpty {
                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)
            }
        }
        .background(MailTheme.canvas)
    }

    private func categoryChip(
        title: String,
        icon: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
            }
            .padding(.horizontal, 10)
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
    }

    private var emptyStateView: some View {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let iconName: String = {
            if !trimmedSearch.isEmpty { return "magnifyingglass" }
            if selectedCategory != nil || unreadOnly { return "line.3.horizontal.decrease" }
            return "tray"
        }()
        let titleText: String = {
            if !trimmedSearch.isEmpty { return "未找到匹配「\(trimmedSearch)」的邮件" }
            if hasActiveFilter { return "没有符合筛选条件的邮件" }
            return "\(navigationTitleText)暂无邮件"
        }()
        let subtitleText: String = {
            if !trimmedSearch.isEmpty { return "可以尝试更换关键词或清除筛选条件" }
            if hasActiveFilter { return "当前分类或未读筛选下没有结果" }
            return "下拉页面可立即向服务端同步最新邮件"
        }()

        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(MailTheme.surface)
                    .frame(width: 60, height: 60)
                    .overlay(Circle().stroke(MailTheme.divider, lineWidth: 1))
                Image(systemName: iconName)
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(MailTheme.tertiaryInk)
            }

            VStack(spacing: 4) {
                Text(titleText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(MailTheme.ink)
                    .multilineTextAlignment(.center)
                Text(subtitleText)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .multilineTextAlignment(.center)
            }

            if hasActiveFilter {
                Button {
                    selectedCategory = nil
                    unreadOnly = false
                    senderFilterAddress = nil
                    senderFilterLabel = nil
                    searchText = ""
                } label: {
                    Text("清除筛选")
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            MailTheme.surface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(MailTheme.accent)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 28)
        .allowsHitTesting(hasActiveFilter)
    }

    private var classicListBottomBar: some View {
        HStack {
            Button {
                unreadOnly.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: unreadOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 18))
                    if unreadOnly {
                        Text("未读")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .foregroundStyle(unreadOnly ? MailTheme.accent : MailTheme.secondaryInk)
            }

            Spacer()

            VStack(spacing: 1) {
                if app.syncEngine.isReplayingMutations {
                    Text("正在同步离线更改…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.accent)
                } else if app.syncEngine.isSyncing {
                    Text("正在同步…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                } else if let synced = app.syncEngine.lastSyncedAt {
                    Text("更新于 \(synced.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.secondaryInk)
                } else {
                    Text("共 \(messages.count) 封")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                if app.syncEngine.pendingMutationsCount > 0 {
                    Text("待同步 \(app.syncEngine.pendingMutationsCount) 项更改")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.flagOrange)
                } else if unreadOnly {
                    Text("筛选条件：仅未读（\(messages.count)）")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.accent)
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

    private var batchActionBar: some View {
        HStack {
            Button("标为已读") { runBatch(.markRead) }
                .disabled(multiSelectedIds.isEmpty)
            Spacer()
            Button("归档") { runBatch(.archive) }
                .disabled(multiSelectedIds.isEmpty)
            Spacer()
            Button("删除", role: .destructive) { runBatch(.delete) }
                .disabled(multiSelectedIds.isEmpty)
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .mailBottomBarChrome()
    }

    private func senderFilterBanner(label: String, address: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "person.text.rectangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MailTheme.accent)

            VStack(alignment: .leading, spacing: 1) {
                Text("发件人：\(label)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MailTheme.ink)
                    .lineLimit(1)
                if SenderDisplayFormatter.shouldShowAddressSubtitle(displayName: label, fromAddress: address) {
                    Text(address)
                        .font(.system(size: 11.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button("清除") {
                senderFilterAddress = nil
                senderFilterLabel = nil
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(MailTheme.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    @MainActor
    private func runFreshOTPClockLoop() async {
        guard shouldTickFreshOTP else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(30))
            if Task.isCancelled { break }
            clockNow = Date()
        }
    }

    private func reloadMessages() {
        clockNow = Date()
        let activeSender = senderFilterAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteringBySender = !(activeSender?.isEmpty ?? true)
        messages = (try? app.database.fetchMessages(
            view: filteringBySender ? .all : baseViewKind,
            categoryFilter: selectedCategory,
            unreadOnly: unreadOnly,
            keyInfoOnly: filteringBySender ? false : keyInfoOnly,
            originFilter: filteringBySender ? nil : originFilter,
            senderFilter: activeSender,
            gmailAlias: app.session.gmailAlias,
            outlookAlias: app.session.outlookAlias,
            neteaseAlias: app.session.neteaseAlias,
            searchQuery: searchText
        )) ?? []
    }

    private func runBatch(_ op: BatchOp) {
        let ids = Array(multiSelectedIds)
        Task {
            do {
                try await app.syncEngine.performBatch(ids: ids, op: op)
                multiSelectedIds.removeAll()
                isEditing = false
                reloadMessages()
                app.showToast("已批量处理 \(ids.count) 封邮件")
            } catch {
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    private func applySnooze(_ msg: MessageEntity, hours: Int) {
        applySnooze(msg, date: Date().addingTimeInterval(TimeInterval(hours * 3600)))
    }

    private func applySnoozeTonight(_ msg: MessageEntity) {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 20
        comps.minute = 0
        let target = Calendar.current.date(from: comps) ?? Date().addingTimeInterval(4 * 3600)
        applySnooze(msg, date: target > Date() ? target : Date().addingTimeInterval(3 * 3600))
    }

    private func applySnoozeTomorrowMorning(_ msg: MessageEntity) {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        comps.hour = 9
        comps.minute = 0
        applySnooze(msg, date: Calendar.current.date(from: comps) ?? tomorrow)
    }

    private func applySnooze(_ msg: MessageEntity, date: Date?) {
        Task {
            do {
                try await app.syncEngine.snooze(msg, until: date)
                app.showToast(date == nil ? "已取消提醒" : "已设置稍后提醒")
            } catch {
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }
}
