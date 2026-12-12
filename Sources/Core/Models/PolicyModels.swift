import Foundation

enum SenderMatchType: String, Codable, CaseIterable, Identifiable, Sendable {
    case address
    case domain
    case subject

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .address: return "发件邮箱"
        case .domain: return "发件域名"
        case .subject: return "主题包含"
        }
    }
}

enum SenderRuleAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case trust
    case inbox
    case quarantine

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "digest" {
            self = .inbox
            return
        }
        guard let parsed = SenderRuleAction(rawValue: raw) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Invalid SenderRuleAction: \(raw)")
            )
        }
        self = parsed
    }

    var displayName: String {
        switch self {
        case .trust: return "信任直达"
        case .inbox: return "普通收件"
        case .quarantine: return "静默隔离"
        }
    }
}

struct SenderRule: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var enabled: Bool
    var match: SenderMatchType
    var value: String
    var action: SenderRuleAction
    var note: String

    func normalized() -> SenderRule {
        SenderRule(
            id: id,
            enabled: enabled,
            match: match,
            value: value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            action: action,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func validationErrors(index: Int) -> [String] {
        let prefix = "第 \(index + 1) 条规则"
        var errors: [String] = []
        if !PolicyValidation.matches(id, pattern: "^[a-z0-9]{6,32}$") {
            errors.append("\(prefix) ID 格式无效")
        }
        let cleanValue = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanValue.isEmpty {
            errors.append("\(prefix)匹配值不能为空")
        } else if cleanValue.count > 200 {
            errors.append("\(prefix)匹配值不超过 200 个字符")
        } else {
            switch match {
            case .address:
                if !PolicyValidation.matches(cleanValue, pattern: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$") {
                    errors.append("\(prefix)发件邮箱格式需如 boss@corp.com")
                }
            case .domain:
                if !PolicyValidation.matches(cleanValue, pattern: "^[a-z0-9-]+(\\.[a-z0-9-]+)+$") {
                    errors.append("\(prefix)发件域名格式需如 github.com")
                }
            case .subject:
                break
            }
        }
        if match == .subject && action == .trust {
            errors.append("\(prefix)主题规则不能设为信任直达")
        }
        if note.trimmingCharacters(in: .whitespacesAndNewlines).count > 100 {
            errors.append("\(prefix)备注不超过 100 个字")
        }
        return errors
    }
}

struct CategoryPolicy: Codable, Hashable, Sendable {
    var description: String
    var action: MailAction
    var review: Bool
}

struct RulesData: Codable, Hashable, Sendable {
    var senderRules: [SenderRule]
    var categories: [String: CategoryPolicy]
    var guidance: String
    var quarantineMinConfidence: Double
    var escalationConfidence: Double
    var reviewHighImportance: Bool
    var forwardHighImportance: Bool
    var forwardVerification: Bool

    func normalized() -> RulesData {
        var normalizedCategories = categories
        for (key, policy) in categories {
            normalizedCategories[key] = CategoryPolicy(
                description: policy.description.trimmingCharacters(in: .whitespacesAndNewlines),
                action: policy.action,
                review: policy.review
            )
        }
        return RulesData(
            senderRules: senderRules.map { $0.normalized() },
            categories: normalizedCategories,
            guidance: guidance.trimmingCharacters(in: .whitespacesAndNewlines),
            quarantineMinConfidence: quarantineMinConfidence,
            escalationConfidence: escalationConfidence,
            reviewHighImportance: reviewHighImportance,
            forwardHighImportance: forwardHighImportance,
            forwardVerification: forwardVerification
        )
    }

    func validationErrors() -> [String] {
        var errors: [String] = []
        if senderRules.count > 200 {
            errors.append("发件人规则最多 200 条")
        }
        for (idx, rule) in senderRules.enumerated() {
            errors.append(contentsOf: rule.validationErrors(index: idx))
        }
        for (key, policy) in categories {
            let desc = policy.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if desc.isEmpty || desc.count > 300 {
                let label = MailCategory(rawValue: key)?.displayName ?? key
                errors.append("分类「\(label)」判定说明需为 1–300 个字")
            }
        }
        let cleanGuidance = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanGuidance.count > 1000 {
            errors.append("AI 分流偏好提示词不超过 1000 个字")
        }
        if !(0...1).contains(quarantineMinConfidence) {
            errors.append("拦截最低把握度需在 0%–100% 之间")
        }
        if !(0...1).contains(escalationConfidence) {
            errors.append("升级复核阈值需在 0%–100% 之间")
        }
        return errors
    }
}

struct PolicyMeta: Codable, Hashable, Sendable {
    let updatedBy: String
    let updatedAt: String
}

struct RulesResponse: Codable, Sendable {
    let kind: String
    let data: RulesData
    let meta: PolicyMeta?
    let invalid: Bool?
    let defaults: RulesData?
    let hits: [String: Int]?

    init(
        kind: String,
        data: RulesData,
        meta: PolicyMeta?,
        invalid: Bool? = nil,
        defaults: RulesData? = nil,
        hits: [String: Int]? = nil
    ) {
        self.kind = kind
        self.data = data
        self.meta = meta
        self.invalid = invalid
        self.defaults = defaults
        self.hits = hits
    }
}

struct SavePolicyRequest<T: Encodable & Sendable>: Encodable, Sendable {
    let baseUpdatedAt: String?
    let data: T

    enum CodingKeys: String, CodingKey {
        case baseUpdatedAt
        case data
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let baseUpdatedAt {
            try container.encode(baseUpdatedAt, forKey: .baseUpdatedAt)
        } else {
            try container.encodeNil(forKey: .baseUpdatedAt)
        }
        try container.encode(data, forKey: .data)
    }
}

struct SavePolicyResponse: Codable, Sendable {
    let meta: PolicyMeta
}

// MARK: - Rule Dry-Run (POST /api/v1/rules/test)

struct RuleTestRequest: Encodable, Sendable {
    let messageId: String
    let rules: RulesData
}

struct RuleTestMessageRef: Codable, Hashable, Sendable {
    let id: String
    let subject: String
    let fromAddress: String
    let receivedAt: String
}

struct MatchedSenderRule: Codable, Hashable, Sendable {
    let id: String
    let action: SenderRuleAction
    let label: String
}

struct RuleTestBeforeOutcome: Codable, Hashable, Sendable {
    let action: MailAction
    let reason: String
    let category: MailCategory?
    let confidence: Double?
    let path: String
}

struct RuleTestAfterOutcome: Codable, Hashable, Sendable {
    let action: MailAction
    let reason: String
    let source: DecisionSource
    let category: MailCategory?
    let importance: MailImportance?
    let confidence: Double?
    let summary: String?
    let path: String
    let senderRule: MatchedSenderRule?
    let trace: ClassifierTrace?
    let error: String?
}

struct RuleTestResponse: Codable, Hashable, Sendable {
    let message: RuleTestMessageRef
    let before: RuleTestBeforeOutcome
    let after: RuleTestAfterOutcome
    let durationMs: Int

    var isChanged: Bool {
        before.action != after.action || before.category != after.category
    }
}

enum ClassifierPathFormatter {
    static func displayName(for path: String) -> String {
        switch path {
        case "clairic": return "快速提取"
        case "clairic+llm": return "双模型复核"
        case "llm": return "通用大模型"
        case "rule": return "发件人规则"
        case "fallback": return "安全兜底（默认转发）"
        case "user": return "手动操作"
        default: return path
        }
    }
}

// MARK: - Server Settings (GET / PUT /api/v1/settings)

enum ClassifierMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case tiered
    case llm
    case clairic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tiered: return "双层协同（推荐）"
        case .llm: return "仅通用大模型"
        case .clairic: return "仅快速提取模型"
        }
    }

    var subtitle: String {
        switch self {
        case .tiered: return "快速提取初筛，疑难或高风险来信自动升级通用大模型复核。"
        case .llm: return "所有邮件直接使用通用大模型分类与总结，准确率最高但耗时略长。"
        case .clairic: return "仅使用快速提取模型，响应最快、神经元消耗最低。"
        }
    }
}

