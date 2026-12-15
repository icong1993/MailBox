import SwiftUI

struct RootView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedDestination: MailboxDestination?
    @State private var selectedMessage: MessageEntity? = nil
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var compactPath: NavigationPath
    @State private var glancePushedFromList: Bool = false

    init(initialDestination: LaunchDestination = .glance) {
        switch initialDestination {
        case .glance:
            _selectedDestination = State(initialValue: .glance)
            _compactPath = State(initialValue: NavigationPath([MailboxDestination.glance]))
        case .focus:
            _selectedDestination = State(initialValue: .view(.focus))
            _compactPath = State(initialValue: NavigationPath([MailboxDestination.view(.focus)]))
        case .mailboxes:
            _selectedDestination = State(initialValue: .glance)
            _compactPath = State(initialValue: NavigationPath())
        }
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                NavigationStack(path: $compactPath) {
                    MailboxesView()
                        .navigationDestination(for: MailboxDestination.self) { dest in
                            compactDestinationView(for: dest)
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
                        MessageListView(
                            destination: .view(.focus),
                            selectedMessage: $selectedMessage,
                            onOpenGlance: {
                                selectedDestination = .glance
                            }
                        )
                    }
                } detail: {
                    if let msg = selectedMessage {
                        ThreadDetailView(initialMessage: msg, database: app.database) {
                            selectedMessage = nil
                        }
                        .id(msg.id)
                    } else {
                        VStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(MailTheme.surface)
                                    .frame(width: 64, height: 64)
                                    .overlay(Circle().stroke(MailTheme.divider, lineWidth: 1))
                                Image(systemName: selectedDestination == .glance ? "sparkles" : "envelope.open")
                                    .font(.system(size: 26, weight: .light))
                                    .foregroundStyle(MailTheme.tertiaryInk)
                            }
                            Text(selectedDestination == .glance ? "选择一条速览邮件开始阅读" : "选择一封邮件开始阅读")
                                .font(.system(size: 15.5, weight: .medium))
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
            triggerDestinationDeepLinkIfNeeded()
        }
        .onChange(of: app.pendingDeepLinkMessageId) { _, _ in
            triggerDeepLinkIfNeeded()
        }
        .onChange(of: app.pendingDeepLinkDestination) { _, _ in
            triggerDestinationDeepLinkIfNeeded()
        }
        .onChange(of: compactPath.count) { _, newCount in
            if newCount <= 1 {
                glancePushedFromList = false
            }
        }
    }

    private func triggerDeepLinkIfNeeded() {
        guard let messageId = app.pendingDeepLinkMessageId else { return }
        app.pendingDeepLinkMessageId = nil
        Task { await openDeepLinkedMessage(id: messageId) }
    }

    private func triggerDestinationDeepLinkIfNeeded() {
        guard let dest = app.pendingDeepLinkDestination else { return }
        app.pendingDeepLinkDestination = nil
        glancePushedFromList = false
        if horizontalSizeClass == .compact {
            compactPath = NavigationPath([dest])
        } else {
            selectedDestination = dest
            selectedMessage = nil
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

        glancePushedFromList = false
        if horizontalSizeClass == .compact {
            var nextPath = NavigationPath()
            nextPath.append(MailboxDestination.view(.focus))
            nextPath.append(msg)
            compactPath = nextPath
        } else {
            selectedDestination = .view(.focus)
            selectedMessage = msg
        }
    }

    @MainActor
    private func openMessageFromGlance(id messageId: String) async {
        guard let msg = await resolveMessageById(id: messageId) else {
            app.showToast("该邮件已清理或暂不可用", isError: false)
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
        case .glance:
            GlanceView(
                onOpenMessageId: { messageId in
                    Task { await openMessageFromGlance(id: messageId) }
                },
                onOpenFocusInbox: glancePushedFromList ? nil : {
                    glancePushedFromList = false
                    compactPath = NavigationPath([MailboxDestination.view(.focus)])
                }
            )
        default:
            MessageListView(
                destination: dest,
                selectedMessage: .constant(nil),
                onOpenMessage: { msg in
                    compactPath.append(msg)
                },
                onOpenGlance: {
                    glancePushedFromList = true
                    compactPath.append(MailboxDestination.glance)
                }
            )
        }
    }

    @ViewBuilder
    private func splitContentView(for dest: MailboxDestination) -> some View {
        switch dest {
        case .drafts:
            DraftsListView()
        case .glance:
            GlanceView(
                onOpenMessageId: { messageId in
                    Task { await openMessageFromGlance(id: messageId) }
                },
                onOpenFocusInbox: {
                    selectedDestination = .view(.focus)
                }
            )
        default:
            MessageListView(
                destination: dest,
                selectedMessage: $selectedMessage,
                onOpenGlance: {
                    selectedDestination = .glance
                }
            )
        }
    }
}
