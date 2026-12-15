import SwiftUI
import UIKit

struct KeyInfoBadgesView: View {
    let keyInfo: KeyInfo
    var compact: Bool = true
    var freshOTPLabel: String? = nil
    var onCopied: ((String) -> Void)? = nil
    var onOTPCopied: ((String) -> Void)? = nil

    static func formattedOTP(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 6, trimmed.allSatisfy(\.isNumber) {
            return "\(trimmed.prefix(3)) \(trimmed.suffix(3))"
        }
        return trimmed
    }

    var body: some View {
        if !keyInfo.isEmpty {
            HStack(spacing: 6) {
                if let otp = keyInfo.verificationCode, !otp.isEmpty {
                    let isFreshOTP = !(freshOTPLabel?.isEmpty ?? true)
                    Button {
                        UIPasteboard.general.string = otp
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if let onOTPCopied {
                            onOTPCopied(otp)
                        } else {
                            onCopied?("已复制验证码 \(otp)")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isFreshOTP {
                                Circle()
                                    .fill(MailTheme.otpFreshDot)
                                    .frame(width: 5, height: 5)
                            } else {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            Text(Self.formattedOTP(otp))
                                .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .monospaced))
                            if let freshOTPLabel, !freshOTPLabel.isEmpty {
                                Text("· \(freshOTPLabel)")
                                    .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                                    .opacity(0.92)
                            }
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5, weight: .semibold))
                                .opacity(isFreshOTP ? 0.85 : 0.72)
                        }
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, compact ? 3.5 : 5)
                        .background(
                            isFreshOTP ? MailTheme.otpFreshBg : MailTheme.otpBg,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                .stroke(isFreshOTP ? Color.clear : MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(isFreshOTP ? MailTheme.otpFreshFg : MailTheme.otpFg)
                    }
                    .buttonStyle(.plain)
                }

                if let amount = keyInfo.amount, !amount.isEmpty {
                    pill(icon: KeyInfo.amountSymbolName(for: amount), iconColor: MailTheme.flagOrange, text: amount)
                }

                if let deadline = keyInfo.deadline, !deadline.isEmpty {
                    pill(icon: "calendar", iconColor: MailTheme.secondaryInk, text: deadline)
                }

                if let tracking = keyInfo.trackingNumber, !tracking.isEmpty {
                    Button {
                        UIPasteboard.general.string = tracking
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCopied?("已复制单号 \(tracking)")
                    } label: {
                        pill(icon: "shippingbox", iconColor: MailTheme.secondaryInk, text: tracking)
                    }
                    .buttonStyle(.plain)
                }
            }
            .lineLimit(1)
        }
    }

    private func pill(icon: String, iconColor: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(iconColor)
            Text(text)
                .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(MailTheme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, compact ? 3 : 5)
        .background(
            MailTheme.subtleSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }
}

enum OriginBadgeStyle {
    case inline
    case pill
}

struct OriginBadge: View {
    let origin: ForwardOrigin
    var style: OriginBadgeStyle = .pill

    var body: some View {
        switch style {
        case .inline:
            Text("· \(origin.displayName)")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(MailTheme.tertiaryInk)
                .lineLimit(1)
                .fixedSize()
        case .pill:
            HStack(spacing: 4) {
                Circle()
                    .fill(MailTheme.color(for: origin))
                    .frame(width: 5, height: 5)
                Text(origin.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                MailTheme.subtleSurface,
                in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    .stroke(MailTheme.divider, lineWidth: 1)
            )
        }
    }
}
