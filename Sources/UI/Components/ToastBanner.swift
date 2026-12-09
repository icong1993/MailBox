import SwiftUI

struct ToastBanner: View {
    let message: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isError ? MailTheme.dangerRed : MailTheme.successGreen)
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(MailTheme.ink)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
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
                    .foregroundStyle(.white)
                Text(recipientSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            }
            Spacer()
            Button("立即发", action: onSendNow)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            Button(action: onUndo) {
                Text("撤销发送")
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(red: 0.11, green: 0.13, blue: 0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 12)
    }
}
