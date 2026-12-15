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
    let aiGlance: ToggleCap?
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
    let inboxUnread: Int
    let quarantineUnread: Int
    let snoozedCount: Int
    let totalUnread: Int

    enum CodingKeys: String, CodingKey {
        case focusUnread
        case inboxUnread
        case digestPending
        case quarantineUnread
        case snoozedCount
        case totalUnread
    }

    init(
        focusUnread: Int,
        inboxUnread: Int,
        quarantineUnread: Int,
        snoozedCount: Int,
        totalUnread: Int
    ) {
        self.focusUnread = focusUnread
        self.inboxUnread = inboxUnread
        self.quarantineUnread = quarantineUnread
        self.snoozedCount = snoozedCount
        self.totalUnread = totalUnread
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.focusUnread = try c.decode(Int.self, forKey: .focusUnread)
        if let inbox = try c.decodeIfPresent(Int.self, forKey: .inboxUnread) {
            self.inboxUnread = inbox
        } else {
            self.inboxUnread = try c.decodeIfPresent(Int.self, forKey: .digestPending) ?? 0
        }
        self.quarantineUnread = try c.decode(Int.self, forKey: .quarantineUnread)
        self.snoozedCount = try c.decode(Int.self, forKey: .snoozedCount)
        self.totalUnread = try c.decode(Int.self, forKey: .totalUnread)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(focusUnread, forKey: .focusUnread)
        try c.encode(inboxUnread, forKey: .inboxUnread)
        try c.encode(quarantineUnread, forKey: .quarantineUnread)
        try c.encode(snoozedCount, forKey: .snoozedCount)
        try c.encode(totalUnread, forKey: .totalUnread)
    }

    static let zero = MailboxCounts(
        focusUnread: 0,
        inboxUnread: 0,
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

enum RemoteImagesMode: String, Codable, Hashable, Sendable {
    case auto
    case show = "1"
    case block = "0"
}

struct RemoteImagesDecisionDTO: Codable, Hashable, Sendable {
    let decision: String
    let source: String
    let confidence: Double?
}

struct V1MessageBodyResponse: Codable, Hashable, Sendable {
    let id: String
    let text: String
    let html: String?
    let hasRemoteImages: Bool
    let remoteImagesShown: Bool
    let remoteImagesDecision: RemoteImagesDecisionDTO?
    let attachments: [V1AttachmentMetaDTO]

    enum CodingKeys: String, CodingKey {
        case id, text, html, hasRemoteImages, remoteImagesShown, remoteImagesDecision, attachments
    }

    init(
        id: String,
        text: String,
        html: String?,
        hasRemoteImages: Bool,
        remoteImagesShown: Bool = false,
        remoteImagesDecision: RemoteImagesDecisionDTO? = nil,
        attachments: [V1AttachmentMetaDTO]
    ) {
        self.id = id
        self.text = text
        self.html = html
        self.hasRemoteImages = hasRemoteImages
        self.remoteImagesShown = remoteImagesShown
        self.remoteImagesDecision = remoteImagesDecision
        self.attachments = attachments
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.text = try c.decode(String.self, forKey: .text)
        self.html = try c.decodeIfPresent(String.self, forKey: .html)
        self.hasRemoteImages = try c.decode(Bool.self, forKey: .hasRemoteImages)
        self.remoteImagesShown = try c.decodeIfPresent(Bool.self, forKey: .remoteImagesShown) ?? false
        self.remoteImagesDecision = try c.decodeIfPresent(RemoteImagesDecisionDTO.self, forKey: .remoteImagesDecision)
        self.attachments = try c.decode([V1AttachmentMetaDTO].self, forKey: .attachments)
    }
}

struct V1ThreadResponse: Codable, Sendable {
    let threadId: String
    let subject: String
    let count: Int
    let items: [V1MessageDetailDTO]
}

// MARK: - AI Glance (/api/v1/glance)

enum GlanceStatus: String, Codable, Hashable, Sendable {
    case idle
    case running
    case ready
    case error

    var displayName: String {
        switch self {
        case .idle: return "待生成"
        case .running: return "生成中"
        case .ready: return "已就绪"
        case .error: return "异常"
        }
    }
}

enum GlanceUrgency: String, Codable, Hashable, Sendable {
    case urgent
    case action
    case info

    var displayName: String {
        switch self {
        case .urgent: return "紧急"
        case .action: return "待处理"
        case .info: return "重点通知"
        }
    }
}

enum GlanceTodoPriority: String, Codable, Hashable, Sendable {
    case high
    case medium

    var displayName: String {
        switch self {
        case .high: return "紧急"
        case .medium: return "普通"
        }
    }
}

enum GlanceTodoStatus: String, Codable, Hashable, Sendable {
    case open
    case done
    case dismissed

    var displayName: String {
        switch self {
        case .open: return "待办"
        case .done: return "已完成"
        case .dismissed: return "已忽略"
        }
    }
}

enum GlanceTriggerReason: String, Codable, Hashable, Sendable {
    case email
    case manual

    var displayName: String {
        switch self {
        case .email: return "新邮件触发"
        case .manual: return "手动刷新"
        }
    }
}

struct V1GlanceSourcePreviewDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let subject: String
    let fromAddress: String
    let fromName: String?
    let receivedAt: String
    let isRead: Bool
    let action: StoredAction

    var senderDisplayName: String {
        SenderDisplayFormatter.displayName(fromName: fromName, fromAddress: fromAddress)
    }
}

