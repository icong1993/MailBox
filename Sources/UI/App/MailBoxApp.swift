import Observation
import SwiftUI

@MainActor
@Observable
final class AppContainer {
    let database: MailDatabase
    let session: SessionManager
    let syncEngine: SyncEngine
    let outbox: OutboxQueue
    let backgroundSync: BackgroundSyncManager

    var activeCompose: ComposeModel? = nil
    var minimizedDraft: ComposeModel? = nil
    var pendingDeepLinkMessageId: String? = nil
    var pendingDeepLinkDestination: MailboxDestination? = nil
    var isSettingsPresented: Bool = false

    var toastMessage: String? = nil
    var toastIsError: Bool = false
    var toastActionTitle: String? = nil
    private var toastAction: (() -> Void)? = nil
    private var toastTask: Task<Void, Never>?
    private let minimizedDraftDefaultsKey = "mailbox.minimized_draft_v1"

#if DEBUG
    let screenshotScreen: ScreenshotScreen?
    let screenshotFeaturedMessage: MessageEntity?
#endif

    var isScreenshotDemo: Bool {
        #if DEBUG
        return screenshotScreen != nil
        #else
        return false
        #endif
    }

    init() {
#if DEBUG
        if let config = ScreenshotLaunchConfig.current {
            let demoDB = try! MailDatabase(path: nil)
            let featured = ScreenshotFixture.seed(database: demoDB)
            let demoSession = SessionManager(screenshotDemo: true)
            self.database = demoDB
            self.session = demoSession
            self.syncEngine = SyncEngine(database: demoDB, session: demoSession, enableNetworkMonitor: false)
            self.outbox = OutboxQueue()
            self.backgroundSync = BackgroundSyncManager()
            self.screenshotScreen = config.screen
            self.screenshotFeaturedMessage = featured
            self.syncEngine.reloadLocalMetrics()
            return
        }
        self.screenshotScreen = nil
        self.screenshotFeaturedMessage = nil
#endif

        let db: MailDatabase
        do {
            let url = try MailDatabase.defaultDatabaseURL()
            db = try MailDatabase(path: url.path)
        } catch {
            db = try! MailDatabase(path: nil)
        }
        self.database = db
        self.session = SessionManager()
        self.syncEngine = SyncEngine(database: db, session: session)
        self.outbox = OutboxQueue()
        self.backgroundSync = BackgroundSyncManager()

        backgroundSync.attach(syncEngine: syncEngine)
        backgroundSync.onOpenMessage = { [weak self] messageId in
            self?.pendingDeepLinkMessageId = messageId
        }
        backgroundSync.registerBackgroundTask()

        if let data = UserDefaults.standard.data(forKey: minimizedDraftDefaultsKey),
           let restored = try? JSONDecoder().decode(ComposeModel.self, from: data) {
            self.minimizedDraft = restored
        }

        outbox.onSent = { [weak self] sentMsg in
            guard let self else { return }
            try? self.database.upsertMessage(MessageEntity(from: sentMsg))
            self.syncEngine.reloadLocalMetrics()
            self.showToast("邮件已发送")
        }
        outbox.onFailed = { [weak self] payload, error in
            guard let self else { return }
            let apiErr = error as? MailAPIError
            if apiErr?.isPlanRestricted == true {
                let hint = "当前 Cloudflare 账户未开通 Workers Paid 外部发件权限，仅允许向已验证地址发送；邮件内容已保留，可保存为草稿或开通 Workers Paid 后重试。"
                self.showToast("发信受限：仅支持已验证地址", isError: true)
                self.restoreFailedPayload(payload, planRestrictedNotice: hint)
            } else {
                self.showToast("发送失败：\(error.localizedDescription)", isError: true)
                self.restoreFailedPayload(payload)
            }
        }
        outbox.onUndone = { [weak self] payload in
            guard let self else { return }
            self.showToast("已撤销发送")
            self.restoreFailedPayload(payload)
        }
    }

