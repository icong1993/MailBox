import SwiftUI

struct RootView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedDestination: MailboxDestination? = .view(.focus)
    @State private var selectedMessage: MessageEntity? = nil
    @State private var selectedDigestId: String? = nil
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var compactPath = NavigationPath([MailboxDestination.view(.focus)])

    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                NavigationStack(path: $compactPath) {
                    MailboxesView()
                        .navigationDestination(for: MailboxDestination.self) { dest in
                            compactDestinationView(for: dest)
                        }
                        .navigationDestination(for: DigestDetailRoute.self) { route in
                            DigestDetailView(digestId: route.id, titleHint: route.titleHint) { messageId in
                                Task { await openMessageFromDigest(id: messageId) }
                            }
                        }
                        .navigationDestination(for: MessageEntity.self) { msg in
                            ThreadDetailView(initialMessage: msg, database: app.database) {
                                if !compactPath.isEmpty {
                                    compactPath.removeLast()
                                }
                            }
                        }
                }
            } else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    MailboxesView(selection: $selectedDestination)
                } content: {
                    if let dest = selectedDestination {
                        splitContentView(for: dest)
                    } else {
                        MessageListView(destination: .view(.focus), selectedMessage: $selectedMessage)
                    }
                } detail: {
                    if let msg = selectedMessage {
                        ThreadDetailView(initialMessage: msg, database: app.database) {
                            selectedMessage = nil
                        }
                        .id(msg.id)
                    } else if selectedDestination == .digestHistory, let digestId = selectedDigestId {
                        DigestDetailView(digestId: digestId) { messageId in
                            Task { await openMessageFromDigest(id: messageId) }
                        }
                        .id(digestId)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: selectedDestination == .digestHistory ? "sun.horizon" : "envelope.open")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(MailTheme.tertiaryInk)
                            Text(selectedDestination == .digestHistory ? "选择一期早报开始阅读" : "选择一封邮件开始阅读")
                                .font(.system(size: 16))
                                .foregroundStyle(MailTheme.secondaryInk)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(MailTheme.canvas)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .tint(MailTheme.accent)
        .onAppear {
            triggerDeepLinkIfNeeded()
            triggerDigestDeepLinkIfNeeded()
            triggerDestinationDeepLinkIfNeeded()
        }
        .onChange(of: app.pendingDeepLinkMessageId) { _, _ in
            triggerDeepLinkIfNeeded()
        }
        .onChange(of: app.pendingDeepLinkDigestId) { _, _ in
            triggerDigestDeepLinkIfNeeded()
        }
        .onChange(of: app.pendingDeepLinkDestination) { _, _ in
            triggerDestinationDeepLinkIfNeeded()
        }
    }

    private func triggerDeepLinkIfNeeded() {
        guard let messageId = app.pendingDeepLinkMessageId else { return }
        app.pendingDeepLinkMessageId = nil
        Task { await openDeepLinkedMessage(id: messageId) }
    }

    private func triggerDigestDeepLinkIfNeeded() {
        guard let digestId = app.pendingDeepLinkDigestId else { return }
        app.pendingDeepLinkDigestId = nil
        if horizontalSizeClass == .compact {
            var nextPath = NavigationPath()
            nextPath.append(MailboxDestination.digestHistory)
            nextPath.append(DigestDetailRoute(id: digestId, titleHint: nil))
            compactPath = nextPath
        } else {
            selectedDestination = .digestHistory
            selectedMessage = nil
            selectedDigestId = digestId
        }
    }

    private func triggerDestinationDeepLinkIfNeeded() {
        guard let dest = app.pendingDeepLinkDestination else { return }
        app.pendingDeepLinkDestination = nil
        if horizontalSizeClass == .compact {
            compactPath = NavigationPath([dest])
        } else {
            selectedDestination = dest
            selectedMessage = nil
            if dest != .digestHistory {
                selectedDigestId = nil
            }
        }
    }

    @MainActor
    private func resolveMessageById(id messageId: String) async -> MessageEntity? {
        if let local = try? app.database.fetchMessage(id: messageId) {
            return local
        }
        if app.session.isAuthenticated,
           let detail = try? await app.session.client.fetchMessageDetail(id: messageId) {
            let entity = MessageEntity(from: detail)
            try? app.database.upsertMessage(entity)
            app.syncEngine.reloadLocalMetrics()
            return entity
        }
        return nil
    }

    @MainActor
    private func openDeepLinkedMessage(id messageId: String) async {
        guard let msg = await resolveMessageById(id: messageId) else {
            app.showToast("未找到对应邮件", isError: true)
            return
        }

        if horizontalSizeClass == .compact {
            var nextPath = NavigationPath()
            nextPath.append(MailboxDestination.view(.focus))
            nextPath.append(msg)
            compactPath = nextPath
        } else {
            selectedDestination = .view(.focus)
            selectedDigestId = nil
            selectedMessage = msg
        }
    }

    @MainActor
    private func openMessageFromDigest(id messageId: String) async {
        guard let msg = await resolveMessageById(id: messageId) else {
            app.showToast("该邮件原文已过期清理，当前早报保留了完整摘要", isError: false)
            return
        }

        if horizontalSizeClass == .compact {
            compactPath.append(msg)
        } else {
            selectedMessage = msg
        }
    }

    @ViewBuilder
    private func compactDestinationView(for dest: MailboxDestination) -> some View {
        switch dest {
        case .drafts:
            DraftsListView()
        case .digestQueue:
            DigestQueueView(selectedMessage: .constant(nil)) { msg in
                compactPath.append(msg)
            }
        case .digestHistory:
            DigestHistoryView(
                selectedDigestId: .constant(nil),
                onOpenQueue: { compactPath.append(MailboxDestination.digestQueue) },
                onOpenDigest: { route in compactPath.append(route) }
            )
        default:
            MessageListView(destination: dest, selectedMessage: .constant(nil)) { msg in
                compactPath.append(msg)
            }
        }
    }

    @ViewBuilder
    private func splitContentView(for dest: MailboxDestination) -> some View {
        switch dest {
        case .drafts:
            DraftsListView()
        case .digestQueue:
            DigestQueueView(selectedMessage: $selectedMessage)
        case .digestHistory:
            DigestHistoryView(
                selectedDigestId: Binding(
                    get: { selectedDigestId },
                    set: { newId in
                        selectedMessage = nil
                        selectedDigestId = newId
                    }
                ),
                onOpenQueue: { selectedDestination = .digestQueue }
            )
        default:
            MessageListView(destination: dest, selectedMessage: $selectedMessage)
        }
    }
}
