import Foundation

enum MailCategory: String, Codable, CaseIterable, Hashable, Sendable {
    case verification
    case actionRequired = "action_required"
    case personal
    case transaction
    case notification
    case newsletter
    case promotion
    case spam
    case phishing

    var displayName: String {
        switch self {
        case .verification: return "验证码"
        case .actionRequired: return "待办事项"
        case .personal: return "个人来信"
        case .transaction: return "交易账单"
        case .notification: return "系统通知"
        case .newsletter: return "订阅周刊"
        case .promotion: return "推广促销"
        case .spam: return "垃圾邮件"
        case .phishing: return "钓鱼风险"
        }
    }

    var systemImage: String {
        switch self {
        case .verification: return "key.fill"
        case .actionRequired: return "exclamationmark.circle.fill"
        case .personal: return "person.fill"
        case .transaction: return "creditcard.fill"
        case .notification: return "bell.fill"
        case .newsletter: return "newspaper.fill"
        case .promotion: return "tag.fill"
        case .spam: return "nosign"
        case .phishing: return "exclamationmark.shield.fill"
        }
    }
}

enum MailImportance: String, Codable, CaseIterable, Hashable, Sendable {
    case high
    case normal
    case low

    var displayName: String {
        switch self {
        case .high: return "高重要"
        case .normal: return "普通"
        case .low: return "低优先"
        }
    }
}

enum MailAction: String, Codable, CaseIterable, Hashable, Sendable {
    case forward
    case inbox
    case quarantine

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "digest" {
            self = .inbox
            return
        }
        guard let parsed = MailAction(rawValue: raw) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Invalid MailAction: \(raw)")
            )
        }
        self = parsed
    }

    var displayName: String {
        switch self {
        case .forward: return "焦点直达"
        case .inbox: return "普通收件"
        case .quarantine: return "静默隔离"
        }
    }

    var systemImage: String {
        switch self {
        case .forward: return "tray.fill"
        case .inbox: return "tray"
        case .quarantine: return "shield.slash.fill"
        }
    }
}

enum StoredAction: String, Codable, Hashable, Sendable {
    case forward
    case inbox
    case quarantine
    case sent

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "digest" {
            self = .inbox
            return
        }
        guard let parsed = StoredAction(rawValue: raw) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Invalid StoredAction: \(raw)")
            )
        }
        self = parsed
    }

    var displayName: String {
        switch self {
        case .forward: return "焦点"
        case .inbox: return "收件"
        case .quarantine: return "隔离"
        case .sent: return "已发送"
        }
    }
}

enum MessageDirection: String, Codable, Hashable, Sendable {
    case inbound
    case outbound
}

enum DecisionSource: String, Codable, Hashable, Sendable {
    case rule
    case ai
    case fallback
    case user

    var displayName: String {
        switch self {
        case .rule: return "发件人规则"
        case .ai: return "AI 分类"
        case .fallback: return "安全兜底"
        case .user: return "手动纠正"
        }
    }
}

enum AuthStatus: String, Codable, Hashable, Sendable {
    case pass
    case fail
    case softfail
    case neutral
    case none
    case error
    case unknown
}

struct AuthResult: Codable, Hashable, Sendable {
    let spf: AuthStatus
    let dkim: AuthStatus
    let dmarc: AuthStatus
    let authservId: String?
    let arc: AuthStatus?
}

struct MailAddress: Codable, Hashable, Sendable, Identifiable {
    let address: String
    let name: String?

    var id: String { address.lowercased() }

    var displayLabel: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return address
    }

    var formattedFull: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(name) <\(address)>"
        }
        return address
    }
}

struct KeyInfo: Codable, Hashable, Sendable {
    let verificationCode: String?
    let amount: String?
    let deadline: String?
    let trackingNumber: String?

    static let empty = KeyInfo(verificationCode: nil, amount: nil, deadline: nil, trackingNumber: nil)

    var isEmpty: Bool {
        verificationCode == nil && amount == nil && deadline == nil && trackingNumber == nil
    }

    nonisolated static func amountSymbolName(for amount: String) -> String {
        let trimmed = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()

        if trimmed.contains("¥")
            || trimmed.contains("￥")
            || trimmed.contains("元")
            || trimmed.contains("円")
            || upper.contains("CNY")
            || upper.contains("RMB")
            || upper.contains("JPY") {
            return "yensign.circle"
        }

        if trimmed.contains("$")
            || upper.contains("USD")
            || upper.contains("HKD")
            || upper.contains("CAD")
            || upper.contains("AUD")
            || upper.contains("SGD")
            || upper.contains("TWD")
            || upper.contains("NZD")
            || upper.contains("MOP") {
            return "dollarsign.circle"
        }

        if trimmed.contains("€") || upper.contains("EUR") {
            return "eurosign.circle"
        }

        if trimmed.contains("£") || upper.contains("GBP") {
            return "sterlingsign.circle"
        }

        return "banknote"
    }
}

