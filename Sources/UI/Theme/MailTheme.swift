import SwiftUI
import UIKit

/// 经典蓝白旗舰（Refined Classic Pro）哑光实色设计系统：明确回避 Liquid Glass 浮层与半透明大胶囊
enum MailTheme {
    enum Radius {
        static let card: CGFloat = 12
        static let control: CGFloat = 8
        static let badge: CGFloat = 6
        static let compactBadge: CGFloat = 5
    }

    enum Spacing {
        static let pageH: CGFloat = 14
        static let cardPad: CGFloat = 14
        static let sectionGap: CGFloat = 14
    }

    // MARK: - 底层自适应 UIColor 单一事实源

    static let canvasUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.039, green: 0.055, blue: 0.086, alpha: 1) // #0A0E16
            : UIColor(red: 0.953, green: 0.961, blue: 0.976, alpha: 1) // #F3F5F9
    }

    static let surfaceUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.071, green: 0.094, blue: 0.141, alpha: 1) // #121824
            : UIColor.white                                           // #FFFFFF
    }

    static let elevatedSurfaceUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.090, green: 0.122, blue: 0.180, alpha: 1) // #171F2E
            : UIColor.white                                           // #FFFFFF
    }

    static let subtleSurfaceUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.106, green: 0.137, blue: 0.200, alpha: 1) // #1B2333
            : UIColor(red: 0.918, green: 0.937, blue: 0.965, alpha: 1) // #EAEFF6
    }

    static let dividerUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.153, green: 0.196, blue: 0.278, alpha: 1) // #273247
            : UIColor(red: 0.863, green: 0.890, blue: 0.933, alpha: 1) // #DCE3EE
    }

    static let inkUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.961, blue: 0.984, alpha: 1) // #F1F5FB
            : UIColor(red: 0.063, green: 0.090, blue: 0.149, alpha: 1) // #101726
    }

    static let secondaryInkUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.580, green: 0.639, blue: 0.737, alpha: 1) // #94A3BC
            : UIColor(red: 0.333, green: 0.384, blue: 0.478, alpha: 1) // #55627A
    }

    static let tertiaryInkUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.392, green: 0.455, blue: 0.557, alpha: 1) // #64748E
            : UIColor(red: 0.537, green: 0.588, blue: 0.678, alpha: 1) // #8996AD
    }

    static let accentUIColor = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.361, green: 0.639, blue: 1.000, alpha: 1) // #5CA3FF
            : UIColor(red: 0.106, green: 0.353, blue: 0.878, alpha: 1) // #1B5AE0
    }

    // MARK: - SwiftUI 语义色彩体系

    static let canvas = Color(uiColor: canvasUIColor)
    static let surface = Color(uiColor: surfaceUIColor)
    static let elevatedSurface = Color(uiColor: elevatedSurfaceUIColor)
    static let subtleSurface = Color(uiColor: subtleSurfaceUIColor)
    static let divider = Color(uiColor: dividerUIColor)
    static let ink = Color(uiColor: inkUIColor)
    static let secondaryInk = Color(uiColor: secondaryInkUIColor)
    static let tertiaryInk = Color(uiColor: tertiaryInkUIColor)
    static let accent = Color(uiColor: accentUIColor)

    static let accentSoft = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.090, green: 0.153, blue: 0.259, alpha: 1) // #172742
            : UIColor(red: 0.910, green: 0.941, blue: 0.996, alpha: 1) // #E8F0FE
    })

    static let selectedRowBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.133, blue: 0.220, alpha: 1) // #162238
            : UIColor(red: 0.922, green: 0.949, blue: 0.996, alpha: 1) // #EBF2FE
    })

    static let inverseSurface = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.161, blue: 0.231, alpha: 1) // #1E293B
            : UIColor(red: 0.063, green: 0.090, blue: 0.149, alpha: 1) // #101726
    })

    static let unreadBlue = Color(uiColor: accentUIColor)

    static let flagOrange = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 1) // #F59E0B
            : UIColor(red: 0.851, green: 0.467, blue: 0.024, alpha: 1) // #D97706
    })

    static let dangerRed = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.949, green: 0.392, blue: 0.341, alpha: 1) // #F26457
            : UIColor(red: 0.788, green: 0.212, blue: 0.169, alpha: 1) // #C9362B
    })

    static let successGreen = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.290, green: 0.871, blue: 0.502, alpha: 1) // #4ADE80
            : UIColor(red: 0.082, green: 0.502, blue: 0.239, alpha: 1) // #15803D
    })

    static let successBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.169, blue: 0.118, alpha: 1) // #132B1E
            : UIColor(red: 0.902, green: 0.965, blue: 0.925, alpha: 1) // #E6F6EC
    })

    static let digestPurple = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.608, green: 0.565, blue: 1.000, alpha: 1) // #9B90FF
            : UIColor(red: 0.357, green: 0.298, blue: 0.902, alpha: 1) // #5B4CE6
    })

    static let aiSoftBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.129, green: 0.118, blue: 0.259, alpha: 1) // #211E42
            : UIColor(red: 0.933, green: 0.925, blue: 0.992, alpha: 1) // #EEECFD
    })

    static let snoozeTeal = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1) // #2DD4BF
            : UIColor(red: 0.059, green: 0.463, blue: 0.431, alpha: 1) // #0F766E
    })

    static let otpBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.090, green: 0.165, blue: 0.290, alpha: 1) // #172A4A
            : UIColor(red: 0.910, green: 0.941, blue: 0.996, alpha: 1) // #E8F0FE
    })

    static let otpFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.557, green: 0.753, blue: 1.000, alpha: 1) // #8EC0FF
            : UIColor(red: 0.086, green: 0.286, blue: 0.722, alpha: 1) // #1649B8
    })

    static let otpFreshBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1) // #2563EB
            : UIColor(red: 0.106, green: 0.353, blue: 0.878, alpha: 1) // #1B5AE0
    })

    static let otpFreshFg = Color.white

    static let otpFreshDot = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.722, green: 0.855, blue: 1.000, alpha: 1) // #B8DAFF
            : UIColor(red: 0.647, green: 0.800, blue: 1.000, alpha: 1) // #A5CCFF
    })

    static let urgentBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.208, green: 0.094, blue: 0.098, alpha: 1) // #351819
            : UIColor(red: 0.992, green: 0.925, blue: 0.922, alpha: 1) // #FDECEB
    })

    static let urgentFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.482, blue: 0.439, alpha: 1) // #F57B70
            : UIColor(red: 0.788, green: 0.212, blue: 0.169, alpha: 1) // #C9362B
    })

    static let urgentMutedBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.153, green: 0.102, blue: 0.110, alpha: 1) // #271A1C
            : UIColor(red: 0.965, green: 0.929, blue: 0.929, alpha: 1) // #F6EDED
    })

    static let urgentMutedFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.737, green: 0.510, blue: 0.494, alpha: 1) // #BC827E
            : UIColor(red: 0.612, green: 0.341, blue: 0.325, alpha: 1) // #9C5753
    })

    static let urgentBarOTP = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.361, green: 0.639, blue: 1.000, alpha: 1) // #5CA3FF
            : UIColor(red: 0.106, green: 0.353, blue: 0.878, alpha: 1) // #1B5AE0
    })

    static let urgentBarHigh = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.949, green: 0.392, blue: 0.341, alpha: 1) // #F26457
            : UIColor(red: 0.851, green: 0.231, blue: 0.188, alpha: 1) // #D93B30
    })

    static let vipGold = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.753, blue: 0.267, alpha: 1) // #F5C044
            : UIColor(red: 0.722, green: 0.490, blue: 0.043, alpha: 1) // #B87D0B
    })

    static func color(for bar: MessageAccentBar) -> Color? {
        switch bar {
        case .none: return nil
        case .freshOTP: return urgentBarOTP
        case .highImportance: return urgentBarHigh
        case .vip: return vipGold
        }
    }

    static let warnBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.188, green: 0.145, blue: 0.063, alpha: 1) // #302510
            : UIColor(red: 0.996, green: 0.953, blue: 0.839, alpha: 1) // #FEF3D6
    })

    static let warnFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.722, blue: 0.286, alpha: 1) // #F5B849
            : UIColor(red: 0.588, green: 0.365, blue: 0.031, alpha: 1) // #965D08
    })

    static func color(for category: MailCategory?) -> Color {
        guard let category else { return secondaryInk }
        switch category {
        case .verification: return accent
        case .actionRequired: return flagOrange
        case .personal: return successGreen
        case .transaction:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.388, green: 0.702, blue: 0.929, alpha: 1)
                    : UIColor(red: 0.133, green: 0.459, blue: 0.702, alpha: 1)
            })
        case .notification: return digestPurple
        case .newsletter:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.690, green: 0.580, blue: 0.882, alpha: 1)
                    : UIColor(red: 0.431, green: 0.329, blue: 0.620, alpha: 1)
            })
        case .promotion:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.878, green: 0.596, blue: 0.427, alpha: 1)
                    : UIColor(red: 0.667, green: 0.384, blue: 0.220, alpha: 1)
            })
        case .spam, .phishing: return dangerRed
        }
    }

    static func color(for origin: ForwardOrigin) -> Color {
        switch origin {
        case .gmail:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.878, green: 0.424, blue: 0.376, alpha: 1) // #E06C60
                    : UIColor(red: 0.784, green: 0.263, blue: 0.212, alpha: 1) // #C84336
            })
        case .outlook:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.361, green: 0.639, blue: 1.000, alpha: 1) // #5CA3FF
                    : UIColor(red: 0.114, green: 0.392, blue: 0.729, alpha: 1) // #1D64BA
            })
        case .netease163:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.949, green: 0.408, blue: 0.424, alpha: 1) // #F2686C
                    : UIColor(red: 0.784, green: 0.086, blue: 0.114, alpha: 1) // #C8161D
            })
        case .direct:
            return Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.878, green: 0.596, blue: 0.282, alpha: 1) // #E09848
                    : UIColor(red: 0.722, green: 0.420, blue: 0.102, alpha: 1) // #B86B1A
            })
        }
    }
}

// MARK: - 统一卡片与表单视图修饰器

extension View {
    func mailCard(
        padding: CGFloat = MailTheme.Spacing.cardPad,
        cornerRadius: CGFloat = MailTheme.Radius.card
    ) -> some View {
        self
            .padding(padding)
            .background(
                MailTheme.surface,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(MailTheme.divider, lineWidth: 1)
            )
    }

    func mailInsetCard(
        padding: CGFloat = 11,
        cornerRadius: CGFloat = MailTheme.Radius.control
    ) -> some View {
        self
            .padding(padding)
            .background(
                MailTheme.subtleSurface,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(MailTheme.divider, lineWidth: 1)
            )
    }

    func mailBottomBarChrome() -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(MailTheme.divider)
                .frame(height: 0.5)
            self.background(MailTheme.surface)
        }
    }

    func mailFormCanvas() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(MailTheme.canvas)
    }
}
