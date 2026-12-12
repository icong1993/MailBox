import Foundation
import GRDB

struct BodyCacheEntity: Codable, FetchableRecord, PersistableRecord, Sendable {
    static let databaseTableName = "body_cache"

    var id: String
    var text: String
    var html: String?
    var hasRemoteImages: Bool
    var attachmentsJson: String
    var fetchedAt: String
    var allowRemoteImages: Bool
    var remoteImagesDecision: String?
    var remoteImagesDecisionSource: String?

    var attachments: [V1AttachmentMetaDTO] {
        guard let data = attachmentsJson.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([V1AttachmentMetaDTO].self, from: data) else {
            return []
        }
        return decoded
    }

    init(from dto: V1MessageBodyResponse, now: Date = Date()) {
        self.id = dto.id
        self.text = dto.text
        self.html = dto.html
        self.hasRemoteImages = dto.hasRemoteImages
        let encoded = (try? JSONEncoder().encode(dto.attachments)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        self.attachmentsJson = encoded
        self.fetchedAt = DateFormatting.toISO8601(now)
        self.allowRemoteImages = dto.remoteImagesShown
        self.remoteImagesDecision = dto.remoteImagesDecision?.decision
        self.remoteImagesDecisionSource = dto.remoteImagesDecision?.source
    }

    func toBodyResponse() -> V1MessageBodyResponse {
        let decisionDTO: RemoteImagesDecisionDTO? = {
            if let remoteImagesDecision, let remoteImagesDecisionSource {
                return RemoteImagesDecisionDTO(
                    decision: remoteImagesDecision,
                    source: remoteImagesDecisionSource,
                    confidence: nil
                )
            }
            if hasRemoteImages {
                return RemoteImagesDecisionDTO(
                    decision: allowRemoteImages ? "show" : "block",
                    source: "default",
                    confidence: nil
                )
            }
            return nil
        }()
        return V1MessageBodyResponse(
            id: id,
            text: text,
            html: html,
            hasRemoteImages: hasRemoteImages,
            remoteImagesShown: allowRemoteImages,
            remoteImagesDecision: decisionDTO,
            attachments: attachments
        )
    }
}
