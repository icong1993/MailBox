import SwiftUI

struct DigestDetailRoute: Hashable, Sendable {
    let id: String
    let titleHint: String?
}

struct DigestHistoryView: View {
    @Environment(AppContainer.self) private var app
    @Binding var selectedDigestId: String?
    var onOpenQueue: () -> Void
    var onOpenDigest: ((DigestDetailRoute) -> Void)? = nil

    @State private var items: [V1DigestSummaryDTO] = []
    @State private var nextCursor: String? = nil
    @State private var pendingCount: Int? = nil
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                queueBanner

                if let errorMessage, items.isEmpty {
                    errorCard(errorMessage)
                }

                if isLoading && items.isEmpty {
                    ProgressView("正在加载早报历史…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if items.isEmpty {
                    emptyState
                } else {
                    ForEach(items) { item in
                        digestRow(item)
                    }

                    if nextCursor != nil {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack(spacing: 8) {
                                if isLoadingMore {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(isLoadingMore ? "加载中…" : "加载更多早报")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(MailTheme.divider, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingMore)
                    }
                }
            }
            .padding(14)
        }
        .background(MailTheme.canvas)
        .navigationTitle("每日早报")
        .refreshable { await refresh() }
        .task {
            loadFromCache()
            await refresh()
        }
    }

    private var queueBanner: some View {
        Button {
            onOpenQueue()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sun.horizon.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(MailTheme.digestPurple)
                    .frame(width: 34)

                VStack(alignment: .leading, spacing: 3) {
                    Text("待发早报队列")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                    Text("当前 \(pendingCount ?? app.syncEngine.counts.digestPending) 封待汇总 · 点击查看队列明细")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MailTheme.tertiaryInk)
            }
            .padding(14)
            .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(MailTheme.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func digestRow(_ item: V1DigestSummaryDTO) -> some View {
        let isSelected = selectedDigestId == item.id
        return Button {
            let route = DigestDetailRoute(id: item.id, titleHint: item.dateLabel)
            if let onOpenDigest {
                onOpenDigest(route)
            } else {
                selectedDigestId = item.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.dateLabel.isEmpty ? item.digestDate : item.dateLabel)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(MailTheme.ink)
                    Spacer()
                    Text(DateFormatting.shortListTimestamp(item.createdAt))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                }

                HStack(spacing: 8) {
                    statChip(label: "待看 \(item.counts.pending)", fg: MailTheme.digestPurple, bg: MailTheme.digestPurple.opacity(0.12))
                    if item.counts.quarantined > 0 {
                        statChip(label: "隔离 \(item.counts.quarantined)", fg: MailTheme.dangerRed, bg: MailTheme.dangerRed.opacity(0.12))
                    }
                    if item.counts.forwarded > 0 {
                        statChip(label: "即时 \(item.counts.forwarded)", fg: MailTheme.accent, bg: MailTheme.accent.opacity(0.12))
                    }
                    Spacer()
                }

                if !item.categorySummary.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(item.categorySummary) { cat in
                                Text("\(cat.label) \(cat.count)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(
                                        MailTheme.color(for: cat.category).opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    )
                                    .foregroundStyle(MailTheme.color(for: cat.category))
                            }
                        }
                    }
                }

                if !item.modelLine.isEmpty {
                    Text(item.modelLine)
                        .font(.system(size: 12))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? MailTheme.subtleSurface : MailTheme.surface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isSelected ? MailTheme.accent : MailTheme.divider, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func statChip(label: String, fg: Color, bg: Color) -> some View {
        Text(label)
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(fg)
    }

    private func errorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("读取早报历史失败")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(MailTheme.dangerRed)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.secondaryInk)
            Button("重试") {
                Task { await refresh() }
            }
            .font(.system(size: 13.5, weight: .semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.dangerRed.opacity(0.45), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sun.horizon")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(MailTheme.tertiaryInk)
            Text("暂无早报历史记录")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(MailTheme.ink)
            Text("每天定时汇总发送后，早报完整记录会持久保存在这里")
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private func loadFromCache() {
        if let cached = try? app.database.fetchCachedDigestSummaries(limit: 50), !cached.isEmpty {
            items = cached
        }
    }

    private func refresh() async {
        guard app.session.isAuthenticated else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res = try await app.session.client.fetchDigests(cursor: nil, limit: 30)
            items = res.items
            nextCursor = res.nextCursor
            pendingCount = res.pendingCount
            try? app.database.upsertDigestSummaries(res.items)
        } catch {
            if items.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                app.showToast("刷新早报失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let res = try await app.session.client.fetchDigests(cursor: cursor, limit: 30)
            let existing = Set(items.map(\.id))
            let appended = res.items.filter { !existing.contains($0.id) }
            items.append(contentsOf: appended)
            nextCursor = res.nextCursor
            pendingCount = res.pendingCount
            try? app.database.upsertDigestSummaries(res.items)
        } catch {
            app.showToast("加载更多失败：\(error.localizedDescription)", isError: true)
        }
    }
}
