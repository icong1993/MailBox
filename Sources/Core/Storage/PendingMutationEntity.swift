import Foundation
import GRDB

enum PendingMutationKind: String, Codable, Sendable {
    case patchRead = "patch_read"
    case patchStar = "patch_star"
    case patchArchive = "patch_archive"
    case patchSnooze = "patch_snooze"
    case delete = "delete"
}

struct PendingMutationEntity: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable, Sendable {
    static let databaseTableName = "pending_mutations"

    var id: String
    var messageId: String
    var kind: String
    var boolValue: Bool?
    var stringValue: String?
    var createdAt: String
    var attempts: Int
    var lastError: String?

    var mutationKind: PendingMutationKind? {
        PendingMutationKind(rawValue: kind)
    }
}