enum ImmediateDeliveryMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case summary
    case both
    case forward
    case notifyOnly = "notify_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .summary: return "摘要卡片 + 原文附件"
        case .both: return "摘要卡片 + 另转原文"
        case .forward: return "仅转发原邮件"
        case .notifyOnly: return "仅客户端与通知（不发邮件）"
        }
    }

    var subtitle: String {
        switch self {
        case .summary:
            return "焦点邮件发送摘要卡片并附带原邮件 .eml 附件，普通收件正常转发。"
        case .both:
            return "焦点邮件发送摘要卡片并另行原样转发，普通收件正常转发。"
        case .forward:
            return "焦点邮件直接原样转发至目标邮箱，普通收件正常转发。"
        case .notifyOnly:
            return "焦点邮件与普通收件仅存入客户端并推送 Bark / Telegram（不占邮件转发额度），解析或 AI 异常仍兜底转发原邮件。"
        }
    }
}

struct ServerSettingsData: Codable, Hashable, Sendable {
    var senderName: String
    var classifierMode: ClassifierMode
    var llmModel: String
    var clairicModel: String
    var maxBodyChars: Int
    var clairicMaxBodyChars: Int
    var aiGatewayId: String
    var aiGatewayCollectLog: Bool
    var immediateDelivery: ImmediateDeliveryMode
    var retentionDays: Int
    var telegramSummaries: Bool
    var telegramQuiet: Bool
    var barkSummaries: Bool
    var barkQuiet: Bool
    var barkAutoCopyOtp: Bool
    var glanceEnabled: Bool
    var glanceWindowHours: Int
    var glanceMaxMessages: Int