    func showToast(
        _ message: String,
        isError: Bool = false,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            toastMessage = message
            toastIsError = isError
            toastActionTitle = actionTitle
            toastAction = onAction
        }
        let durationSeconds: Double = (actionTitle != nil && onAction != nil) ? 4.2 : 2.4
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationSeconds))
            if Task.isCancelled { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    self?.clearToast()
                }
            }
        }
    }

    func triggerToastAction() {
        let action = toastAction
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            clearToast()
        }
        action?()
    }

    private func clearToast() {
        toastMessage = nil
        toastIsError = false
        toastActionTitle = nil
        toastAction = nil
    }

    func presentNewCompose() {
        activeCompose = minimizedDraft ?? .empty()
        minimizedDraft = nil
        persistMinimizedDraft(nil)
    }

    func presentCompose(_ model: ComposeModel) {
        activeCompose = model
        minimizedDraft = nil
        persistMinimizedDraft(nil)
    }

    func presentReply(to msg: MessageEntity) {
        activeCompose = ComposeModel.reply(to: msg, openAi: false)
    }

    func presentAiReply(to msg: MessageEntity) {
        activeCompose = ComposeModel.reply(to: msg, openAi: true)
    }

    func presentForward(of msg: MessageEntity, originalText: String) {
        activeCompose = ComposeModel.forward(of: msg, originalText: originalText)
    }

    func minimizeActiveCompose() {
        minimizedDraft = activeCompose
        activeCompose = nil
        persistMinimizedDraft(minimizedDraft)
    }

    func resumeMinimizedDraft() {
        guard let draft = minimizedDraft else { return }
        activeCompose = draft
        minimizedDraft = nil
        persistMinimizedDraft(nil)
    }

    func clearMinimizedDraft() {
        minimizedDraft = nil
        persistMinimizedDraft(nil)
    }

    func handleComposeSheetDismissed() {
        guard let current = activeCompose else { return }
        activeCompose = nil
        if current.hasMeaningfulContent {
            minimizedDraft = current
            persistMinimizedDraft(current)
            showToast("草稿已暂存至草稿坞")
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard let deepLink = MailBoxDeepLink.parse(url) else { return }
        isSettingsPresented = false
        switch deepLink {
        case .home:
            showToast("已打开 MailBox")
        case .glance:
            pendingDeepLinkDestination = .glance
        case .message(let id):
            pendingDeepLinkMessageId = id
        }
    }

    func scheduleSend(request: V1SendMailRequest, draftId: String?) {
        outbox.scheduleSend(
            request: request,
            draftId: draftId,
            delaySeconds: session.undoSendSeconds,
            client: session.client
        )
    }

    func handleOTPCopied(code: String, for message: MessageEntity) {
        let action = session.otpCopyAction
        let toast = SyncEngine.otpCopyToastMessage(code: code, for: message, action: action)
        showToast(toast)
        guard action != .copyOnly, !isScreenshotDemo else { return }
        Task {
            do {
                try await syncEngine.applyOTPCopyAction(for: message, action: action)
            } catch {
                showToast("状态更新失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    private func persistMinimizedDraft(_ draft: ComposeModel?) {
        guard !isScreenshotDemo else { return }
        if let draft, let encoded = try? JSONEncoder().encode(draft) {
            UserDefaults.standard.set(encoded, forKey: minimizedDraftDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: minimizedDraftDefaultsKey)
        }
    }

    private func restoreFailedPayload(_ payload: PendingSendPayload, planRestrictedNotice: String? = nil) {
        activeCompose = ComposeModel(
            id: payload.id,
            draftId: payload.draftId,
            replyToMessageId: payload.request.replyToMessageId,
            threadId: nil,
            fromAddress: payload.request.from?.address,
            fromName: payload.request.from?.name,
            toText: payload.request.to.map(\.address).joined(separator: ", "),
            ccText: (payload.request.cc ?? []).map(\.address).joined(separator: ", "),
            bccText: (payload.request.bcc ?? []).map(\.address).joined(separator: ", "),
            subject: payload.request.subject,
            bodyText: payload.request.textBody,
            attachments: [],
            openAiOnAppear: false,
            planRestrictedNotice: planRestrictedNotice
        )
    }
}

@main
struct MailBoxApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var app = AppContainer()

    init() {
        ClassicChrome.apply()
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                Group {
                    #if DEBUG
                    if let screen = app.screenshotScreen {
                        screenshotRootView(for: screen)
                    } else if app.session.isAuthenticated {
                        RootView(initialDestination: app.session.effectiveLaunchDestination)
                    } else {
                        PairingView()
                    }
                    #else
                    if app.session.isAuthenticated {
                        RootView(initialDestination: app.session.effectiveLaunchDestination)
                    } else {
                        PairingView()
                    }
                    #endif
                }

                VStack(spacing: 8) {
                    if let pending = app.outbox.pending {
                        UndoSendBar(
                            remainingSeconds: app.outbox.remainingSeconds,
                            recipientSummary: pending.request.to.map(\.address).joined(separator: ", "),
                            onUndo: { app.outbox.undoPending() },
                            onSendNow: { app.outbox.sendPendingNow(client: app.session.client) }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if let draft = app.minimizedDraft, app.activeCompose == nil {
                        minimizedDraftDock(draft)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 54)
            }
            .overlay(alignment: .top) {
                if let toast = app.toastMessage {
                    ToastBanner(
                        message: toast,
                        isError: app.toastIsError,
                        actionTitle: app.toastActionTitle,
                        onAction: { app.triggerToastAction() }
                    )
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(item: Binding(
                get: { app.activeCompose },
                set: { newValue in
                    if newValue == nil {
                        app.handleComposeSheetDismissed()
                    } else {
                        app.activeCompose = newValue
                    }
                }
            )) { item in
                ComposeView(
                    model: Binding(
                        get: { app.activeCompose ?? item },
                        set: { app.activeCompose = $0 }
                    ),
                    onClose: { app.activeCompose = nil },
                    onMinimize: { app.minimizeActiveCompose() }
                )
            }
            .environment(app)
            .onOpenURL { url in
                app.handleIncomingURL(url)
            }
            .onChange(of: scenePhase) { _, phase in
                guard !app.isScreenshotDemo else { return }
                switch phase {
                case .active:
                    if app.session.isAuthenticated {
                        Task {
                            await app.session.refreshProfile()
                            await app.syncEngine.syncNow()
                        }
                    }
                case .background:
                    if app.session.isAuthenticated {
                        app.backgroundSync.scheduleNextRefresh()
                    }
                default:
                    break
                }
            }
            .task {
                guard !app.isScreenshotDemo else { return }
                if app.session.isAuthenticated {
                    await app.session.refreshProfile()
                    await app.syncEngine.syncNow()
                }
            }
        }
    }

#if DEBUG
    @MainActor
    @ViewBuilder
    private func screenshotRootView(for screen: ScreenshotScreen) -> some View {
        switch screen {
        case .pairing:
            PairingView()
        case .mailboxes:
            NavigationStack {
                MailboxesView()
            }
            .tint(MailTheme.accent)
        case .glance:
            NavigationStack {
                GlanceView(onOpenMessageId: { _ in }, onOpenFocusInbox: {})
            }
            .tint(MailTheme.accent)
        case .list:
            NavigationStack {
                MessageListView(destination: .view(.focus), selectedMessage: .constant(nil))
            }
            .tint(MailTheme.accent)
        case .detail:
            NavigationStack {
                if let featured = app.screenshotFeaturedMessage {
                    ThreadDetailView(initialMessage: featured, database: app.database)
                }
            }
            .tint(MailTheme.accent)
        }
    }
#endif

    private func minimizedDraftDock(_ draft: ComposeModel) -> some View {
        Button {
            app.resumeMinimizedDraft()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(MailTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(draft.subject.isEmpty ? "未命名草稿" : draft.subject)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)
                    Text(draft.toText.isEmpty ? "点击继续编辑" : "致：\(draft.toText)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    app.clearMinimizedDraft()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MailTheme.tertiaryInk)
                        .padding(6)
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, 12)
            .padding(.vertical, 10)
            .background(
                MailTheme.elevatedSurface,
                in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
            )
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(MailTheme.accent)
                    .frame(width: 2.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                    .stroke(MailTheme.divider, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
    }
}
