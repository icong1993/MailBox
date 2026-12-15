import SwiftUI

struct GlanceReportSections: View {
    let report: V1GlanceReportDTO
    let sources: [String: V1GlanceSourcePreviewDTO]
    @Binding var isLowExpanded: Bool
    let isBatchPending: Bool
    let onOpenMessageId: (String) -> Void
    let onCopiedText: (String) -> Void
    let onOTPCopied: (String, String?) -> Void
    let onBatchAction: ([String], BatchOp) -> Void
    let onSnoozeMessages: ([String]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !report.importantItems.isEmpty {
                importantSection
                    .id(GlanceSectionAnchor.important)
            }

            if !report.normalItems.isEmpty {
                normalSection
                    .id(GlanceSectionAnchor.normal)
            }

            if !report.lowPriorityGroups.isEmpty {
                lowPrioritySection
                    .id(GlanceSectionAnchor.low)
            }
        }
    }

    // MARK: - 1. 需要跟进

    private var importantSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MailTheme.dangerRed)
                Text("需要跟进")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                Spacer()
                countBadge(
                    "\(report.importantItems.count)",
                    fg: MailTheme.urgentFg,
                    bg: MailTheme.urgentBg
                )
            }
            .padding(.horizontal, 2)

            ForEach(report.importantItems) { item in
                importantCard(item)
            }
        }
    }

    private func importantCard(_ item: V1GlanceImportantItemDTO) -> some View {
        let validIds = GlancePresentation.validMessageIds(item.messageIds, sources: sources)
        let singleId = validIds.count == 1 ? validIds[0] : nil
        let unread = GlancePresentation.hasUnread(validIds, sources: sources)
        let isUrgent = item.urgency == .urgent
        let badgeStyle = urgencyStyle(item.urgency)
        let tagLabel = item.tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? item.urgency.displayName
            : item.tag

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 7) {
                Text(tagLabel)
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        badgeStyle.bg,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    )
                    .foregroundStyle(badgeStyle.fg)
                    .padding(.top, 1)

                if let singleId {
                    Button {
                        onOpenMessageId(singleId)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(MailTheme.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(MailTheme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(item.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(MailTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13.5))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !item.keyInfo.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    KeyInfoBadgesView(
                        keyInfo: item.keyInfo,
                        compact: true,
                        onCopied: onCopiedText,
                        onOTPCopied: { otp in
                            onOTPCopied(otp, singleId)
                        }
                    )
                }
            }

            if validIds.count > 1 {
                multiSourceChips(ids: validIds)
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    if !item.senderSummary.isEmpty {
                        Text(item.senderSummary)
                            .lineLimit(1)
                    }
                    if validIds.count > 1 {
                        Text("· \(validIds.count) 封邮件")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(MailTheme.tertiaryInk)

                Spacer(minLength: 6)

                if !validIds.isEmpty {
                    HStack(spacing: 6) {
                        if unread {
                            Button {
                                onBatchAction(validIds, .markRead)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text("已读")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(MailTheme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    MailTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(isBatchPending)
                        }

                        Button {
                            onBatchAction(validIds, .archive)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "archivebox")
                                    .font(.system(size: 11.5, weight: .medium))
                                Text("归档")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(MailTheme.secondaryInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                MailTheme.subtleSurface,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                    .stroke(MailTheme.divider, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isBatchPending)
                    }
                }
            }
            .padding(.top, 1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isUrgent ? MailTheme.urgentBg.opacity(0.45) : MailTheme.surface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(
                    isUrgent ? MailTheme.urgentFg.opacity(0.28) : MailTheme.divider,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .contextMenu {
            if !validIds.isEmpty {
                messageContextMenu(
                    ids: validIds,
                    unread: unread,
                    singleId: singleId,
                    includeSnooze: true
                )
            }
        }
    }

    // MARK: - 2. 了解一下

    private var normalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text("了解一下")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                Spacer()
                countBadge(
                    "\(report.normalItems.count)",
                    fg: MailTheme.accent,
                    bg: MailTheme.accentSoft
                )
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(report.normalItems.enumerated()), id: \.element.id) { index, item in
                    normalRow(item)
                    if index < report.normalItems.count - 1 {
                        Rectangle()
                            .fill(MailTheme.divider)
                            .frame(height: 0.5)
                            .padding(.leading, 14)
                    }
                }
            }
            .mailCard(padding: 0)
        }
    }

    private func normalRow(_ item: V1GlanceNormalItemDTO) -> some View {
        let validIds = GlancePresentation.validMessageIds(item.messageIds, sources: sources)
        let singleId = validIds.count == 1 ? validIds[0] : nil
        let unread = GlancePresentation.hasUnread(validIds, sources: sources)
        let catColor = MailTheme.color(for: item.category)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                Text(item.category.displayName)
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        catColor.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    )
                    .foregroundStyle(catColor)
                    .padding(.top, 1)

                if let singleId {
                    Button {
                        onOpenMessageId(singleId)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(MailTheme.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(MailTheme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if validIds.count > 1 {
                multiSourceChips(ids: validIds)
            }

            if !item.keyInfo.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    KeyInfoBadgesView(
                        keyInfo: item.keyInfo,
                        compact: true,
                        onCopied: onCopiedText,
                        onOTPCopied: { otp in
                            onOTPCopied(otp, singleId)
                        }
                    )
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    if !item.senderSummary.isEmpty {
                        Text(item.senderSummary)
                            .lineLimit(1)
                    }
                    if validIds.count > 1 {
                        Text("· \(validIds.count) 封邮件")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(MailTheme.tertiaryInk)

                Spacer(minLength: 6)

                if !validIds.isEmpty && unread {
                    Button {
                        onBatchAction(validIds, .markRead)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 11, weight: .semibold))
                            Text("已读")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(MailTheme.accent)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(
                            MailTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isBatchPending)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            if !validIds.isEmpty {
                messageContextMenu(
                    ids: validIds,
                    unread: unread,
                    singleId: singleId,
                    includeSnooze: true
                )
            }
        }
    }

    // MARK: - 3. 可略过（默认收起 + 顶栏一键已读/归档）

    private var lowPrioritySection: some View {
        let lowMessageIds = GlancePresentation.lowPriorityMessageIds(report: report, sources: sources)
        let lowTotalCount = report.lowPriorityGroups.reduce(0) { $0 + $1.count }
        let lowHasUnread = GlancePresentation.hasUnread(lowMessageIds, sources: sources)

        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isLowExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(MailTheme.tertiaryInk)
                            .rotationEffect(.degrees(isLowExpanded ? 90 : 0))

                        Text("可略过")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(MailTheme.ink)

                        countBadge(
                            "\(lowTotalCount) 封邮件",
                            fg: MailTheme.secondaryInk,
                            bg: MailTheme.subtleSurface
                        )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                if !lowMessageIds.isEmpty {
                    HStack(spacing: 6) {
                        if lowHasUnread {
                            Button {
                                onBatchAction(lowMessageIds, .markRead)
                            } label: {
                                Label("全部已读", systemImage: "checkmark.circle")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(MailTheme.ink)
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 5)
                                    .background(
                                        MailTheme.subtleSurface,
                                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(isBatchPending)
                        }

                        Button {
                            onBatchAction(lowMessageIds, .archive)
                        } label: {
                            Label("归档", systemImage: "archivebox")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(MailTheme.secondaryInk)
                                .padding(.horizontal, 8.5)
                                .padding(.vertical, 5)
                                .background(
                                    MailTheme.surface,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                                        .stroke(MailTheme.divider, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(isBatchPending)
                    }
                }
            }

            if isLowExpanded {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(report.lowPriorityGroups) { group in
                        lowPriorityGroupCard(group)
                    }
                }
            }
        }
        .mailCard(padding: 13)
    }

    private func lowPriorityGroupCard(_ group: V1GlanceLowPriorityGroupDTO) -> some View {
        let validIds = GlancePresentation.validMessageIds(group.messageIds, sources: sources)
        let groupHasUnread = GlancePresentation.hasUnread(validIds, sources: sources)
        let catColor = MailTheme.color(for: group.category)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(group.label)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(
                        catColor.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    )
                    .foregroundStyle(catColor)

                Text("\(group.count) 封邮件")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(MailTheme.secondaryInk)

                Spacer(minLength: 4)

                if !validIds.isEmpty {
                    HStack(spacing: 5) {
                        if groupHasUnread {
                            Button {
                                onBatchAction(validIds, .markRead)
                            } label: {
                                Text("已读")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(MailTheme.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(
                                        MailTheme.accentSoft,
                                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(isBatchPending)
                        }

                        Button {
                            onBatchAction(validIds, .archive)
                        } label: {
                            Text("归档")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(MailTheme.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    MailTheme.surface,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                                        .stroke(MailTheme.divider, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(isBatchPending)
                    }
                }
            }

            if !group.summary.isEmpty {
                Text(group.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !validIds.isEmpty {
                multiSourceChips(ids: validIds)
            }
        }
        .mailInsetCard(padding: 11)
        .contentShape(Rectangle())
        .contextMenu {
            if !validIds.isEmpty {
                messageContextMenu(
                    ids: validIds,
                    unread: groupHasUnread,
                    singleId: validIds.count == 1 ? validIds[0] : nil,
                    includeSnooze: false
                )
            }
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func messageContextMenu(
        ids: [String],
        unread: Bool,
        singleId: String?,
        includeSnooze: Bool
    ) -> some View {
        if unread {
            Button {
                onBatchAction(ids, .markRead)
            } label: {
                Label("标为已读", systemImage: "checkmark.circle")
            }
        }
        Button {
            onBatchAction(ids, .archive)
        } label: {
            Label("归档", systemImage: "archivebox")
        }
        if includeSnooze {
            Button {
                onSnoozeMessages(ids)
            } label: {
                Label("稍后提醒", systemImage: "clock")
            }
        }
        if let singleId {
            Button {
                onOpenMessageId(singleId)
            } label: {
                Label("打开原邮件", systemImage: "envelope.open")
            }
        }
        Divider()
        Button(role: .destructive) {
            onBatchAction(ids, .delete)
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    private func multiSourceChips(ids: [String]) -> some View {
        WrapHStackLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(ids, id: \.self) { id in
                if let src = sources[id] {
                    Button {
                        onOpenMessageId(id)
                    } label: {
                        HStack(spacing: 5) {
                            if !src.isRead {
                                Circle()
                                    .fill(MailTheme.unreadBlue)
                                    .frame(width: 5.5, height: 5.5)
                            }
                            Text(src.subject.isEmpty ? "（无主题）" : src.subject)
                                .font(.system(size: 12))
                                .foregroundStyle(MailTheme.ink)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4.5)
                        .background(
                            MailTheme.subtleSurface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                .stroke(MailTheme.divider, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func countBadge(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 2.5)
            .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
    }

    private func urgencyStyle(_ urgency: GlanceUrgency) -> (fg: Color, bg: Color) {
        switch urgency {
        case .urgent:
            return (MailTheme.urgentFg, MailTheme.urgentBg)
        case .action:
            return (MailTheme.warnFg, MailTheme.warnBg)
        case .info:
            return (MailTheme.accent, MailTheme.accentSoft)
        }
    }
}