    enum CodingKeys: String, CodingKey {
        case senderName
        case classifierMode
        case llmModel
        case clairicModel
        case maxBodyChars
        case clairicMaxBodyChars
        case aiGatewayId
        case aiGatewayCollectLog
        case immediateDelivery
        case retentionDays
        case telegramSummaries
        case telegramQuiet
        case barkSummaries
        case barkQuiet
        case barkAutoCopyOtp
        case glanceEnabled
        case glanceWindowHours
        case glanceMaxMessages
    }

    init(
        senderName: String,
        classifierMode: ClassifierMode,
        llmModel: String,
        clairicModel: String,
        maxBodyChars: Int,
        clairicMaxBodyChars: Int,
        aiGatewayId: String,
        aiGatewayCollectLog: Bool,
        immediateDelivery: ImmediateDeliveryMode,
        retentionDays: Int,
        telegramSummaries: Bool,
        telegramQuiet: Bool,
        barkSummaries: Bool = false,
        barkQuiet: Bool = true,
        barkAutoCopyOtp: Bool = false,
        glanceEnabled: Bool = true,
        glanceWindowHours: Int = 24,
        glanceMaxMessages: Int = 50
    ) {
        self.senderName = senderName
        self.classifierMode = classifierMode
        self.llmModel = llmModel
        self.clairicModel = clairicModel
        self.maxBodyChars = maxBodyChars
        self.clairicMaxBodyChars = clairicMaxBodyChars
        self.aiGatewayId = aiGatewayId
        self.aiGatewayCollectLog = aiGatewayCollectLog
        self.immediateDelivery = immediateDelivery
        self.retentionDays = retentionDays
        self.telegramSummaries = telegramSummaries
        self.telegramQuiet = telegramQuiet
        self.barkSummaries = barkSummaries
        self.barkQuiet = barkQuiet
        self.barkAutoCopyOtp = barkAutoCopyOtp
        self.glanceEnabled = glanceEnabled
        self.glanceWindowHours = glanceWindowHours
        self.glanceMaxMessages = glanceMaxMessages
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.senderName = try c.decode(String.self, forKey: .senderName)
        self.classifierMode = try c.decode(ClassifierMode.self, forKey: .classifierMode)
        self.llmModel = try c.decode(String.self, forKey: .llmModel)
        self.clairicModel = try c.decode(String.self, forKey: .clairicModel)
        self.maxBodyChars = try c.decode(Int.self, forKey: .maxBodyChars)
        self.clairicMaxBodyChars = try c.decode(Int.self, forKey: .clairicMaxBodyChars)
        self.aiGatewayId = try c.decode(String.self, forKey: .aiGatewayId)
        self.aiGatewayCollectLog = try c.decode(Bool.self, forKey: .aiGatewayCollectLog)
        self.immediateDelivery = try c.decode(ImmediateDeliveryMode.self, forKey: .immediateDelivery)
        self.retentionDays = try c.decode(Int.self, forKey: .retentionDays)
        self.telegramSummaries = try c.decodeIfPresent(Bool.self, forKey: .telegramSummaries) ?? false
        self.telegramQuiet = try c.decodeIfPresent(Bool.self, forKey: .telegramQuiet) ?? true
        self.barkSummaries = try c.decodeIfPresent(Bool.self, forKey: .barkSummaries) ?? false
        self.barkQuiet = try c.decodeIfPresent(Bool.self, forKey: .barkQuiet) ?? true
        self.barkAutoCopyOtp = try c.decodeIfPresent(Bool.self, forKey: .barkAutoCopyOtp) ?? false
        self.glanceEnabled = try c.decodeIfPresent(Bool.self, forKey: .glanceEnabled) ?? true
        self.glanceWindowHours = try c.decodeIfPresent(Int.self, forKey: .glanceWindowHours) ?? 24
        self.glanceMaxMessages = try c.decodeIfPresent(Int.self, forKey: .glanceMaxMessages) ?? 50
    }

