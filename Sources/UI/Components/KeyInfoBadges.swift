import SwiftUI
import UIKit

struct KeyInfoBadgesView: View {
    let keyInfo: KeyInfo
    var compact: Bool = true
    var onCopied: ((String) -> Void)? = nil

    var body: some View {
        if !keyInfo.isEmpty {
            HStack(spacing: 6) {
                if let otp = keyInfo.verificationCode, !otp.isEmpty {
                    Button {
                        UIPasteboard.general.string = otp
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCopied?("已复制验证码 \(otp)")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text(otp)
                                .font(.system(size: compact ? 12 : 13, weight: .bold, design: .monospaced))
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9, weight: .semibold))
                                .opacity(0.75)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, compact ? 3 : 5)
                        .background(MailTheme.otpBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .foregroundStyle(MailTheme.otpFg)
                    }
                    .buttonStyle(.plain)
                }

                if let amount = keyInfo.amount, !amount.isEmpty {
                    pill(icon: "yensign.circle", text: amount, bg: MailTheme.warnBg, fg: MailTheme.warnFg)
                }

                if let deadline = keyInfo.deadline, !deadline.isEmpty {
                    pill(icon: "calendar", text: deadline, bg: MailTheme.subtleSurface, fg: MailTheme.ink)
                }

                if let tracking = keyInfo.trackingNumber, !tracking.isEmpty {
                    Button {
                        UIPasteboard.general.string = tracking
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCopied?("已复制单号 \(tracking)")
                    } label: {
                        pill(icon: "shippingbox", text: tracking, bg: MailTheme.subtleSurface, fg: MailTheme.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .lineLimit(1)
        }
    }

    private func pill(icon: String, text: String, bg: Color, fg: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
            Text(text)
                .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, compact ? 3 : 5)
        .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .foregroundStyle(fg)
    }
}

struct OriginBadge: View {
    let origin: ForwardOrigin

    var body: some View {
        Text(origin.displayName)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(MailTheme.color(for: origin).opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .foregroundStyle(MailTheme.color(for: origin))
    }
}
