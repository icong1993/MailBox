import Foundation

struct ComposeModel: Identifiable, Equatable, Codable, Sendable {
    let id: String
    var draftId: String?
    var replyToMessageId: String?
    var threadId: String?
    var fromAddress: String?
    var fromName: String?
    var toText: String
    var ccText: String
    var bccText: String
    var subject: String
    var bodyText: String
    var attachments: [DraftAttachmentDTO]
    var openAiOnAppear: Bool = false
    var planRestrictedNotice: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, draftId, replyToMessageId, threadId, fromAddress, fromName,
             toText, ccText, bccText, subject, bodyText, attachments
    }

    init(
        id: String,
        draftId: String?,
        replyToMessageId: String?,
        threadId: String?,
        fromAddress: String? = nil,
        fromName: String? = nil,
        toText: String,
        ccText: String,
        bccText: String,
        subject: String,
        bodyText: String,
        attachments: [DraftAttachmentDTO],
        openAiOnAppear: Bool = false,
        planRestrictedNotice: String? = nil
    ) {
        self.id = id
        self.draftId = draftId
        self.replyToMessageId = replyToMessageId
        self.threadId = threadId
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.toText = toText
        self.ccText = ccText
        self.bccText = bccText
        self.subject = subject
        self.bodyText = bodyText
        self.attachments = attachments
        self.openAiOnAppear = openAiOnAppear
        self.planRestrictedNotice = planRestrictedNotice
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.draftId = try container.decodeIfPresent(String.self, forKey: .draftId)
        self.replyToMessageId = try container.decodeIfPresent(String.self, forKey: .replyToMessageId)
        self.threadId = try container.decodeIfPresent(String.self, forKey: .threadId)
        self.fromAddress = try container.decodeIfPresent(String.self, forKey: .fromAddress)
        self.fromName = try container.decodeIfPresent(String.self, forKey: .fromName)
        self.toText = try container.decode(String.self, forKey: .toText)
        self.ccText = try container.decode(String.self, forKey: .ccText)
        self.bccText = try container.decode(String.self, forKey: .bccText)
        self.subject = try container.decode(String.self, forKey: .subject)
        self.bodyText = try container.decode(String.self, forKey: .bodyText)
        self.attachments = try container.decodeIfPresent([DraftAttachmentDTO].self, forKey: .attachments) ?? []
        self.openAiOnAppear = false
        self.planRestrictedNotice = nil
    }

    var hasMeaningfulContent: Bool {
        !toText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !ccText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bccText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !attachments.isEmpty
    }

    static func empty() -> ComposeModel {
        ComposeModel(
            id: UUID().uuidString,
            draftId: nil,
            replyToMessageId: nil,
            threadId: nil,
            toText: "",
            ccText: "",
            bccText: "",
            subject: "",
            bodyText: "",
            attachments: []
        )
    }

    static func reply(to msg: MessageEntity, openAi: Bool = false) -> ComposeModel {
        let subj = msg.subject.lowercased().hasPrefix("re:") ? msg.subject : "Re: \(msg.subject)"
        return ComposeModel(
            id: UUID().uuidString,
            draftId: nil,
            replyToMessageId: msg.id,
            threadId: msg.threadId,
            toText: msg.fromAddress,
            ccText: "",
            bccText: "",
            subject: subj,
            bodyText: "",
            attachments: [],
            openAiOnAppear: openAi
        )
    }

    static func forward(of msg: MessageEntity, originalText: String) -> ComposeModel {
        let subj = msg.subject.lowercased().hasPrefix("fwd:") ? msg.subject : "Fwd: \(msg.subject)"
        let quote = "\n\n---------- 转发邮件 ----------\n发件人：\(msg.senderDisplayName) <\(msg.fromAddress)>\n日期：\(DateFormatting.fullTimestamp(msg.receivedAt))\n主题：\(msg.subject)\n\n\(originalText)"
        return ComposeModel(
            id: UUID().uuidString,
            draftId: nil,
            replyToMessageId: nil,
            threadId: nil,
            toText: "",
            ccText: "",
            bccText: "",
            subject: subj,
            bodyText: quote,
            attachments: []
        )
    }

    static func fromDraft(_ draft: DraftDTO) -> ComposeModel {
        ComposeModel(
            id: draft.id,
            draftId: draft.id,
            replyToMessageId: draft.replyToMessageId,
            threadId: draft.threadId,
            fromAddress: draft.fromAddress,
            fromName: draft.fromName,
            toText: draft.to.map(\.address).joined(separator: ", "),
            ccText: draft.cc.map(\.address).joined(separator: ", "),
            bccText: draft.bcc.map(\.address).joined(separator: ", "),
            subject: draft.subject,
            bodyText: draft.textBody,
            attachments: draft.attachments
        )
    }
}