    func normalized() -> ServerSettingsData {
        let cleanGatewayId = aiGatewayId.trimmingCharacters(in: .whitespacesAndNewlines)
        return ServerSettingsData(
            senderName: senderName.trimmingCharacters(in: .whitespacesAndNewlines),
            classifierMode: classifierMode,
            llmModel: llmModel.trimmingCharacters(in: .whitespacesAndNewlines),
            clairicModel: clairicModel.trimmingCharacters(in: .whitespacesAndNewlines),
            maxBodyChars: maxBodyChars,
            clairicMaxBodyChars: clairicMaxBodyChars,
            aiGatewayId: cleanGatewayId,
            aiGatewayCollectLog: cleanGatewayId.isEmpty ? false : aiGatewayCollectLog,
            immediateDelivery: immediateDelivery,
            retentionDays: retentionDays,
            telegramSummaries: telegramSummaries,
            telegramQuiet: telegramQuiet,
            barkSummaries: barkSummaries,
            barkQuiet: barkQuiet,
            barkAutoCopyOtp: barkAutoCopyOtp,
            glanceEnabled: glanceEnabled,
            glanceWindowHours: glanceWindowHours,
            glanceMaxMessages: glanceMaxMessages
        )
    }

    func validationErrors() -> [String] {
        var errors: [String] = []
        let cleanSender = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanSender.isEmpty || cleanSender.count > 40 {
            errors.append("发件人显示名称需为 1–40 个字")
        }
        let cleanLlm = llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !PolicyValidation.matches(cleanLlm, pattern: "^@[A-Za-z0-9_-]+/[A-Za-z0-9._/-]+$") {
            errors.append("复核大模型 ID 须形如 @cf/meta/llama-3.3-70b-instruct-fp8-fast")
        }
        let cleanClairic = clairicModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !PolicyValidation.matches(cleanClairic, pattern: "^@[A-Za-z0-9_-]+/[A-Za-z0-9._/-]+$") {
            errors.append("快速提取模型 ID 须形如 @cf/cloudflare/clairic")
        }
        if !(500...50_000).contains(maxBodyChars) {
            errors.append("大模型正文上限需在 500–50000 字之间")
        }
        if !(500...50_000).contains(clairicMaxBodyChars) {
            errors.append("快速模型正文上限需在 500–50000 字之间")
        }
        let cleanGateway = aiGatewayId.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanGateway.count > 64 || !PolicyValidation.matches(cleanGateway, pattern: "^[A-Za-z0-9-]*$") {
            errors.append("AI Gateway ID 仅支持字母、数字与连字符（最多 64 位）")
        }
        if !(1...3650).contains(retentionDays) {
            errors.append("数据库摘要保留天数需在 1–3650 天之间")
        }
        if !(1...168).contains(glanceWindowHours) {
            errors.append("AI 速览回溯窗口需在 1–168 小时之间")
        }
        if !(5...100).contains(glanceMaxMessages) {
            errors.append("AI 速览单次分析上限需在 5–100 封之间")
        }
        return errors
    }
}

struct ReadonlyServerSettings: Codable, Hashable, Sendable {
    let destination: String
    let senderAddress: String
    let timezone: String
    let trustedAuthservSuffix: String
    let accessTeamDomain: String
}

struct ServerSettingsResponse: Codable, Sendable {
    let kind: String
    let data: ServerSettingsData
    let meta: PolicyMeta?
    let invalid: Bool?
    let defaults: ServerSettingsData?
    let readonly: ReadonlyServerSettings?

    init(
        kind: String,
        data: ServerSettingsData,
        meta: PolicyMeta?,
        invalid: Bool? = nil,
        defaults: ServerSettingsData? = nil,
        readonly: ReadonlyServerSettings? = nil
    ) {
        self.kind = kind
        self.data = data
        self.meta = meta
        self.invalid = invalid
        self.defaults = defaults
        self.readonly = readonly
    }
}

// MARK: - Bark Notification Status & Test

struct BarkStatusResponse: Codable, Hashable, Sendable {
    let configured: Bool
    let serverUrl: String
    let encrypted: Bool
    let encryptAlgorithm: String?
    let issue: String?
}

struct BarkTestRequest: Encodable, Sendable {
    let kind: String
    let messageId: String?

    init(kind: String = "summary", messageId: String? = nil) {
        self.kind = kind
        self.messageId = messageId
    }
}

struct BarkTestResponse: Codable, Sendable {
    let ok: Bool
}

private enum PolicyValidation {
    static func matches(_ value: String, pattern: String) -> Bool {
        guard !value.contains("\n") && !value.contains("\r") else {
            return false
        }
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}
