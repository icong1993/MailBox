import Foundation
import GRDB

struct MessageEntity: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    static let databaseTableName = "messages"

    var id: String
    var syncSeq: Int
    var threadId: String
    var direction: String
    var receivedAt: String
    var updatedAt: String
    var fromAddress: String
    var fromName: String?
    var toAddress: String
    var subject: String
    var snippet: String?
    var summary: String?
    var verificationCode: String?
    var amount: String?
    var deadline: String?
    var trackingNumber: String?
    var category: String?
    var importance: String?
    var confidence: Double?
    var action: String
    var path: String
    var escalated: Bool
    var dmarc: String
    var digested: Bool
    var hasRaw: Bool
    var hasAttachments: Bool
    var isRead: Bool
    var isStarred: Bool
    var archivedAt: String?
    var snoozedUntil: String?

    init(from dto: V1MessageSummaryDTO) {
        self.id = dto.id
        self.syncSeq = dto.syncSeq
        self.threadId = dto.threadId
        self.direction = dto.direction.rawValue
        self.receivedAt = dto.receivedAt
        self.updatedAt = dto.updatedAt
        self.fromAddress = dto.fromAddress
        self.fromName = dto.fromName
        self.toAddress = dto.toAddress
        self.subject = dto.subject
        self.snippet = dto.snippet
        self.summary = dto.summary
        self.verificationCode = dto.keyInfo.verificationCode
        self.amount = dto.keyInfo.amount
        self.deadline = dto.keyInfo.deadline
        self.trackingNumber = dto.keyInfo.trackingNumber
        self.category = dto.category?.rawValue
        self.importance = dto.importance?.rawValue
        self.confidence = dto.confidence
        self.action = dto.action.rawValue
        self.path = dto.path
        self.escalated = dto.escalated
        self.dmarc = dto.dmarc.rawValue
        self.digested = dto.digested
        self.hasRaw = dto.hasRaw
        self.hasAttachments = dto.hasAttachments
        self.isRead = dto.isRead
        self.isStarred = dto.isStarred
        self.archivedAt = dto.archivedAt
        self.snoozedUntil = dto.snoozedUntil
    }

    init(from dto: V1MessageDetailDTO) {
        self.id = dto.id
        self.syncSeq = dto.syncSeq
        self.threadId = dto.threadId
        self.direction = dto.direction.rawValue
        self.receivedAt = dto.receivedAt
        self.updatedAt = dto.updatedAt
        self.fromAddress = dto.fromAddress
        self.fromName = dto.fromName
        self.toAddress = dto.toAddress
        self.subject = dto.subject
        self.snippet = dto.snippet
        self.summary = dto.summary
        self.verificationCode = dto.keyInfo.verificationCode
        self.amount = dto.keyInfo.amount
        self.deadline = dto.keyInfo.deadline
        self.trackingNumber = dto.keyInfo.trackingNumber
        self.category = dto.category?.rawValue
        self.importance = dto.importance?.rawValue
        self.confidence = dto.confidence
        self.action = dto.action.rawValue
        self.path = dto.path
        self.escalated = dto.escalated
        self.dmarc = dto.dmarc.rawValue
        self.digested = dto.digested
        self.hasRaw = dto.hasRaw
        self.hasAttachments = dto.hasAttachments
        self.isRead = dto.isRead
        self.isStarred = dto.isStarred
        self.archivedAt = dto.archivedAt
        self.snoozedUntil = dto.snoozedUntil
    }

    var mailCategory: MailCategory? { category.flatMap(MailCategory.init(rawValue:)) }
    var mailImportance: MailImportance? { importance.flatMap(MailImportance.init(rawValue:)) }
    var storedAction: StoredAction { StoredAction(rawValue: action) ?? .forward }
    var messageDirection: MessageDirection { MessageDirection(rawValue: direction) ?? .inbound }
    var dmarcStatus: AuthStatus { AuthStatus(rawValue: dmarc) ?? .unknown }

    var keyInfo: KeyInfo {
        KeyInfo(
            verificationCode: verificationCode,
            amount: amount,
            deadline: deadline,
            trackingNumber: trackingNumber
        )
    }

    var senderDisplayName: String {
        SenderDisplayFormatter.displayName(fromName: fromName, fromAddress: fromAddress)
    }

    var previewText: String {
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return summary
        }
        if let snippet, !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return snippet
        }
        return "（无正文摘要）"
    }

    var receivedDate: Date {
        DateFormatting.parseISO8601(receivedAt) ?? .distantPast
    }

    static let freshOTPWindowSeconds: TimeInterval = 600
    static let freshOTPFutureSkewAllowanceSeconds: TimeInterval = 60

    func freshOTPAgeLabel(now: Date = Date()) -> String? {
        guard messageDirection == .inbound,
              archivedAt == nil,
              let code = verificationCode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !code.isEmpty else {
            return nil
        }

        let age = now.timeIntervalSince(receivedDate)
        guard age >= -Self.freshOTPFutureSkewAllowanceSeconds,
              age < Self.freshOTPWindowSeconds else {
            return nil
        }

        if age < 60 {
            return "刚刚"
        }
        return "\(Int(age / 60))分钟前"
    }

    func urgencyState(now: Date = Date(), isVIP: Bool = false) -> MessageUrgencyState {
        let otpLabel = freshOTPAgeLabel(now: now)
        let freshOTP = (otpLabel != nil)
        let high = (mailImportance == .high)

        let bar: MessageAccentBar
        if !isRead && archivedAt == nil {
            if freshOTP {
                bar = .freshOTP
            } else if high {
                bar = .highImportance
            } else if isVIP {
                bar = .vip
            } else {
                bar = .none
            }
        } else {
            bar = .none
        }

        // 新鲜验证码由实色蓝胶囊与蓝竖条作为单一视觉焦点，避免同时叠加红标失焦
        let showsHighBadge = high && !freshOTP
        return MessageUrgencyState(
            hasFreshOTP: freshOTP,
            freshOTPAgeLabel: otpLabel,
            isHighImportance: high,
            isVIP: isVIP,
            accentBar: bar,
            showsHighImportanceBadge: showsHighBadge
        )
    }
}

