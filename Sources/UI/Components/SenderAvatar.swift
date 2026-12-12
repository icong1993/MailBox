import SwiftUI
import UIKit

struct SenderAvatar: View {
    let name: String
    let email: String
    var size: CGFloat = 38

    private struct AvatarTone {
        let bg: Color
        let fg: Color
    }

    private static let palette: [AvatarTone] = [
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.090, green: 0.141, blue: 0.239, alpha: 1) // #17243D
                    : UIColor(red: 0.922, green: 0.945, blue: 0.988, alpha: 1) // #EBF1FC
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.557, green: 0.714, blue: 1.000, alpha: 1) // #8EB6FF
                    : UIColor(red: 0.118, green: 0.286, blue: 0.620, alpha: 1) // #1E499E
            })
        ),
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.125, green: 0.114, blue: 0.220, alpha: 1) // #201D38
                    : UIColor(red: 0.937, green: 0.929, blue: 0.984, alpha: 1) // #EFEDFB
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.694, green: 0.659, blue: 1.000, alpha: 1) // #B1A8FF
                    : UIColor(red: 0.286, green: 0.239, blue: 0.620, alpha: 1) // #493D9E
            })
        ),
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.102, green: 0.133, blue: 0.188, alpha: 1) // #1A2230
                    : UIColor(red: 0.918, green: 0.937, blue: 0.961, alpha: 1) // #EAEFF5
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.620, green: 0.706, blue: 0.820, alpha: 1) // #9EB4D1
                    : UIColor(red: 0.212, green: 0.286, blue: 0.388, alpha: 1) // #364963
            })
        ),
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.082, green: 0.165, blue: 0.149, alpha: 1) // #152A26
                    : UIColor(red: 0.906, green: 0.953, blue: 0.941, alpha: 1) // #E7F3F0
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.463, green: 0.788, blue: 0.722, alpha: 1) // #76C9B8
                    : UIColor(red: 0.110, green: 0.369, blue: 0.325, alpha: 1) // #1C5E53
            })
        ),
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.110, green: 0.129, blue: 0.161, alpha: 1) // #1C2129
                    : UIColor(red: 0.929, green: 0.937, blue: 0.949, alpha: 1) // #EDEFF2
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.659, green: 0.702, blue: 0.769, alpha: 1) // #A8B3C4
                    : UIColor(red: 0.247, green: 0.294, blue: 0.369, alpha: 1) // #3F4B5E
            })
        ),
        AvatarTone(
            bg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.106, green: 0.125, blue: 0.161, alpha: 1) // #1B2029
                    : UIColor(red: 0.918, green: 0.925, blue: 0.937, alpha: 1) // #EAECEF
            }),
            fg: Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark
                    ? UIColor(red: 0.737, green: 0.773, blue: 0.831, alpha: 1) // #BCC5D4
                    : UIColor(red: 0.169, green: 0.208, blue: 0.278, alpha: 1) // #2B3547
            })
        ),
    ]

    private var initial: String {
        let source = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = source.isEmpty ? email : source
        guard let first = target.first else { return "?" }
        return String(first).uppercased()
    }

    private var tone: AvatarTone {
        let key = email.lowercased()
        var hash = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return Self.palette[abs(hash) % Self.palette.count]
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(tone.bg)
            Circle()
                .strokeBorder(MailTheme.divider.opacity(0.9), lineWidth: 1)
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(tone.fg)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
