import Foundation

struct V1MeResponse: Codable, Sendable {
    let id: String
    let email: String
    let scopes: [String]
    let timezone: String
    let sender: MailAddress
    let destination: String
}

struct V1CapabilitiesResponse: Codable, Sendable {
    struct OutboundMailCap: Codable, Sendable {
        let enabled: Bool
        let provider: String
    }
    struct ToggleCap: Codable, Sendable {
        let enabled: Bool
    }
    struct PushCap: Codable, Sendable {
        let devices: Bool
    }
    struct RequestSigningCap: Codable, Sendable {
        let version: String
        let required: Bool
        let algorithm: String
        let maxClockSkewSeconds: Int
    }

    let version: String
    let outboundMail: OutboundMailCap
    let aiDraft: ToggleCap
    let aiPolish: ToggleCap
    let push: PushCap
    let requestSigning: RequestSigningCap
    let retentionDays: Int
    let maxAttachmentBytes: Int
}

struct V1IdentityItem: Codable, Hashable, Identifiable, Sendable {
    let address: String
    let name: String?
    let domain: String
    let `default`: Bool

    var id: String { address }
}

struct V1IdentitiesResponse: Codable, Sendable {
    let items: [V1IdentityItem]
}

struct MailboxCounts: Codable, Hashable, Sendable {
    let focusUnread: Int
    let digestPending: Int
    let quarantineUnread: Int
    let snoozedCount: Int
    let totalUnread: Int

    static let zero = MailboxCounts(
        focusUnread: 0,
        digestPending: 0,
        quarantineUnread: 0,
        snoozedCount: 0,
        totalUnread: 0
    )
}

struct V1MessageSummaryDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let syncSeq: Int
    let threadId: String
    let direction: MessageDirection
    let receivedAt: String
    let updatedAt: String
    let fromAddress: String
    let fromName: String?
    let toAddress: String
    let subject: String
    let snippet: String?
    let summary: String?
    let keyInfo: KeyInfo
    let category: MailCategory?
    let importance: MailImportance?
    let confidence: Double?
    let action: StoredAction
    let path: String
    let escalated: Bool
    let dmarc: AuthStatus
    let digested: Bool
    let hasRaw: Bool
    let hasAttachments: Bool
    let isRead: Bool
    let isStarred: Bool
    let archivedAt: String?
    let snoozedUntil: String?
}

struct V1MessageDetailDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let syncSeq: Int
    let threadId: String
    let direction: MessageDirection
    let receivedAt: String
    let updatedAt: String
    let fromAddress: String
    let fromName: String?
    let toAddress: String
    let subject: String
    let snippet: String?
    let summary: String?
    let keyInfo: KeyInfo
    let category: MailCategory?
    let importance: MailImportance?
    let confidence: Double?
    let action: StoredAction
    let path: String
    let escalated: Bool
    let dmarc: AuthStatus
    let digested: Bool
    let hasRaw: Bool
    let hasAttachments: Bool
    let isRead: Bool
    let isStarred: Bool
    let archivedAt: String?
    let snoozedUntil: String?

    let messageId: String?
    let inReplyTo: String?
    let references: [String]
    let cc: [MailAddress]
    let bcc: [MailAddress]
    let replyTo: String?
    let decisionSource: DecisionSource
    let decisionReason: String
    let auth: AuthResult
    let trace: ClassifierTrace?
    let digestedAt: String?
    let senderRuleId: String?
}

struct V1MessageListResponse: Codable, Sendable {
    let items: [V1MessageSummaryDTO]
    let nextCursor: String?
}

struct V1SyncResponse: Codable, Sendable {
    let updated: [V1MessageSummaryDTO]
    let deletedIds: [String]
    let nextCursor: String?
    let latestSeq: Int
    let resyncRequired: Bool
}

struct V1AttachmentMetaDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let filename: String
    let mimeType: String
    let size: Int
    let inline: Bool
    let contentId: String?
}

struct V1MessageBodyResponse: Codable, Hashable, Sendable {
    let id: String
    let text: String
    let html: String?
    let hasRemoteImages: Bool
    let attachments: [V1AttachmentMetaDTO]
}

struct V1ThreadResponse: Codable, Sendable {
    let threadId: String
    let subject: String
    let count: Int
    let items: [V1MessageDetailDTO]
}

struct V1DigestCounts: Codable, Hashable, Sendable {
    let pending: Int
    let quarantined: Int
    let forwarded: Int
    let total: Int
}

struct V1DigestCategoryCount: Codable, Hashable, Identifiable, Sendable {
    let category: MailCategory
    let label: String
    let count: Int

    var id: String { category.rawValue }
}

struct V1DigestSummaryDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let digestDate: String
    let dateLabel: String
    let title: String
    let timezone: String
    let counts: V1DigestCounts
    let classifiedCount: Int
    let escalatedCount: Int
    let modelLine: String
    let categorySummary: [V1DigestCategoryCount]
    let createdAt: String
}

struct V1DigestEntryDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let receivedAt: String
    let time: String
    let fromAddress: String
    let fromName: String?
    let toAddress: String
    let sender: String
    let subject: String
    let category: MailCategory?
    let importance: MailImportance?
    let summary: String?
    let keyInfo: KeyInfo
    let reason: String
    let dmarc: AuthStatus

    var senderDisplayName: String {
        SenderDisplayFormatter.displayName(fromName: fromName, fromAddress: fromAddress)
    }

    var previewText: String {
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return summary
        }
        return "（无正文摘要）"
    }
}

struct V1DigestGroupDTO: Codable, Hashable, Identifiable, Sendable {
    let category: MailCategory
    let label: String
    let items: [V1DigestEntryDTO]

