import SwiftUI

struct DigestDetailView: View {
    @Environment(AppContainer.self) private var app

    let digestId: String
    var titleHint: String? = nil
    var onOpenMessageId: (String) -> Void

    @State private var detail: V1DigestDetailDTO? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil
    @State private var showForwarded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let detail {
                    overviewCard(detail)

                    if detail.groups.isEmpty {
                        emptyPendingCard
                    } else {
                        ForEach(detail.groups) { group in
                            groupCard(group)
                        }
                    }

                    if !detail.quarantined.isEmpty {
                        quarantinedCard(detail.quarantined)
                    }

                    if !detail.forwarded.isEmpty {
                        forwardedCard(detail.forwarded)
                    }
                } else if isLoading {
                    ProgressView("正在加载早报详情…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                } else if let errorMessage {
                    errorCard(errorMessage)
                }
            }
            .padding(14)
        }
        .background(MailTheme.canvas)
        .navigationTitle(detail?.dateLabel ?? titleHint ?? "早报详情")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await loadOnline() }
        .task(id: digestId) {
            detail = try? app.database.fetchCachedDigestDetail(id: digestId)
            await loadOnline()
        }
    }

    private func overviewCard(_ d: V1DigestDetailDTO) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(d.dateLabel.isEmpty ? d.digestDate : d.dateLabel)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(MailTheme.ink)
                    Text("生成于 \(DateFormatting.fullTimestamp(d.createdAt)) · \(d.timezone)")
                        .font(.system(size: 12))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                Spacer()
                Image(systemName: "sun.horizon.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(MailTheme.digestPurple)
            }

            HStack(spacing: 10) {
                metricBox(title: "待看", value: d.counts.pending, color: MailTheme.digestPurple)
                metricBox(title: "已隔离", value: d.counts.quarantined, color: d.counts.quarantined > 0 ? MailTheme.dangerRed : MailTheme.secondaryInk)
                metricBox(title: "已即时推送", value: d.counts.forwarded, color: MailTheme.accent)
            }

            if !d.modelLine.isEmpty {
                Text(d.modelLine)
                    .font(.system(size: 12))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MailTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(14)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func metricBox(title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(MailTheme.secondaryInk)
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(MailTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var emptyPendingCard: some View {
        VStack(spacing: 6) {
            Text("今天没有需要补看的邮件")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func groupCard(_ group: V1DigestGroupDTO) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(group.label)
                    .font(.system(size: 12.5, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        MailTheme.color(for: group.category).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .foregroundStyle(MailTheme.color(for: group.category))
                Spacer()
                Text("\(group.items.count) 封")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
            }
            .padding(14)

            Divider()
                .overlay(MailTheme.divider)

            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .overlay(MailTheme.divider)
                        .padding(.leading, 14)
                }
                entryRow(item, showReason: false)
            }
        }
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func quarantinedCard(_ items: [V1DigestEntryDTO]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("已隔离")
                    .font(.system(size: 12.5, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        MailTheme.dangerRed.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .foregroundStyle(MailTheme.dangerRed)
                Spacer()
                Text("\(items.count) 封")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
            }
            .padding(14)

            Divider()
                .overlay(MailTheme.divider)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .overlay(MailTheme.divider)
                        .padding(.leading, 14)
                }
                entryRow(item, showReason: true)
            }
        }
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func forwardedCard(_ items: [V1DigestEntryDTO]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showForwarded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: showForwarded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MailTheme.secondaryInk)
                    Text("已即时推送")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                    Spacer()
                    Text("\(items.count) 封")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if showForwarded {
                Divider()
                    .overlay(MailTheme.divider)

                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider()
                            .overlay(MailTheme.divider)
                            .padding(.leading, 14)
                    }
                    entryRow(item, showReason: false)
                }
            }
        }
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func entryRow(_ item: V1DigestEntryDTO, showReason: Bool) -> some View {
        Button {
            onOpenMessageId(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.senderDisplayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)
                    if item.dmarc != .pass {
                        Text("DMARC 异常")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(MailTheme.dangerRed.opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .foregroundStyle(MailTheme.dangerRed)
                    }
                    Spacer()
                    Text(item.time)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }

                Text(item.subject)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(MailTheme.ink)
                    .multilineTextAlignment(.leading)

                if let summary = item.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .multilineTextAlignment(.leading)
                }

                if showReason && !item.reason.isEmpty {
                    Text("原因：\(item.reason)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.dangerRed)
                        .multilineTextAlignment(.leading)
                }

                if !item.keyInfo.isEmpty {
                    KeyInfoBadgesView(
                        keyInfo: item.keyInfo,
                        compact: true,
                        onCopied: { msg in app.showToast(msg) }
                    )
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func errorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("读取早报详情失败")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.dangerRed)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.secondaryInk)
            Button("重试") {
                Task { await loadOnline() }
            }
            .font(.system(size: 14, weight: .semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MailTheme.dangerRed.opacity(0.45), lineWidth: 1)
        )
    }

    private func loadOnline() async {
        guard app.session.isAuthenticated else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let fetched = try await app.session.client.fetchDigestDetail(id: digestId)
            detail = fetched
            try? app.database.saveDigestDetail(fetched)
        } catch {
            if detail == nil {
                errorMessage = error.localizedDescription
            }
        }
    }
}