struct ClassifierStep: Codable, Hashable, Sendable {
    let classifier: String
    let ok: Bool
    let category: MailCategory?
    let confidence: Double?
    let error: String?
}

struct ClassifierTrace: Codable, Hashable, Sendable {
    let resolvedBy: String
    let escalation: String?
    let steps: [ClassifierStep]
}

enum MailboxViewKind: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case focus
    case inbox
    case quarantine
    case snoozed
    case sent
    case starred
    case archived
    case all

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "digest" {
            self = .inbox
            return
        }
        guard let parsed = MailboxViewKind(rawValue: raw) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Invalid MailboxViewKind: \(raw)")
            )
        }
        self = parsed
    }

    var title: String {
        switch self {
        case .focus: return "焦点收件箱"
        case .inbox: return "普通收件"
        case .quarantine: return "静默隔离"
        case .snoozed: return "稍后提醒"
        case .sent: return "已发送"
        case .starred: return "旗标邮件"
        case .archived: return "归档"
        case .all: return "全部邮件"
        }
    }

    var systemImage: String {
        switch self {
        case .focus: return "tray.fill"
        case .inbox: return "tray"
        case .quarantine: return "shield.slash.fill"
        case .snoozed: return "clock.fill"
        case .sent: return "paperplane.fill"
        case .starred: return "flag.fill"
        case .archived: return "archivebox.fill"
        case .all: return "tray.2.fill"
        }
    }
}

enum BatchOp: String, Codable, Sendable {
    case markRead = "mark_read"
    case markUnread = "mark_unread"
    case star
    case unstar
    case archive
    case unarchive
    case delete
}

enum AiTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case professional
    case concise
    case friendly
    case casual
    case firm

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .professional: return "专业正式"
        case .concise: return "精简干练"
        case .friendly: return "友好温和"
        case .casual: return "轻松自然"
        case .firm: return "明确坚定"
        }
    }
}

/// 根据收信别名推断来源（优先匹配用户设置的转发别名，未设置时按地址关键词兜底识别）
enum ForwardOrigin: String, CaseIterable, Hashable, Identifiable, Sendable {
    case gmail
    case outlook
    case netease163
    case direct

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gmail: return "Gmail"
        case .outlook: return "Outlook"
        case .netease163: return "163 邮箱"
        case .direct: return "域名直收"
        }
    }

    static func detect(
        toAddress: String,
        gmailAlias: String,
        outlookAlias: String,
        neteaseAlias: String = ""
    ) -> ForwardOrigin {
        let lower = toAddress.lowercased()
        let g = gmailAlias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let o = outlookAlias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let n = neteaseAlias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !g.isEmpty && lower.contains(g) { return .gmail }
        if !o.isEmpty && lower.contains(o) { return .outlook }
        if !n.isEmpty && lower.contains(n) { return .netease163 }
        if lower.contains("gmail") { return .gmail }
        if lower.contains("outlook") { return .outlook }
        if lower.contains("163") { return .netease163 }
        return .direct
    }
}

enum MailboxDestination: Hashable, Sendable {
    case view(MailboxViewKind)
    case keyInfoOnly
    case origin(ForwardOrigin)
    case drafts
    case glance
}

enum OTPCopyAction: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case copyOnly = "copy_only"
    case markRead = "mark_read"
    case archive = "archive"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .copyOnly: return "仅复制"
        case .markRead: return "自动标为已读"
        case .archive: return "自动归档"
        }
    }

    var subtitle: String {
        switch self {
        case .copyOnly: return "复制验证码到剪贴板，不修改邮件状态"
        case .markRead: return "复制验证码后自动将邮件标为已读"
        case .archive: return "复制验证码后自动标为已读并归档"
        }
    }
}

enum MessageAccentBar: Hashable, Sendable {
    case none
    case freshOTP
    case highImportance
    case vip
}

struct MessageUrgencyState: Hashable, Sendable {
    let hasFreshOTP: Bool
    let freshOTPAgeLabel: String?
    let isHighImportance: Bool
    let isVIP: Bool
    let accentBar: MessageAccentBar
    let showsHighImportanceBadge: Bool
}

enum LaunchDestination: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case glance
    case focus
    case mailboxes

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .glance: return "AI 速览"
        case .focus: return "焦点收件箱"
        case .mailboxes: return "邮箱总览"
        }
    }

    var subtitle: String {
        switch self {
        case .glance: return "打开 App 优先进入 AI 速览，快速掌握重点来信与待办"
        case .focus: return "打开 App 直接进入焦点收件箱，顶部附带 AI 速览条"
        case .mailboxes: return "打开 App 停留在邮箱总览，顶部展示 AI 速览摘要卡"
        }
    }
}
