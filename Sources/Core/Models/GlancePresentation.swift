import Foundation

enum GlancePresentation {
    struct SummaryCounts: Equatable, Sendable {
        let important: Int
        let normal: Int
        let low: Int

        var hasAnyPill: Bool {
            important > 0 || normal > 0 || low > 0
        }

        var hasReportSections: Bool {
            important > 0 || normal > 0 || low > 0
        }
    }

    enum MiniBarMode: Equatable, Sendable {
        case hidden
        case running
        case highlights(importantCount: Int, openTodosCount: Int, overview: String?)
        case unreadSummary(rangeLabel: String, sourceCount: Int, overview: String?)
        case readyToRun(unreadCount: Int)
    }

    nonisolated static func rangeLabel(hours: Int) -> String {
        let safeHours = max(1, hours)
        if safeHours >= 48 && safeHours % 24 == 0 {
            return "最近 \(safeHours / 24) 天"
        }
        return "最近 \(safeHours) 小时"
    }

    nonisolated static func shortRangeLabel(hours: Int) -> String {
        let safeHours = max(1, hours)
        if safeHours >= 48 && safeHours % 24 == 0 {
            return "\(safeHours / 24) 天"
        }
        return "\(safeHours) 小时"
    }

    nonisolated static func windowPresets(effectiveHours: Int, configHours: Int?) -> [Int] {
        var set: Set<Int> = [24, 72, 168]
        if effectiveHours >= 1 {
            set.insert(effectiveHours)
        }
        if let configHours, configHours >= 1 {
            set.insert(configHours)
        }
        return set.sorted()
    }

    nonisolated static func summaryCounts(for report: V1GlanceReportDTO?) -> SummaryCounts {
        guard let report else {
            return SummaryCounts(important: 0, normal: 0, low: 0)
        }
        let low = report.lowPriorityGroups.reduce(0) { $0 + $1.count }
        return SummaryCounts(
            important: report.importantItems.count,
            normal: report.normalItems.count,
            low: low
        )
    }

