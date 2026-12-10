import SwiftUI

struct MessageRowView: View {
    let message: MessageEntity
    let threadCount: Int
    let origin: ForwardOrigin
    var now: Date = Date()
    var isVIP: Bool = false
    var onCopied: ((String) -> Void)? = nil
    var onOTPCopied: ((String) -> Void)? = nil

    var body: some View {
        let urgency = message.urgencyState(now: now, isVIP: isVIP)

        HStack(alignment: .top, spacing: 9) {
            // 未读蓝点（经典 Apple Mail 左侧指示器）
            Circle()
                .fill(message.isRead ? Color.clear : MailTheme.unreadBlue)
                .frame(width: 8, height: 8)
                .padding(.top, 13)

            SenderAvatar(name: message.senderDisplayName, email: message.fromAddress, size: 34)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.senderDisplayName)
                        .font(.system(size: 15.5, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)

                    if urgency.showsHighImportanceBadge {
                        Text("高重要")
                            .font(.system(size: 10, weight: message.isRead ? .semibold : .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                message.isRead ? MailTheme.urgentMutedBg : MailTheme.urgentBg,
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                            )
                            .foregroundStyle(message.isRead ? MailTheme.urgentMutedFg : MailTheme.urgentFg)
                            .fixedSize()
                    }

                    if message.isStarred {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(MailTheme.flagOrange)
                    }

                    Spacer(minLength: 4)

                    if message.hasAttachments {
                        Image(systemName: "paperclip")
                            .font(.system(size: 11.5))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }

                    if threadCount > 1 {
                        Text("\(threadCount)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(MailTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }

                    Text(DateFormatting.shortListTimestamp(message.receivedAt))
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }

                HStack(spacing: 6) {
                    Text(message.subject.isEmpty ? "（无主题）" : message.subject)
                        .font(.system(size: 14, weight: message.isRead ? .regular : .semibold))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if message.messageDirection == .inbound {
                        OriginBadge(origin: origin)
                    }
                }

                Text(message.previewText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .lineLimit(2)

                if !message.keyInfo.isEmpty {
                    KeyInfoBadgesView(
                        keyInfo: message.keyInfo,
                        compact: true,
                        freshOTPLabel: urgency.freshOTPAgeLabel,
                        onCopied: onCopied,
                        onOTPCopied: onOTPCopied
                    )
                    .padding(.top, 3)
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 12)
        .overlay(alignment: .leading) {
            if let barColor = MailTheme.color(for: urgency.accentBar) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 2,
                    topTrailingRadius: 2,
                    style: .continuous
                )
                .fill(barColor)
                .frame(width: 3)
                .padding(.vertical, 4)
            }
        }
        .contentShape(Rectangle())
    }
}
