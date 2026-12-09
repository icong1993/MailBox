import SwiftUI
import UIKit

/// 经典克制哑光纸感设计系统：明确回避 Liquid Glass 浮层与半透明大胶囊
enum MailTheme {
    static let canvas = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.047, green: 0.055, blue: 0.071, alpha: 1) // #0C0E12
            : UIColor(red: 0.949, green: 0.957, blue: 0.969, alpha: 1) // #F2F4F7
    })

    static let surface = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.082, green: 0.094, blue: 0.125, alpha: 1) // #151820
            : UIColor.white
    })

    static let subtleSurface = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.137, blue: 0.180, alpha: 1) // #1E232E
            : UIColor(red: 0.922, green: 0.933, blue: 0.953, alpha: 1) // #EBEEF3
    })

    static let divider = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.165, green: 0.192, blue: 0.247, alpha: 1) // #2A313F
            : UIColor(red: 0.863, green: 0.882, blue: 0.918, alpha: 1) // #DCE1EA
    })

    static let ink = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1) // #F2F4F8
            : UIColor(red: 0.082, green: 0.098, blue: 0.133, alpha: 1) // #151922
    })

    static let secondaryInk = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.600, green: 0.643, blue: 0.718, alpha: 1) // #99A4B7
            : UIColor(red: 0.369, green: 0.400, blue: 0.463, alpha: 1) // #5E6676
    })

    static let tertiaryInk = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.435, green: 0.478, blue: 0.561, alpha: 1)
            : UIColor(red: 0.541, green: 0.565, blue: 0.627, alpha: 1)
    })

    static let accent = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.357, green: 0.643, blue: 0.988, alpha: 1) // #5BA4FC
            : UIColor(red: 0.114, green: 0.424, blue: 0.878, alpha: 1) // #1D6CE0
    })

    static let flagOrange = Color(red: 0.93, green: 0.53, blue: 0.12)
    static let unreadBlue = Color(red: 0.114, green: 0.486, blue: 0.95)
    static let dangerRed = Color(red: 0.84, green: 0.24, blue: 0.20)
    static let successGreen = Color(red: 0.13, green: 0.58, blue: 0.36)
    static let digestPurple = Color(red: 0.46, green: 0.36, blue: 0.82)
    static let snoozeTeal = Color(red: 0.10, green: 0.56, blue: 0.66)

    static let otpBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.20, blue: 0.34, alpha: 1)
            : UIColor(red: 0.90, green: 0.95, blue: 1.00, alpha: 1)
    })

    static let otpFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.55, green: 0.78, blue: 1.00, alpha: 1)
            : UIColor(red: 0.08, green: 0.33, blue: 0.72, alpha: 1)
    })

    static let warnBg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.26, green: 0.19, blue: 0.08, alpha: 1)
            : UIColor(red: 0.99, green: 0.94, blue: 0.84, alpha: 1)
    })

    static let warnFg = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.98, green: 0.78, blue: 0.38, alpha: 1)
            : UIColor(red: 0.54, green: 0.34, blue: 0.04, alpha: 1)
    })

    static func color(for category: MailCategory?) -> Color {
        guard let category else { return secondaryInk }
        switch category {
        case .verification: return accent
        case .actionRequired: return flagOrange
        case .personal: return successGreen
        case .transaction: return Color(red: 0.15, green: 0.52, blue: 0.78)
        case .notification: return digestPurple
        case .newsletter: return Color(red: 0.55, green: 0.38, blue: 0.72)
        case .promotion: return Color(red: 0.78, green: 0.42, blue: 0.24)
        case .spam, .phishing: return dangerRed
        }
    }

    static func color(for origin: ForwardOrigin) -> Color {
        switch origin {
        case .gmail: return Color(red: 0.85, green: 0.26, blue: 0.21)
        case .outlook: return Color(red: 0.06, green: 0.47, blue: 0.84)
        case .direct: return Color(red: 0.92, green: 0.50, blue: 0.14)
        }
    }
}
