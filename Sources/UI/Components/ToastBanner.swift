import SwiftUI

struct ToastBanner: View {
    let message: String
    var isError: Bool = false
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isError ? MailTheme.dangerRed : MailTheme.successGreen)
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(MailTheme.ink)
                .lineLimit(2)

            if let actionTitle, !actionTitle.isEmpty, let onAction {
                Button {
                    onAction()
                } label: {
                    Text(actionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(MailTheme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            MailTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            MailTheme.elevatedSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(isError ? MailTheme.dangerRed.opacity(0.35) : MailTheme.divider, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        .padding(.horizontal, 16)
    }
}

struct UndoSendBar: View {
    let remainingSeconds: Int
    let recipientSummary: String
    let onUndo: () -> Void
    let onSendNow: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("正在发送（\(remainingSeconds)s）")
                    .font(.system(size: 13.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(recipientSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer()
            Button("立即发", action: onSendNow)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            Button(action: onUndo) {
                Text("撤销发送")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Color.white.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                    )
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            MailTheme.inverseSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
        .padding(.horizontal, 12)
    }
}
