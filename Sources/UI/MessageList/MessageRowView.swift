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
            Circle()
                .fill(message.isRead ? Color.clear : MailTheme.unreadBlue)
                .frame(width: 7, height: 7)
                .padding(.top, 14)

            SenderAvatar(name: message.senderDisplayName, email: message.fromAddress, size: 36)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(message.senderDisplayName)
                        .font(.system(size: 15.5, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)

                    if message.messageDirection == .inbound {
                        OriginBadge(origin: origin, style: .inline)
                    }

                    if urgency.showsHighImportanceBadge {
                        Text("高重要")
                            .font(.system(size: 10, weight: message.isRead ? .semibold : .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                message.isRead ? MailTheme.urgentMutedBg : MailTheme.urgentBg,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                            )
                            .foregroundStyle(message.isRead ? MailTheme.urgentMutedFg : MailTheme.urgentFg)
                            .fixedSize()
                    }

                    if message.isStarred {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(MailTheme.flagOrange)
                    }

                    Spacer(minLength: 4)

                    if message.hasAttachments {
                        Image(systemName: "paperclip")
                            .font(.system(size: 11))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }

                    if threadCount > 1 {
                        Text("\(threadCount)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                MailTheme.subtleSurface,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                            )
                            .foregroundStyle(MailTheme.secondaryInk)
                    }

                    Text(DateFormatting.shortListTimestamp(message.receivedAt))
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.tertiaryInk)
                }

                Text(message.subject.isEmpty ? "（无主题）" : message.subject)
                    .font(.system(size: 14.5, weight: message.isRead ? .regular : .semibold))
                    .foregroundStyle(MailTheme.ink)
                    .lineLimit(1)

                Text(message.previewText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .lineSpacing(1.5)
                    .lineLimit(2)

                if !message.keyInfo.isEmpty {
                    KeyInfoBadgesView(
                        keyInfo: message.keyInfo,
                        compact: true,
                        freshOTPLabel: urgency.freshOTPAgeLabel,
                        onCopied: onCopied,
                        onOTPCopied: onOTPCopied
                    )
                    .padding(.top, 2)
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
                    bottomTrailingRadius: 1.5,
                    topTrailingRadius: 1.5,
                    style: .continuous
                )
                .fill(barColor)
                .frame(width: 2.5)
                .padding(.vertical, 5)
            }
        }
        .contentShape(Rectangle())
    }
}
