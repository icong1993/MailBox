import SwiftUI

struct SenderAvatar: View {
    let name: String
    let email: String
    var size: CGFloat = 38

    private static let palette: [Color] = [
        Color(red: 0.22, green: 0.46, blue: 0.78),
        Color(red: 0.18, green: 0.56, blue: 0.46),
        Color(red: 0.56, green: 0.36, blue: 0.72),
        Color(red: 0.78, green: 0.42, blue: 0.24),
        Color(red: 0.24, green: 0.54, blue: 0.64),
        Color(red: 0.68, green: 0.32, blue: 0.46),
        Color(red: 0.44, green: 0.48, blue: 0.58),
    ]

    private var initial: String {
        let source = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = source.isEmpty ? email : source
        guard let first = target.first else { return "?" }
        return String(first).uppercased()
    }

    private var bgColor: Color {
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
                .fill(bgColor)
            Text(initial)
                .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
