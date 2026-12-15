import SwiftUI

struct GlanceMiniBar: View {
    let glance: V1GlanceResponse?
    let isRefreshing: Bool
    let fallbackUnreadCount: Int
    let onOpenGlance: () -> Void

    var body: some View {
        let mode = GlancePresentation.miniBarMode(
            response: glance,
            isRefreshing: isRefreshing,
            fallbackUnreadCount: fallbackUnreadCount
        )

        if mode != .hidden {
            Button(action: onOpenGlance) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(MailTheme.digestPurple)

                        modeBadges(mode)

                        Spacer(minLength: 6)

                        HStack(spacing: 3) {
                            Text("速览")
                                .font(.system(size: 12.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(MailTheme.digestPurple)
                    }

                    if let overview = overviewText(for: mode) {
                        Text(overview)
                            .font(.system(size: 12.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .lineLimit(1)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    MailTheme.aiSoftBg,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(MailTheme.digestPurple.opacity(0.24), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func modeBadges(_ mode: GlancePresentation.MiniBarMode) -> some View {
        switch mode {
        case .hidden:
            EmptyView()
        case .running:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("整理中…")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(MailTheme.digestPurple)
            }
        case .highlights(let importantCount, let openTodosCount, _):
            if importantCount > 0 {
                badgePill(
                    text: "需跟进 · \(importantCount)",
                    fg: MailTheme.urgentFg,
                    bg: MailTheme.urgentBg
                )
            }
            if openTodosCount > 0 {
                badgePill(
                    text: "\(openTodosCount) 项待办",
                    fg: MailTheme.digestPurple,
                    bg: MailTheme.surface
                )
            }
        case .unreadSummary(let rangeLabel, let sourceCount, _):
            Text("\(rangeLabel) \(sourceCount) 封未读")
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(MailTheme.ink)
                .lineLimit(1)
        case .readyToRun(let unreadCount):
            Text("AI 速览 · 整理 \(unreadCount) 封未读")
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(MailTheme.ink)
                .lineLimit(1)
        }
    }

    private func overviewText(for mode: GlancePresentation.MiniBarMode) -> String? {
        switch mode {
        case .highlights(_, _, let overview), .unreadSummary(_, _, let overview):
            return overview
        case .hidden, .running, .readyToRun:
            return nil
        }
    }

    private func badgePill(text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 2.5)
            .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
    }
}
