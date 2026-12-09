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

    var attachments: [V1AttachmentMetaDTO] {
        guard let data = attachmentsJson.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([V1AttachmentMetaDTO].self, from: data) else {
            return []
        }
        return decoded
    }

    init(from dto: V1MessageBodyResponse, allowRemoteImages: Bool, now: Date = Date()) {
        self.id = dto.id
        self.text = dto.text
        self.html = dto.html
        self.hasRemoteImages = dto.hasRemoteImages
        let encoded = (try? JSONEncoder().encode(dto.attachments)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        self.attachmentsJson = encoded
        self.fetchedAt = DateFormatting.toISO8601(now)
        self.allowRemoteImages = allowRemoteImages
    }
}
