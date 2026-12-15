import SwiftUI

enum GlanceSectionAnchor: String, Hashable {
    case important
    case normal
    case low
    case todos
}

struct GlanceSummaryBanner: View {
    let state: V1GlanceStateDTO
    let openTodosCount: Int
    let showTodosJump: Bool
    let onJump: (GlanceSectionAnchor) -> Void

    var body: some View {
        if GlancePresentation.shouldShowSummaryBanner(state: state), let report = state.report {
            let counts = GlancePresentation.summaryCounts(for: report)
            let overview = GlancePresentation.trimmedOverview(for: report)

            VStack(alignment: .leading, spacing: 11) {
                if let overview {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(MailTheme.digestPurple)
                            .padding(.top, 2)

                        Text(overview)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(MailTheme.ink)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if counts.hasAnyPill || (showTodosJump && openTodosCount > 0) {
                    WrapHStackLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                        if counts.important > 0 {
                            jumpPill(
                                title: "需跟进 · \(counts.important)",
                                fg: MailTheme.urgentFg,
                                bg: MailTheme.urgentBg,
                                border: nil
                            ) {
                                onJump(.important)
                            }
                        }

                        if counts.normal > 0 {
                            jumpPill(
                                title: "了解一下 · \(counts.normal)",
                                fg: MailTheme.accent,
                                bg: MailTheme.accentSoft,
                                border: nil
                            ) {
                                onJump(.normal)
                            }
                        }

                        if counts.low > 0 {
                            jumpPill(
                                title: "可略过 · \(counts.low)",
                                fg: MailTheme.secondaryInk,
                                bg: MailTheme.surface,
                                border: MailTheme.divider
                            ) {
                                onJump(.low)
                            }
                        }

                        if showTodosJump && openTodosCount > 0 {
                            jumpPill(
                                title: "待办 · \(openTodosCount)",
                                fg: MailTheme.digestPurple,
                                bg: MailTheme.surface,
                                border: MailTheme.digestPurple.opacity(0.32)
                            ) {
                                onJump(.todos)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                MailTheme.aiSoftBg,
                in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                    .stroke(MailTheme.digestPurple.opacity(0.24), lineWidth: 1)
            )
        }
    }

    private func jumpPill(
        title: String,
        fg: Color,
        bg: Color,
        border: Color?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(fg)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        .stroke(border ?? .clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}