enum DateFormatting {
    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let mdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f
    }()

    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/M/d"
        return f
    }()

    private static let fullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    static func parseISO8601(_ raw: String) -> Date? {
        isoWithFraction.date(from: raw) ?? isoPlain.date(from: raw)
    }

    static func toISO8601(_ date: Date) -> String {
        isoWithFraction.string(from: date)
    }

    /// 类似 Apple Mail 的紧凑列表时间格式：今天 HH:mm / 昨天 / 本年内 M/d / 跨年 yyyy/M/d
    static func shortListTimestamp(_ raw: String, now: Date = Date()) -> String {
        guard let date = parseISO8601(raw) else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天"
        }
        if cal.component(.year, from: date) == cal.component(.year, from: now) {
            return mdFormatter.string(from: date)
        }
        return ymdFormatter.string(from: date)
    }

    static func fullTimestamp(_ raw: String) -> String {
        guard let date = parseISO8601(raw) else { return raw }
        return fullFormatter.string(from: date)
    }
}

enum SenderDisplayFormatter {
    private static let genericSystemLocals: Set<String> = [
        "noreply", "no-reply", "no_reply", "donotreply", "do-not-reply",
        "mailer", "mail", "notifications", "notification", "notify",
        "info", "support", "hello", "hi", "team", "service", "services",
        "news", "newsletter", "updates", "alerts", "alert", "billing",
        "receipts", "orders", "admin", "system", "postmaster", "bounce",
        "auto", "automated",
    ]

    private static let mailSubdomains: Set<String> = [
        "mail", "email", "notify", "notifications", "news", "mkt",
        "e", "m", "mg", "send", "sg", "alerts", "info", "em",
        "updates", "bounce", "mx", "www",
    ]

    private static let compoundPublicSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk",
        "com.cn", "net.cn", "org.cn", "gov.cn",
        "com.hk", "com.tw", "co.jp", "ne.jp", "or.jp",
        "com.au", "net.au", "com.sg", "com.br",
    ]

    static func displayName(fromName: String?, fromAddress: String) -> String {
        let trimChars = CharacterSet(charactersIn: "\"'").union(.whitespacesAndNewlines)
        let cleanedAddr = fromAddress.trimmingCharacters(in: .whitespacesAndNewlines)

        if let rawName = fromName {
            let cleanedName = rawName.trimmingCharacters(in: trimChars)
            if !cleanedName.isEmpty && cleanedName.lowercased() != cleanedAddr.lowercased() {
                return cleanedName
            }
        }

        let parts = cleanedAddr.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return cleanedAddr }
        let localPart = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        let domainPart = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !localPart.isEmpty, !domainPart.isEmpty else { return cleanedAddr }

        let baseLocal = localPart.split(separator: "+", maxSplits: 1).first.map(String.init) ?? localPart
        let lowerLocal = baseLocal.lowercased()

        if genericSystemLocals.contains(lowerLocal) {
            if let brand = formatBrandFromDomain(domainPart) {
                return brand
            }
            return cleanedAddr
        }

        let tokens = baseLocal
            .split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if !tokens.isEmpty {
            let formatted = tokens.map(capitalizeWord).joined(separator: " ")
            if formatted.count >= 2 && formatted.contains(where: \.isLetter) {
                return formatted
            }
        }

        return cleanedAddr
    }

    static func shouldShowAddressSubtitle(displayName: String, fromAddress: String) -> Bool {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            != fromAddress.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func formatBrandFromDomain(_ domain: String) -> String? {
        var labels = domain.lowercased()
            .split(separator: ".")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !labels.isEmpty else { return nil }

        if labels.count >= 3 {
            let lastTwo = "\(labels[labels.count - 2]).\(labels[labels.count - 1])"
            if compoundPublicSuffixes.contains(lastTwo) {
                labels.removeLast(2)
            } else {
                labels.removeLast()
            }
        } else if labels.count >= 2 {
            labels.removeLast()
        }

        while labels.count > 1, let first = labels.first, mailSubdomains.contains(first) {
            labels.removeFirst()
        }

        guard let brandRaw = labels.last,
              brandRaw.contains(where: \.isLetter) else {
            return nil
        }

        if (2...3).contains(brandRaw.count), brandRaw.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return brandRaw.uppercased()
        }
        return capitalizeWord(brandRaw)
    }

    private static func capitalizeWord(_ raw: String) -> String {
        guard let first = raw.first else { return raw }
        return String(first).uppercased() + raw.dropFirst().lowercased()
    }
}
