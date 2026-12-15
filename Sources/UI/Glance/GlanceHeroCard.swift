import SwiftUI

struct GlanceHeroCard: View {
    let glance: V1GlanceResponse?
    let isRefreshing: Bool
    var selection: Binding<MailboxDestination?>? = nil
    var fallbackUnreadCount: Int = 0
    let onRefresh: () -> Void

    private var isSelected: Bool {
        selection?.wrappedValue == .glance
    }

    private var isRunning: Bool {
        isRefreshing || glance?.state.status == .running
    }

    private var openTodosCount: Int {
        GlancePresentation.openTodosCount(in: glance)
    }

    private var importantCount: Int {
        glance?.state.report?.importantItems.count ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                openTrigger {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(MailTheme.digestPurple)
                            .frame(width: 28, height: 28)
                            .background(
                                MailTheme.aiSoftBg,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            )

                        Text("AI 速览")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(MailTheme.ink)

                        if let hours = glance?.state.windowHours {
                            Text(GlancePresentation.rangeLabel(hours: hours))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(MailTheme.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    MailTheme.subtleSurface,
                                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                                )
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }

                if isRunning {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("整理中")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MailTheme.digestPurple)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        MailTheme.aiSoftBg,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                    )
                } else {
                    if let updatedAt = glance?.state.lastSucceededAt ?? glance?.state.updatedAt {
                        Text(DateFormatting.shortListTimestamp(updatedAt))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }

                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .frame(width: 28, height: 28)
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
                    .accessibilityLabel("刷新 AI 速览")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            openTrigger {
                VStack(alignment: .leading, spacing: 11) {
                    middleContent

                    HStack(spacing: 6) {
                        statusPills
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            Text("查看")
                                .font(.system(size: 12.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(MailTheme.accent)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .background(
            isSelected ? MailTheme.selectedRowBg : MailTheme.surface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(isSelected ? MailTheme.accent : MailTheme.digestPurple.opacity(0.28), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func openTrigger<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if let selection {
            Button {
                selection.wrappedValue = .glance
            } label: {
                content()
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: MailboxDestination.glance) {
                content()
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var middleContent: some View {
        if let overview = GlancePresentation.trimmedOverview(for: glance?.state.report) {
            Text(overview)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(MailTheme.ink)
                .lineSpacing(2.5)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        } else if isRunning {
            Text("AI 正在梳理近期未读来信，提炼重点与待办事项…")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        } else if let state = glance?.state, state.status == .error {
            Text(state.lastError?.isEmpty == false ? (state.lastError ?? "") : "本次 AI 汇总出错，点击右上角可重试")
                .font(.system(size: 13))
                .foregroundStyle(MailTheme.dangerRed)
                .lineLimit(2)
        } else if let state = glance?.state, state.status == .ready, state.sourceCount == 0, openTodosCount == 0 {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(MailTheme.successGreen)
                Text("\(GlancePresentation.rangeLabel(hours: state.windowHours))没有未读邮件")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(MailTheme.ink)
            }
        } else if let state = glance?.state, state.sourceCount > 0 {
            Text("\(GlancePresentation.rangeLabel(hours: state.windowHours))共 \(state.sourceCount) 封未读邮件待查阅")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        } else if fallbackUnreadCount > 0 {
            Text("当前有 \(fallbackUnreadCount) 封未读邮件，点击立即整理重点与待办")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        } else {
            Text("自动提炼重点邮件与待办清单，快速掌握收件动态")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        }
    }

    @ViewBuilder
    private var statusPills: some View {
        if importantCount > 0 {
            pill(
                text: "需跟进 · \(importantCount)",
                fg: MailTheme.urgentFg,
                bg: MailTheme.urgentBg
            )
        }
        if openTodosCount > 0 {
            pill(
                text: "\(openTodosCount) 项待办",
                fg: MailTheme.digestPurple,
                bg: MailTheme.aiSoftBg
            )
        }
        if let sourceCount = glance?.state.sourceCount,
           sourceCount > 0,
           !(importantCount > 0 && openTodosCount > 0) {
            pill(
                text: "近期未读 · \(sourceCount)",
                fg: MailTheme.secondaryInk,
                bg: MailTheme.subtleSurface
            )
        }
    }

    private func pill(text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous))
    }
}