    var id: String { category.rawValue }
}

struct V1DigestDetailDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let digestDate: String
    let dateLabel: String
    let title: String
    let timezone: String
    let counts: V1DigestCounts
    let classifiedCount: Int
    let escalatedCount: Int
    let modelLine: String
    let categorySummary: [V1DigestCategoryCount]
    let createdAt: String
    let groups: [V1DigestGroupDTO]
    let quarantined: [V1DigestEntryDTO]
    let forwarded: [V1DigestEntryDTO]

    var summaryDTO: V1DigestSummaryDTO {
        V1DigestSummaryDTO(
            id: id,
            digestDate: digestDate,
            dateLabel: dateLabel,
            title: title,
            timezone: timezone,
            counts: counts,
            classifiedCount: classifiedCount,
            escalatedCount: escalatedCount,
            modelLine: modelLine,
            categorySummary: categorySummary,
            createdAt: createdAt
        )
    }
}

struct V1DigestListResponse: Codable, Sendable {
    let items: [V1DigestSummaryDTO]
    let nextCursor: String?
    let pendingCount: Int
}

struct V1DigestLatestResponse: Codable, Sendable {
    let pendingCount: Int
    let lastDigestAt: String?
    let items: [V1MessageSummaryDTO]
    let latestDigest: V1DigestSummaryDTO?

    init(
        pendingCount: Int,
        lastDigestAt: String?,
        items: [V1MessageSummaryDTO],
        latestDigest: V1DigestSummaryDTO? = nil
    ) {
        self.pendingCount = pendingCount
        self.lastDigestAt = lastDigestAt
        self.items = items
        self.latestDigest = latestDigest
    }
}

struct V1PatchMessageRequest: Encodable, Sendable {
    var isRead: Bool?
    var isStarred: Bool?
    var archived: Bool?
    var snoozedUntil: String??
    var action: MailAction?

    enum CodingKeys: String, CodingKey {
        case isRead, isStarred, archived, snoozedUntil, action
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let isRead { try container.encode(isRead, forKey: .isRead) }
        if let isStarred { try container.encode(isStarred, forKey: .isStarred) }
        if let archived { try container.encode(archived, forKey: .archived) }
        if let snoozedUntil {
            if let value = snoozedUntil {
                try container.encode(value, forKey: .snoozedUntil)
            } else {
                try container.encodeNil(forKey: .snoozedUntil)
            }
        }
        if let action { try container.encode(action, forKey: .action) }
    }
}

struct V1BatchRequest: Encodable, Sendable {
    let ids: [String]
    let op: BatchOp
}

struct V1BatchResponse: Codable, Sendable {
    let affected: Int
}

struct V1DeleteResponse: Codable, Sendable {
    let deleted: Int
}

struct V1FeedbackRequest: Encodable, Sendable {
    struct CreateSenderRule: Encodable, Sendable {
        let match: String // "address" | "domain"
        let note: String?
    }

    let action: MailAction
    let createSenderRule: CreateSenderRule?
}

struct V1FeedbackResponse: Codable, Sendable {
    let message: V1MessageDetailDTO?
    let senderRule: SenderRule?
}

struct DraftAttachmentDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let filename: String
    let mimeType: String
    let size: Int
}

struct DraftDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let threadId: String?
    let replyToMessageId: String?
    let forwardOfMessageId: String?
    let fromAddress: String?
    let fromName: String?
    let to: [MailAddress]
    let cc: [MailAddress]
    let bcc: [MailAddress]
    let subject: String
    let textBody: String
    let htmlBody: String?
    let attachments: [DraftAttachmentDTO]
    let createdAt: String
    let updatedAt: String
}

struct V1DraftListResponse: Codable, Sendable {
    let items: [DraftDTO]
}

struct V1CreateDraftRequest: Encodable, Sendable {
    var threadId: String?
    var replyToMessageId: String?
    var forwardOfMessageId: String?
    var fromAddress: String?
    var fromName: String?
    var to: [MailAddress]?
    var cc: [MailAddress]?
    var bcc: [MailAddress]?
    var subject: String?
    var textBody: String?
    var htmlBody: String?
    var attachmentIds: [String]?
}

struct V1UpdateDraftRequest: Encodable, Sendable {
    var fromAddress: String?
    var fromName: String?
    var to: [MailAddress]?
    var cc: [MailAddress]?
    var bcc: [MailAddress]?
    var subject: String?
    var textBody: String?
    var htmlBody: String?
    var attachmentIds: [String]?
}

struct V1SendMailRequest: Encodable, Sendable {
    var from: MailAddress?
    var to: [MailAddress]
    var cc: [MailAddress]?
    var bcc: [MailAddress]?
    var subject: String
    var textBody: String
    var htmlBody: String?
    var replyToMessageId: String?
    var attachmentIds: [String]?
}

struct V1SendMailResponse: Codable, Sendable {
    let message: V1MessageDetailDTO
}

struct V1AiDraftRequest: Encodable, Sendable {
    let instruction: String
    let tone: AiTone?
    let language: String?
    let saveAsDraft: Bool
}

struct V1GeneratedDraft: Codable, Hashable, Sendable {
    let subject: String
    let textBody: String
}

struct V1AiDraftResponse: Codable, Sendable {
    let draft: DraftDTO?
    let generated: V1GeneratedDraft
}

struct V1AiPolishRequest: Encodable, Sendable {
    let instruction: String
    let tone: AiTone?
    let language: String?
    let applyToDraft: Bool
}

struct V1AiPolishResponse: Codable, Sendable {
    let draft: DraftDTO?
    let polished: V1GeneratedDraft
}

struct V1LogoutResponse: Codable, Sendable {
    let revoked: Bool
}
