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
}