    nonisolated static func trimmedOverview(for report: V1GlanceReportDTO?) -> String? {
        guard let raw = report?.overview else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    nonisolated static func shouldShowSummaryBanner(state: V1GlanceStateDTO) -> Bool {
        guard state.sourceCount > 0, let report = state.report else {
            return false
        }
        return trimmedOverview(for: report) != nil || summaryCounts(for: report).hasAnyPill
    }

    nonisolated static func validMessageIds(
        _ ids: [String],
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in ids where sources[id] != nil {
            if seen.insert(id).inserted {
                result.append(id)
            }
        }
        return result
    }

    nonisolated static func hasUnread(
        _ ids: [String],
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> Bool {
        ids.contains { sources[$0]?.isRead == false }
    }

    nonisolated static func lowPriorityMessageIds(
        report: V1GlanceReportDTO,
        sources: [String: V1GlanceSourcePreviewDTO]
    ) -> [String] {
        let allIds = report.lowPriorityGroups.flatMap(\.messageIds)
        return validMessageIds(allIds, sources: sources)
    }

    nonisolated static func openTodosCount(in response: V1GlanceResponse?) -> Int {
        response?.todos.filter { $0.status == .open }.count ?? 0
    }

    nonisolated static func miniBarMode(
        response: V1GlanceResponse?,
        isRefreshing: Bool,
        fallbackUnreadCount: Int
    ) -> MiniBarMode {
        if isRefreshing || response?.state.status == .running {
            return .running
        }
        if let response {
            let openTodos = openTodosCount(in: response)
            let important = response.state.report?.importantItems.count ?? 0
            let overview = trimmedOverview(for: response.state.report)

            if !response.config.enabled && response.state.sourceCount == 0 && openTodos == 0 {
                return .hidden
            }
            if important > 0 || openTodos > 0 {
                return .highlights(
                    importantCount: important,
                    openTodosCount: openTodos,
                    overview: overview
                )
            }
            if response.state.sourceCount > 0 {
                return .unreadSummary(
                    rangeLabel: rangeLabel(hours: response.state.windowHours),
                    sourceCount: response.state.sourceCount,
                    overview: overview
                )
            }
            if response.state.status == .idle && response.config.enabled && fallbackUnreadCount > 0 {
                return .readyToRun(unreadCount: fallbackUnreadCount)
            }
            return .hidden
        }
        if fallbackUnreadCount > 0 {
            return .readyToRun(unreadCount: fallbackUnreadCount)
        }
        return .hidden
    }

    nonisolated static func effectiveLaunchDestination(
        preference: LaunchDestination,
        aiGlanceCapEnabled: Bool?
    ) -> LaunchDestination {
        if preference == .glance && aiGlanceCapEnabled == false {
            return .focus
        }
        return preference
    }

    nonisolated static func referencedMessageIds(in response: V1GlanceResponse) -> [String] {
        var seen = Set<String>()
        var result: [String] = []

        func appendId(_ id: String) {
            if !id.isEmpty && seen.insert(id).inserted {
                result.append(id)
            }
        }

        for id in response.sources.keys {
            appendId(id)
        }
        if let report = response.state.report {
            for item in report.importantItems {
                item.messageIds.forEach(appendId)
            }
            for item in report.normalItems {
                item.messageIds.forEach(appendId)
            }
            for group in report.lowPriorityGroups {
                group.messageIds.forEach(appendId)
            }
        }
        for todo in response.todos {
            todo.sourceMessageIds.forEach(appendId)
        }
        return result
    }

    nonisolated static func isMessageLive(
        id: String,
        sources: [String: V1GlanceSourcePreviewDTO],
        localMessages: [String: MessageEntity],
        deletedIds: Set<String>,
        now: Date = Date()
    ) -> Bool {
        if deletedIds.contains(id) {
            return false
        }
        if let local = localMessages[id] {
            guard local.messageDirection == .inbound else { return false }
            guard local.storedAction == .forward || local.storedAction == .inbox else { return false }
            guard !local.isRead else { return false }
            guard local.archivedAt == nil else { return false }
            if let snoozeRaw = local.snoozedUntil,
               let snoozeDate = DateFormatting.parseISO8601(snoozeRaw),
               snoozeDate > now {
                return false
            }
            return true
        }
        if let src = sources[id] {
            return !src.isRead && (src.action == .forward || src.action == .inbox)
        }
        return false
    }

    nonisolated static func project(
        _ response: V1GlanceResponse,
        localMessages: [String: MessageEntity],
        deletedIds: Set<String> = [],
        now: Date = Date()
    ) -> V1GlanceResponse {
        var projectedSources: [String: V1GlanceSourcePreviewDTO] = [:]
        for (id, src) in response.sources {
            if deletedIds.contains(id) {
                continue
            }
            if let local = localMessages[id] {
                projectedSources[id] = V1GlanceSourcePreviewDTO(
                    id: src.id,
                    subject: src.subject,
                    fromAddress: src.fromAddress,
                    fromName: src.fromName,
                    receivedAt: src.receivedAt,
                    isRead: local.isRead,
                    action: local.storedAction
                )
            } else {
                projectedSources[id] = src
            }
        }

        let projectedTodos: [V1GlanceTodoDTO] = response.todos.map { todo in
            let nextSources: [V1GlanceSourcePreviewDTO] = todo.sources.compactMap { src in
                if deletedIds.contains(src.id) {
                    return nil
                }
                if let local = localMessages[src.id] {
                    return V1GlanceSourcePreviewDTO(
                        id: src.id,
                        subject: src.subject,
                        fromAddress: src.fromAddress,
                        fromName: src.fromName,
                        receivedAt: src.receivedAt,
                        isRead: local.isRead,
                        action: local.storedAction
                    )
                }
                return src
            }
            return V1GlanceTodoDTO(
                id: todo.id,
                fingerprint: todo.fingerprint,
                title: todo.title,
                detail: todo.detail,
                priority: todo.priority,
                dueAt: todo.dueAt,
                status: todo.status,
                sourceMessageIds: todo.sourceMessageIds,
                sourceThreadIds: todo.sourceThreadIds,
                firstSeenAt: todo.firstSeenAt,
                lastSeenAt: todo.lastSeenAt,
                completedAt: todo.completedAt,
                updatedAt: todo.updatedAt,
                sources: nextSources
            )
        }

        let state = response.state
        guard state.status != .running, let report = state.report else {
            return V1GlanceResponse(
                state: state,
                todos: projectedTodos,
                sources: projectedSources,
                config: response.config
            )
        }

        var didTrim = false

        var nextImportant: [V1GlanceImportantItemDTO] = []
        for item in report.importantItems {
            if item.messageIds.isEmpty {
                nextImportant.append(item)
                continue
            }
            let liveIds = item.messageIds.filter {
                isMessageLive(
                    id: $0,
                    sources: projectedSources,
                    localMessages: localMessages,
                    deletedIds: deletedIds,
                    now: now
                )
            }
            if liveIds.isEmpty {
                didTrim = true
            } else {
                if liveIds.count != item.messageIds.count {
                    didTrim = true
                }
                nextImportant.append(
                    V1GlanceImportantItemDTO(
                        id: item.id,
                        title: item.title,
                        summary: item.summary,
                        urgency: item.urgency,
                        tag: item.tag,
                        messageIds: liveIds,
                        threadIds: item.threadIds,
                        senderSummary: item.senderSummary,
                        keyInfo: item.keyInfo
                    )
                )
            }
        }

        var nextNormal: [V1GlanceNormalItemDTO] = []
        for item in report.normalItems {
            if item.messageIds.isEmpty {
                nextNormal.append(item)
                continue
            }
            let liveIds = item.messageIds.filter {
                isMessageLive(
                    id: $0,
                    sources: projectedSources,
                    localMessages: localMessages,
                    deletedIds: deletedIds,
                    now: now
                )
            }
            if liveIds.isEmpty {
                didTrim = true
            } else {
                if liveIds.count != item.messageIds.count {
                    didTrim = true
                }
                nextNormal.append(
                    V1GlanceNormalItemDTO(
                        id: item.id,
                        title: item.title,
                        summary: item.summary,
                        category: item.category,
                        messageIds: liveIds,
                        senderSummary: item.senderSummary,
                        keyInfo: item.keyInfo
                    )
                )
            }
        }

        var nextLow: [V1GlanceLowPriorityGroupDTO] = []
        for group in report.lowPriorityGroups {
            if group.messageIds.isEmpty {
                nextLow.append(group)
                continue
            }
            let liveIds = group.messageIds.filter {
                isMessageLive(
                    id: $0,
                    sources: projectedSources,
                    localMessages: localMessages,
                    deletedIds: deletedIds,
                    now: now
                )
            }
            if liveIds.isEmpty {
                didTrim = true
            } else {
                if liveIds.count != group.messageIds.count {
                    didTrim = true
                }
                nextLow.append(
                    V1GlanceLowPriorityGroupDTO(
                        category: group.category,
                        label: group.label,
                        count: liveIds.count,
                        summary: group.summary,
                        messageIds: liveIds
                    )
                )
            }
        }

        guard didTrim else {
            return V1GlanceResponse(
                state: state,
                todos: projectedTodos,
                sources: projectedSources,
                config: response.config
            )
        }

        let projectedReport = V1GlanceReportDTO(
            overview: "",
            importantItems: nextImportant,
            normalItems: nextNormal,
            lowPriorityGroups: nextLow
        )

        var remainingIds = Set<String>()
        for item in nextImportant { remainingIds.formUnion(item.messageIds) }
        for item in nextNormal { remainingIds.formUnion(item.messageIds) }
        for group in nextLow { remainingIds.formUnion(group.messageIds) }

        let nextSourceCount = remainingIds.count
        let nextFocusCount = remainingIds.reduce(into: 0) { count, id in
            let action = localMessages[id]?.storedAction ?? projectedSources[id]?.action
            if action == .forward {
                count += 1
            }
        }
        let nextNormalCount = max(0, nextSourceCount - nextFocusCount)

        let projectedState = V1GlanceStateDTO(
            status: state.status,
            windowHours: state.windowHours,
            windowMaxMessages: state.windowMaxMessages,
            windowStart: state.windowStart,
            windowEnd: state.windowEnd,
            sourceCount: nextSourceCount,
            focusCount: nextFocusCount,
            normalCount: nextNormalCount,
            latestMessageAt: state.latestMessageAt,
            triggerReason: state.triggerReason,
            triggerMessageId: state.triggerMessageId,
            report: projectedReport,
            lastError: state.lastError,
            generation: state.generation,
            updatedAt: state.updatedAt,
            lastSucceededAt: state.lastSucceededAt
        )

        return V1GlanceResponse(
            state: projectedState,
            todos: projectedTodos,
            sources: projectedSources,
            config: response.config
        )
    }
}