struct V1GlanceImportantItemDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let summary: String
    let urgency: GlanceUrgency
    let tag: String
    let messageIds: [String]
    let threadIds: [String]
    let senderSummary: String
    let keyInfo: KeyInfo
}

struct V1GlanceNormalItemDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let summary: String
    let category: MailCategory
    let messageIds: [String]
    let senderSummary: String
    let keyInfo: KeyInfo
}

struct V1GlanceLowPriorityGroupDTO: Codable, Hashable, Identifiable, Sendable {
    let category: MailCategory
    let label: String
    let count: Int
    let summary: String
    let messageIds: [String]

    var id: String { "\(category.rawValue)-\(label)" }
}

struct V1GlanceReportDTO: Codable, Hashable, Sendable {
    let overview: String
    let importantItems: [V1GlanceImportantItemDTO]
    let normalItems: [V1GlanceNormalItemDTO]
    let lowPriorityGroups: [V1GlanceLowPriorityGroupDTO]
}

struct V1GlanceStateDTO: Codable, Hashable, Sendable {
    let status: GlanceStatus
    let windowHours: Int
    let windowMaxMessages: Int
    let windowStart: String
    let windowEnd: String
    let sourceCount: Int
    let focusCount: Int
    let normalCount: Int
    let latestMessageAt: String?
    let triggerReason: GlanceTriggerReason
    let triggerMessageId: String?
    let report: V1GlanceReportDTO?
    let lastError: String?
    let generation: Int
    let updatedAt: String
    let lastSucceededAt: String?
}

struct V1GlanceTodoDTO: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let fingerprint: String
    let title: String
    let detail: String
    let priority: GlanceTodoPriority
    let dueAt: String?
    let status: GlanceTodoStatus
    let sourceMessageIds: [String]
    let sourceThreadIds: [String]
    let firstSeenAt: String
    let lastSeenAt: String
    let completedAt: String?
    let updatedAt: String
    let sources: [V1GlanceSourcePreviewDTO]
}

struct V1GlanceConfigDTO: Codable, Hashable, Sendable {
    let enabled: Bool
    let windowHours: Int
    let maxMessages: Int
}

struct V1GlanceResponse: Codable, Hashable, Sendable {
    let state: V1GlanceStateDTO
    let todos: [V1GlanceTodoDTO]
    let sources: [String: V1GlanceSourcePreviewDTO]
    let config: V1GlanceConfigDTO
}

struct V1GlanceRefreshRequest: Encodable, Sendable {
    let windowHours: Int?

    enum CodingKeys: String, CodingKey {
        case windowHours
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let windowHours {
            try container.encode(windowHours, forKey: .windowHours)
        }
    }
}

struct V1PatchGlanceTodoRequest: Encodable, Sendable {
    let status: GlanceTodoStatus
    let markMessagesRead: Bool?

    enum CodingKeys: String, CodingKey {
        case status
        case markMessagesRead
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        if let markMessagesRead {
            try container.encode(markMessagesRead, forKey: .markMessagesRead)
        }
    }
}

struct V1PatchGlanceTodoResponse: Codable, Sendable {
    let todo: V1GlanceTodoDTO
    let markedReadCount: Int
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
