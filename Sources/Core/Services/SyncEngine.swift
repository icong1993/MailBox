import Foundation
import Network
import Observation

private final class NetworkPathWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "moe.cong.mailbox.netmonitor")

    init(onAvailable: @escaping @Sendable () -> Void) {
        monitor.pathUpdateHandler = { path in
            if path.status == .satisfied {
                onAvailable()
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

@MainActor
@Observable
final class SyncEngine {
    let database: MailDatabase
    let session: SessionManager

    private(set) var isSyncing: Bool = false
    private(set) var isReplayingMutations: Bool = false
    private(set) var pendingMutationsCount: Int = 0
    private(set) var lastSyncedAt: Date?
    private(set) var lastError: String?
    private(set) var counts: MailboxCounts = .zero
    private(set) var keyInfoUnreadCount: Int = 0
    private(set) var starredCount: Int = 0
    private(set) var draftsCount: Int = 0
    private(set) var openGlanceTodosCount: Int = 0
    private(set) var glance: V1GlanceResponse? = nil
    private(set) var isRefreshingGlance: Bool = false
    private(set) var glanceError: String? = nil
    private(set) var threadCounts: [String: Int] = [:]
    /// 数据版本号：数据库写入后自增，触发列表轻量重查
    private(set) var dataRevision: Int = 0

    var isGlanceRunning: Bool {
        isRefreshingGlance || glance?.state.status == .running
    }

    var glanceImportantCount: Int {
        glance?.state.report?.importantItems.count ?? 0
    }

    var glanceUnreadInWindow: Int {
        glance?.state.sourceCount ?? 0
    }

    private var networkWatcher: NetworkPathWatcher?
    private var locallyDeletedMessageIds: Set<String> = []

    init(database: MailDatabase, session: SessionManager, enableNetworkMonitor: Bool = true) {
        self.database = database
        self.session = session
        self.lastSyncedAt = try? database.lastSyncedAt()
        reloadLocalMetrics()

        if enableNetworkMonitor {
            self.networkWatcher = NetworkPathWatcher { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self,
                          self.session.isAuthenticated,
                          self.pendingMutationsCount > 0 else { return }
                    await self.replayPendingMutations()
                }
            }
        }
    }

    func reloadLocalMetrics() {
        if let local = try? database.fetchLocalCounts() {
            counts = local
        }
        keyInfoUnreadCount = (try? database.fetchKeyInfoUnreadCount()) ?? 0
        starredCount = (try? database.fetchStarredCount()) ?? 0
        if let rawGlance = try? database.fetchGlanceCache() {
            let referencedIds = GlancePresentation.referencedMessageIds(in: rawGlance)
            let localMap = (try? database.fetchMessages(ids: referencedIds)) ?? [:]
            let projected = GlancePresentation.project(
                rawGlance,
                localMessages: localMap,
                deletedIds: locallyDeletedMessageIds
            )
            glance = projected
            openGlanceTodosCount = GlancePresentation.openTodosCount(in: projected)
        } else {
            glance = nil
            openGlanceTodosCount = 0
        }
        pendingMutationsCount = (try? database.pendingMutationsCount()) ?? 0
        threadCounts = (try? database.threadCountsMap()) ?? [:]
        dataRevision += 1
    }

    private func reconcileDeletedIdsWithServerGlance(_ res: V1GlanceResponse) {
        locallyDeletedMessageIds = locallyDeletedMessageIds.filter { res.sources[$0] != nil }
    }

    func updateCachedGlance(_ response: V1GlanceResponse) {
        try? database.saveGlanceCache(response)
        reconcileDeletedIdsWithServerGlance(response)
        glanceError = nil
        reloadLocalMetrics()
    }

    func refreshGlanceStateOnly() async {
        guard session.isAuthenticated else { return }
        do {
            let res = try await session.client.fetchGlance()
            try? database.saveGlanceCache(res)
            reconcileDeletedIdsWithServerGlance(res)
            glanceError = nil
            reloadLocalMetrics()
        } catch let err as MailAPIError where err.isSessionEnded {
            session.handleSessionInvalidated(message: err.localizedDescription)
            glanceError = err.localizedDescription
        } catch {
            glanceError = error.localizedDescription
        }
    }

    @discardableResult
    func triggerGlanceRefresh(windowHours: Int? = nil) async throws -> V1GlanceResponse {
        if isRefreshingGlance, let existing = glance {
            return existing
        }
        isRefreshingGlance = true
        glanceError = nil
        defer { isRefreshingGlance = false }

        do {
            let res = try await session.client.refreshGlance(windowHours: windowHours)
            try? database.saveGlanceCache(res)
            reconcileDeletedIdsWithServerGlance(res)
            reloadLocalMetrics()
            return res
        } catch let err as MailAPIError where err.isSessionEnded {
            session.handleSessionInvalidated(message: err.localizedDescription)
            glanceError = err.localizedDescription
            throw err
        } catch {
            glanceError = error.localizedDescription
            throw error
        }
    }

    func patchGlanceTodo(
        id: String,
        status: GlanceTodoStatus,
        markMessagesRead: Bool
    ) async throws -> V1PatchGlanceTodoResponse {
        do {
            let res = try await session.client.patchGlanceTodo(
                id: id,
                status: status,
                markMessagesRead: markMessagesRead
            )
            if let current = glance {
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
                try? database.saveGlanceCache(updated)
            }
            if res.markedReadCount > 0 {
                for msgId in res.todo.sourceMessageIds {
                    if var localMsg = try? database.fetchMessage(id: msgId), !localMsg.isRead {
                        localMsg.isRead = true
                        try? database.upsertMessage(localMsg)
                    }
                }
            }
            glanceError = nil
            reloadLocalMetrics()

            if res.markedReadCount > 0 {
                Task { [weak self] in
                    await self?.syncNow()
                }
            } else {
                Task { [weak self] in
                    await self?.refreshGlanceStateOnly()
                }
            }
            return res
        } catch let err as MailAPIError where err.isSessionEnded {
            session.handleSessionInvalidated(message: err.localizedDescription)
            throw err
        }
    }

    @discardableResult
    func applyGlanceBatch(ids: [String], op: BatchOp) async throws -> Int {
        var seen = Set<String>()
        var uniqueIds: [String] = []
        for id in ids where !id.isEmpty {
            if seen.insert(id).inserted {
                uniqueIds.append(id)
            }
        }
        guard !uniqueIds.isEmpty else { return 0 }

        let previousMap = (try? database.fetchMessages(ids: uniqueIds)) ?? [:]
        let previousDeletedIds = locallyDeletedMessageIds
        let previousGlance = try? database.fetchGlanceCache()
        let nowIso = DateFormatting.toISO8601(Date())

        var mutatedRawGlance = previousGlance
        var didMutateRawGlance = false

        for id in uniqueIds {
            switch op {
            case .markRead:
                if var msg = previousMap[id] {
                    msg.isRead = true
                    try? database.upsertMessage(msg)
                } else if var cached = mutatedRawGlance, let src = cached.sources[id], !src.isRead {
                    var nextSources = cached.sources
                    nextSources[id] = V1GlanceSourcePreviewDTO(
                        id: src.id,
                        subject: src.subject,
                        fromAddress: src.fromAddress,
                        fromName: src.fromName,
                        receivedAt: src.receivedAt,
                        isRead: true,
                        action: src.action
                    )
                    mutatedRawGlance = V1GlanceResponse(
                        state: cached.state,
                        todos: cached.todos,
                        sources: nextSources,
                        config: cached.config
                    )
                    didMutateRawGlance = true
                }
            case .markUnread:
                if var msg = previousMap[id] {
                    msg.isRead = false
                    try? database.upsertMessage(msg)
                }
            case .star:
                if var msg = previousMap[id] {
                    msg.isStarred = true
                    try? database.upsertMessage(msg)
                }
            case .unstar:
                if var msg = previousMap[id] {
                    msg.isStarred = false
                    try? database.upsertMessage(msg)
                }
            case .archive:
                if var msg = previousMap[id] {
                    msg.archivedAt = nowIso
                    try? database.upsertMessage(msg)
                } else if var cached = mutatedRawGlance, let src = cached.sources[id], !src.isRead {
                    var nextSources = cached.sources
                    nextSources[id] = V1GlanceSourcePreviewDTO(
                        id: src.id,
                        subject: src.subject,
                        fromAddress: src.fromAddress,
                        fromName: src.fromName,
                        receivedAt: src.receivedAt,
                        isRead: true,
                        action: src.action
                    )
                    mutatedRawGlance = V1GlanceResponse(
                        state: cached.state,
                        todos: cached.todos,
                        sources: nextSources,
                        config: cached.config
                    )
                    didMutateRawGlance = true
                }
            case .unarchive:
                if var msg = previousMap[id] {
                    msg.archivedAt = nil
                    try? database.upsertMessage(msg)
                }
            case .delete:
                locallyDeletedMessageIds.insert(id)
                try? database.deleteMessages(ids: [id])
            }
        }
        if didMutateRawGlance, let mutatedRawGlance {
            try? database.saveGlanceCache(mutatedRawGlance)
        }
        reloadLocalMetrics()

        do {
            try await performBatch(ids: uniqueIds, op: op)
            if op == .delete && pendingMutationsCount == 0 && session.isAuthenticated {
                await refreshGlanceStateOnly()
            }
            return uniqueIds.count
        } catch {
            locallyDeletedMessageIds = previousDeletedIds
            for msg in previousMap.values {
                try? database.upsertMessage(msg)
            }
            if didMutateRawGlance, let previousGlance {
                try? database.saveGlanceCache(previousGlance)
            }
            reloadLocalMetrics()
            throw error
        }
    }

    func snoozeMessages(ids: [String], until date: Date?) async throws {
        var seen = Set<String>()
        var uniqueIds: [String] = []
        for id in ids where !id.isEmpty {
            if seen.insert(id).inserted {
                uniqueIds.append(id)
            }
        }
        guard !uniqueIds.isEmpty else { return }

        let iso = date.map { DateFormatting.toISO8601($0) }
        for id in uniqueIds {
            if let msg = try? database.fetchMessage(id: id) {
                try await snooze(msg, until: date)
            } else {
                do {
                    let updated = try await session.client.patchMessage(
                        id: id,
                        patch: V1PatchMessageRequest(snoozedUntil: .some(iso))
                    )
                    try? database.upsertMessage(MessageEntity(from: updated))
                    reloadLocalMetrics()
                } catch let err as MailAPIError where err.isSessionEnded {
                    session.handleSessionInvalidated(message: err.localizedDescription)
                    throw err
                }
            }
        }
        refreshGlanceIfAffected(messageIds: uniqueIds)
    }

    private func refreshGlanceIfAffected(messageIds: [String]) {
        guard session.isAuthenticated, !messageIds.isEmpty else { return }
        let target = (try? database.fetchGlanceCache()) ?? glance
        guard let target else { return }
        let affected = messageIds.contains { msgId in
            target.sources[msgId] != nil
                || target.todos.contains { $0.sourceMessageIds.contains(msgId) }
        }
        guard affected else { return }
        Task { [weak self] in
            await self?.refreshGlanceStateOnly()
        }
    }

    @discardableResult
    func replayPendingMutations() async -> Bool {
        guard session.isAuthenticated, !isReplayingMutations else {
            return pendingMutationsCount == 0
        }
        isReplayingMutations = true
        defer { isReplayingMutations = false }

        let queue = (try? database.fetchPendingMutations()) ?? []
        guard !queue.isEmpty else {
            reloadLocalMetrics()
            return true
        }

        for item in queue {
            guard let kind = item.mutationKind else {
                try? database.deletePendingMutation(id: item.id)
                continue
            }

            do {
                switch kind {
                case .patchRead:
                    let updated = try await session.client.patchMessage(
                        id: item.messageId,
                        patch: V1PatchMessageRequest(isRead: item.boolValue ?? true)
                    )
                    try database.deletePendingMutation(id: item.id)
                    if !((try? database.hasPendingMutations(messageId: item.messageId)) ?? false) {
                        try? database.upsertMessage(MessageEntity(from: updated))
                    }
                case .patchStar:
                    let updated = try await session.client.patchMessage(
                        id: item.messageId,
                        patch: V1PatchMessageRequest(isStarred: item.boolValue ?? true)
                    )
                    try database.deletePendingMutation(id: item.id)
                    if !((try? database.hasPendingMutations(messageId: item.messageId)) ?? false) {
                        try? database.upsertMessage(MessageEntity(from: updated))
                    }
                case .patchArchive:
                    let updated = try await session.client.patchMessage(
                        id: item.messageId,
                        patch: V1PatchMessageRequest(archived: item.boolValue ?? true)
                    )
                    try database.deletePendingMutation(id: item.id)
                    if !((try? database.hasPendingMutations(messageId: item.messageId)) ?? false) {
                        try? database.upsertMessage(MessageEntity(from: updated))
                    }
                case .patchSnooze:
                    let updated = try await session.client.patchMessage(
                        id: item.messageId,
                        patch: V1PatchMessageRequest(snoozedUntil: .some(item.stringValue))
                    )
                    try database.deletePendingMutation(id: item.id)
                    if !((try? database.hasPendingMutations(messageId: item.messageId)) ?? false) {
                        try? database.upsertMessage(MessageEntity(from: updated))
                    }
                case .delete:
                    _ = try await session.client.deleteMessage(id: item.messageId)
                    try database.deletePendingMutation(id: item.id)
                }
            } catch let err as MailAPIError where err.isSessionEnded {
                session.handleSessionInvalidated(message: err.localizedDescription)
                lastError = err.localizedDescription
                reloadLocalMetrics()
                return false
            } catch let err as MailAPIError where err.isRetryableOfflineError {
                try? database.recordPendingMutationFailure(id: item.id, error: err.localizedDescription)
                reloadLocalMetrics()
                return false
            } catch {
                // 4xx 等永久错误（例如服务端已不存在该邮件）直接出队避免卡死队列
                try? database.deletePendingMutation(id: item.id)
            }
        }

        reloadLocalMetrics()
        return pendingMutationsCount == 0
    }

    @discardableResult
    func syncNow(notifyNewImportant: Bool = false) async -> [MessageEntity] {
        guard session.isAuthenticated, !isSyncing else { return [] }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        _ = await replayPendingMutations()

        var newlyArrivedImportant: [MessageEntity] = []

        do {
            var afterSeq = (try? database.lastSyncSeq()) ?? 0
            let isInitialSync = (afterSeq == 0)
            var cursor: String? = nil
            var pages = 0

            while pages < 30 {
                pages += 1
                let page = try await session.client.syncMessages(afterSeq: afterSeq, cursor: cursor, limit: 100)

                if page.resyncRequired {
                    locallyDeletedMessageIds.removeAll()
                    try database.resetAllData()
                    afterSeq = 0
                    cursor = nil
                    continue
                }

                let entities = page.updated.map(MessageEntity.init(from:))
                if notifyNewImportant && !isInitialSync {
                    let candidates = entities.filter {
                        $0.messageDirection == .inbound
                        && $0.storedAction == .forward
                        && !$0.isRead
                        && $0.archivedAt == nil
                    }
                    newlyArrivedImportant.append(contentsOf: candidates)
                }

                try database.applySyncBatch(
                    updated: entities,
                    deletedIds: page.deletedIds,
                    newSeq: page.latestSeq
                )

                if let next = page.nextCursor, !next.isEmpty {
                    cursor = next
                } else {
                    break
                }
            }

            let now = Date()
            try? database.setLastSyncedAt(now)
            lastSyncedAt = now

            if let serverCounts = try? await session.client.fetchCounts() {
                counts = serverCounts
            }
            if let drafts = try? await session.client.listDrafts() {
                draftsCount = drafts.count
            }
            if let glance = try? await session.client.fetchGlance() {
                try? database.saveGlanceCache(glance)
                reconcileDeletedIdsWithServerGlance(glance)
                glanceError = nil
            }
            reloadLocalMetrics()
        } catch let err as MailAPIError where err.isSessionEnded {
            session.handleSessionInvalidated(message: err.localizedDescription)
            lastError = err.localizedDescription
        } catch {
            lastError = error.localizedDescription
        }

        return newlyArrivedImportant
    }

    // MARK: - Optimistic Mutations with Offline Queue

    func toggleRead(_ msg: MessageEntity) async throws {
        var optimistic = msg
        optimistic.isRead.toggle()
        try database.upsertMessage(optimistic)
        reloadLocalMetrics()

        do {
            let updated = try await session.client.patchMessage(
                id: msg.id,
                patch: V1PatchMessageRequest(isRead: optimistic.isRead)
            )
            try? database.clearPendingMutation(messageId: msg.id, kind: .patchRead)
            if !((try? database.hasPendingMutations(messageId: msg.id)) ?? false) {
                try database.upsertMessage(MessageEntity(from: updated))
            }
            reloadLocalMetrics()
            refreshGlanceIfAffected(messageIds: [msg.id])
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            try? database.enqueuePendingMutation(
                messageId: msg.id,
                kind: .patchRead,
                boolValue: optimistic.isRead,
                lastError: err.localizedDescription
            )
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    func markReadIfNeeded(_ msg: MessageEntity) async {
        guard !msg.isRead else { return }
        try? await toggleRead(msg)
    }

    func archiveAndMarkRead(_ msg: MessageEntity) async throws {
        let needRead = !msg.isRead
        let needArchive = (msg.archivedAt == nil)
        guard needRead || needArchive else { return }

        var optimistic = msg
        if needRead {
            optimistic.isRead = true
        }
        if needArchive {
            optimistic.archivedAt = DateFormatting.toISO8601(Date())
        }
        try database.upsertMessage(optimistic)
        reloadLocalMetrics()

        do {
            let updated = try await session.client.patchMessage(
                id: msg.id,
                patch: V1PatchMessageRequest(
                    isRead: needRead ? true : nil,
                    archived: needArchive ? true : nil
                )
            )
            if needRead {
                try? database.clearPendingMutation(messageId: msg.id, kind: .patchRead)
            }
            if needArchive {
                try? database.clearPendingMutation(messageId: msg.id, kind: .patchArchive)
            }
            if !((try? database.hasPendingMutations(messageId: msg.id)) ?? false) {
                try database.upsertMessage(MessageEntity(from: updated))
            }
            reloadLocalMetrics()
            refreshGlanceIfAffected(messageIds: [msg.id])
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            if needRead {
                try? database.enqueuePendingMutation(
                    messageId: msg.id,
                    kind: .patchRead,
                    boolValue: true,
                    lastError: err.localizedDescription
                )
            }
            if needArchive {
                try? database.enqueuePendingMutation(
                    messageId: msg.id,
                    kind: .patchArchive,
                    boolValue: true,
                    stringValue: optimistic.archivedAt,
                    lastError: err.localizedDescription
                )
            }
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    nonisolated static func otpCopyToastMessage(code: String, for msg: MessageEntity, action: OTPCopyAction) -> String {
        switch action {
        case .copyOnly:
            return "已复制验证码 \(code)"
        case .markRead:
            return msg.isRead ? "已复制验证码 \(code)" : "已复制验证码 \(code) · 已标为已读"
        case .archive:
            if msg.archivedAt == nil {
                return "已复制验证码 \(code) · 已归档"
            }
            if !msg.isRead {
                return "已复制验证码 \(code) · 已标为已读"
            }
            return "已复制验证码 \(code)"
        }
    }

    func applyOTPCopyAction(for msg: MessageEntity, action: OTPCopyAction) async throws {
        switch action {
        case .copyOnly:
            return
        case .markRead:
            guard !msg.isRead else { return }
            try await toggleRead(msg)
        case .archive:
            try await archiveAndMarkRead(msg)
        }
    }

    func toggleStar(_ msg: MessageEntity) async throws {
        var optimistic = msg
        optimistic.isStarred.toggle()
        try database.upsertMessage(optimistic)
        reloadLocalMetrics()

        do {
            let updated = try await session.client.patchMessage(
                id: msg.id,
                patch: V1PatchMessageRequest(isStarred: optimistic.isStarred)
            )
            try? database.clearPendingMutation(messageId: msg.id, kind: .patchStar)
            if !((try? database.hasPendingMutations(messageId: msg.id)) ?? false) {
                try database.upsertMessage(MessageEntity(from: updated))
            }
            reloadLocalMetrics()
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            try? database.enqueuePendingMutation(
                messageId: msg.id,
                kind: .patchStar,
                boolValue: optimistic.isStarred,
                lastError: err.localizedDescription
            )
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    func toggleArchive(_ msg: MessageEntity) async throws {
        let shouldArchive = (msg.archivedAt == nil)
        var optimistic = msg
        optimistic.archivedAt = shouldArchive ? DateFormatting.toISO8601(Date()) : nil
        try database.upsertMessage(optimistic)
        reloadLocalMetrics()

        do {
            let updated = try await session.client.patchMessage(
                id: msg.id,
                patch: V1PatchMessageRequest(archived: shouldArchive)
            )
            try? database.clearPendingMutation(messageId: msg.id, kind: .patchArchive)
            if !((try? database.hasPendingMutations(messageId: msg.id)) ?? false) {
                try database.upsertMessage(MessageEntity(from: updated))
            }
            reloadLocalMetrics()
            refreshGlanceIfAffected(messageIds: [msg.id])
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            try? database.enqueuePendingMutation(
                messageId: msg.id,
                kind: .patchArchive,
                boolValue: shouldArchive,
                stringValue: optimistic.archivedAt,
                lastError: err.localizedDescription
            )
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    func snooze(_ msg: MessageEntity, until date: Date?) async throws {
        let iso = date.map { DateFormatting.toISO8601($0) }
        var optimistic = msg
        optimistic.snoozedUntil = iso
        try database.upsertMessage(optimistic)
        reloadLocalMetrics()

        do {
            let updated = try await session.client.patchMessage(
                id: msg.id,
                patch: V1PatchMessageRequest(snoozedUntil: .some(iso))
            )
            try? database.clearPendingMutation(messageId: msg.id, kind: .patchSnooze)
            if !((try? database.hasPendingMutations(messageId: msg.id)) ?? false) {
                try database.upsertMessage(MessageEntity(from: updated))
            }
            reloadLocalMetrics()
            refreshGlanceIfAffected(messageIds: [msg.id])
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            try? database.enqueuePendingMutation(
                messageId: msg.id,
                kind: .patchSnooze,
                stringValue: iso,
                lastError: err.localizedDescription
            )
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    func deleteMessage(_ msg: MessageEntity) async throws {
        locallyDeletedMessageIds.insert(msg.id)
        try database.deleteMessages(ids: [msg.id])
        reloadLocalMetrics()

        do {
            _ = try await session.client.deleteMessage(id: msg.id)
            try? database.clearPendingMutation(messageId: msg.id)
            refreshGlanceIfAffected(messageIds: [msg.id])
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            try? database.enqueuePendingMutation(
                messageId: msg.id,
                kind: .delete,
                lastError: err.localizedDescription
            )
            reloadLocalMetrics()
        } catch {
            if let apiErr = error as? MailAPIError, apiErr.isSessionEnded {
                session.handleSessionInvalidated(message: apiErr.localizedDescription)
            }
            locallyDeletedMessageIds.remove(msg.id)
            try? database.upsertMessage(msg)
            reloadLocalMetrics()
            throw error
        }
    }

    func performBatch(ids: [String], op: BatchOp) async throws {
        guard !ids.isEmpty else { return }
        do {
            _ = try await session.client.batchMessages(ids: ids, op: op)
            for id in ids {
                try? database.clearPendingMutation(messageId: id)
            }
            if op == .delete {
                locallyDeletedMessageIds.formUnion(ids)
                try database.deleteMessages(ids: ids)
                reloadLocalMetrics()
            } else {
                await syncNow()
            }
        } catch let err as MailAPIError where err.isRetryableOfflineError {
            let nowIso = DateFormatting.toISO8601(Date())
            for id in ids {
                switch op {
                case .delete:
                    locallyDeletedMessageIds.insert(id)
                    try? database.deleteMessages(ids: [id])
                    try? database.enqueuePendingMutation(
                        messageId: id,
                        kind: .delete,
                        lastError: err.localizedDescription
                    )
                case .markRead, .markUnread:
                    if var msg = try? database.fetchMessage(id: id) {
                        msg.isRead = (op == .markRead)
                        try? database.upsertMessage(msg)
                        try? database.enqueuePendingMutation(
                            messageId: id,
                            kind: .patchRead,
                            boolValue: msg.isRead,
                            lastError: err.localizedDescription
                        )
                    }
                case .star, .unstar:
                    if var msg = try? database.fetchMessage(id: id) {
                        msg.isStarred = (op == .star)
                        try? database.upsertMessage(msg)
                        try? database.enqueuePendingMutation(
                            messageId: id,
                            kind: .patchStar,
                            boolValue: msg.isStarred,
                            lastError: err.localizedDescription
                        )
                    }
                case .archive, .unarchive:
                    if var msg = try? database.fetchMessage(id: id) {
                        msg.archivedAt = (op == .archive) ? nowIso : nil
                        try? database.upsertMessage(msg)
                        try? database.enqueuePendingMutation(
                            messageId: id,
                            kind: .patchArchive,
                            boolValue: (op == .archive),
                            stringValue: msg.archivedAt,
                            lastError: err.localizedDescription
                        )
                    }
                }
            }
            reloadLocalMetrics()
        }
    }

    func submitFeedback(
        messageId: String,
        action: MailAction,
        ruleMatch: String?,
        ruleNote: String?
    ) async throws -> V1FeedbackResponse {
        let res = try await session.client.submitFeedback(
            messageId: messageId,
            action: action,
            ruleMatch: ruleMatch,
            ruleNote: ruleNote
        )
        if let updated = res.message {
            try database.upsertMessage(MessageEntity(from: updated))
            reloadLocalMetrics()
        }
        return res
    }
}
