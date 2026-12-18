import Foundation
import GRDB

struct SyncMetaEntity: Codable, FetchableRecord, PersistableRecord, Sendable {
    static let databaseTableName = "sync_meta"
    var key: String
    var value: String
}

final class MailDatabase: @unchecked Sendable {
    let dbQueue: DatabaseQueue

    init(path: String? = nil) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA synchronous = NORMAL")
        }

        if let path {
            dbQueue = try DatabaseQueue(path: path, configuration: config)
        } else {
            dbQueue = try DatabaseQueue(configuration: config)
        }

        try migrator.migrate(dbQueue)
    }

    static func defaultDatabaseURL() throws -> URL {
        let fm = FileManager.default
        let base = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent("MailBox", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("mailbox.sqlite")
    }

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.create(table: "messages") { t in
                t.primaryKey("id", .text)
                t.column("syncSeq", .integer).notNull().defaults(to: 0)
                t.column("threadId", .text).notNull()
                t.column("direction", .text).notNull()
                t.column("receivedAt", .text).notNull()
                t.column("updatedAt", .text).notNull()
                t.column("fromAddress", .text).notNull()
                t.column("fromName", .text)
                t.column("toAddress", .text).notNull()
                t.column("subject", .text).notNull()
                t.column("snippet", .text)
                t.column("summary", .text)
                t.column("verificationCode", .text)
                t.column("amount", .text)
                t.column("deadline", .text)
                t.column("trackingNumber", .text)
                t.column("category", .text)
                t.column("importance", .text)
                t.column("confidence", .double)
                t.column("action", .text).notNull()
                t.column("path", .text).notNull()
                t.column("escalated", .boolean).notNull().defaults(to: false)
                t.column("dmarc", .text).notNull()
                t.column("digested", .boolean).notNull().defaults(to: false)
                t.column("hasRaw", .boolean).notNull().defaults(to: false)
                t.column("hasAttachments", .boolean).notNull().defaults(to: false)
                t.column("isRead", .boolean).notNull().defaults(to: false)
                t.column("isStarred", .boolean).notNull().defaults(to: false)
                t.column("archivedAt", .text)
                t.column("snoozedUntil", .text)
            }

            try db.create(index: "idx_messages_received", on: "messages", columns: ["receivedAt", "id"])
            try db.create(index: "idx_messages_thread", on: "messages", columns: ["threadId", "receivedAt"])
            try db.create(index: "idx_messages_action", on: "messages", columns: ["direction", "action", "archivedAt"])
            try db.create(index: "idx_messages_read", on: "messages", columns: ["isRead"])

            try db.create(table: "body_cache") { t in
                t.primaryKey("id", .text)
                t.column("text", .text).notNull()
                t.column("html", .text)
                t.column("hasRemoteImages", .boolean).notNull().defaults(to: false)
                t.column("attachmentsJson", .text).notNull().defaults(to: "[]")
                t.column("fetchedAt", .text).notNull()
                t.column("allowRemoteImages", .boolean).notNull().defaults(to: false)
            }

            try db.create(table: "sync_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }

            // FTS5 离线全文搜索索引（标题、发件人、摘要、片段、验证码、单号）
            try db.execute(sql: """
                CREATE VIRTUAL TABLE messages_fts USING fts5(
                    id UNINDEXED,
                    subject,
                    fromName,
                    fromAddress,
                    toAddress,
                    summary,
                    snippet,
                    verificationCode,
                    trackingNumber,
                    tokenize = 'unicode61'
                )
            """)
        }

        migrator.registerMigration("v2_pending_mutations") { db in
            try db.create(table: "pending_mutations") { t in
                t.primaryKey("id", .text)
                t.column("messageId", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("boolValue", .boolean)
                t.column("stringValue", .text)
                t.column("createdAt", .text).notNull()
                t.column("attempts", .integer).notNull().defaults(to: 0)
                t.column("lastError", .text)
            }
            try db.create(index: "idx_pending_mutations_created", on: "pending_mutations", columns: ["createdAt", "id"])
            try db.create(index: "idx_pending_mutations_msg", on: "pending_mutations", columns: ["messageId"])
        }

        migrator.registerMigration("v3_digests_cache") { db in
            try db.create(table: "digests_cache") { t in
                t.primaryKey("id", .text)
                t.column("digestDate", .text).notNull()
                t.column("createdAt", .text).notNull()
                t.column("summaryJson", .text).notNull()
                t.column("detailJson", .text)
            }
            try db.create(index: "idx_digests_cache_created", on: "digests_cache", columns: ["createdAt", "id"])
        }

        migrator.registerMigration("v4_inbox_and_glance") { db in
            try db.execute(sql: "UPDATE messages SET action = 'inbox' WHERE action = 'digest'")
            try db.execute(sql: "DROP TABLE IF EXISTS digests_cache")
            try db.create(table: "glance_cache") { t in
                t.primaryKey("id", .text)
                t.column("payloadJson", .text).notNull()
                t.column("updatedAt", .text).notNull()
            }
            try db.alter(table: "body_cache") { t in
                t.add(column: "remoteImagesDecision", .text)
                t.add(column: "remoteImagesDecisionSource", .text)
            }
        }
        return migrator
    }

    // MARK: - Sync State

    func lastSyncSeq() throws -> Int {
        try dbQueue.read { db in
            let row = try SyncMetaEntity.fetchOne(db, key: "last_sync_seq")
            return row.flatMap { Int($0.value) } ?? 0
        }
    }

    func setLastSyncSeq(_ seq: Int) throws {
        try dbQueue.write { db in
            try SyncMetaEntity(key: "last_sync_seq", value: String(seq)).save(db)
        }
    }

    func lastSyncedAt() throws -> Date? {
        try dbQueue.read { db in
            guard let row = try SyncMetaEntity.fetchOne(db, key: "last_synced_at") else { return nil }
            return DateFormatting.parseISO8601(row.value)
        }
    }

    func setLastSyncedAt(_ date: Date) throws {
        try dbQueue.write { db in
            try SyncMetaEntity(key: "last_synced_at", value: DateFormatting.toISO8601(date)).save(db)
        }
    }

    // MARK: - Writes

    func applySyncBatch(updated: [MessageEntity], deletedIds: [String], newSeq: Int) throws {
        try dbQueue.write { db in
            for rawMsg in updated {
                let pending = try PendingMutationEntity.fetchAll(
                    db,
                    sql: "SELECT * FROM pending_mutations WHERE messageId = ? ORDER BY createdAt ASC, id ASC",
                    arguments: [rawMsg.id]
                )
                if pending.contains(where: { $0.mutationKind == .delete }) {
                    try MessageEntity.deleteOne(db, key: rawMsg.id)
                    try BodyCacheEntity.deleteOne(db, key: rawMsg.id)
                    try db.execute(sql: "DELETE FROM messages_fts WHERE id = ?", arguments: [rawMsg.id])
                    continue
                }

                var msg = rawMsg
                for mutation in pending {
                    guard let kind = mutation.mutationKind else { continue }
                    switch kind {
                    case .patchRead:
                        if let val = mutation.boolValue { msg.isRead = val }
                    case .patchStar:
                        if let val = mutation.boolValue { msg.isStarred = val }
                    case .patchArchive:
                        if mutation.boolValue == true {
                            msg.archivedAt = mutation.stringValue ?? msg.archivedAt ?? DateFormatting.toISO8601(Date())
                        } else if mutation.boolValue == false {
                            msg.archivedAt = nil
                        }
                    case .patchSnooze:
                        msg.snoozedUntil = mutation.stringValue
                    case .delete:
                        break
                    }
                }
                try msg.save(db)
                try upsertFTS(db: db, msg: msg)
            }
            if !deletedIds.isEmpty {
                for id in deletedIds {
                    try MessageEntity.deleteOne(db, key: id)
                    try BodyCacheEntity.deleteOne(db, key: id)
                    try db.execute(sql: "DELETE FROM messages_fts WHERE id = ?", arguments: [id])
                    try db.execute(sql: "DELETE FROM pending_mutations WHERE messageId = ?", arguments: [id])
                }
            }
            try SyncMetaEntity(key: "last_sync_seq", value: String(newSeq)).save(db)
        }
    }

    func fetchMessage(id: String) throws -> MessageEntity? {
        try dbQueue.read { db in
            try MessageEntity.fetchOne(db, key: id)
        }
    }

    func fetchMessages(ids: [String]) throws -> [String: MessageEntity] {
        var seen = Set<String>()
        var uniqueIds: [String] = []
        for id in ids where !id.isEmpty {
            if seen.insert(id).inserted {
                uniqueIds.append(id)
            }
        }
        guard !uniqueIds.isEmpty else { return [:] }

        return try dbQueue.read { db in
            var map: [String: MessageEntity] = [:]
            let chunkSize = 200
            var start = 0
            while start < uniqueIds.count {
                let end = min(start + chunkSize, uniqueIds.count)
                let chunk = Array(uniqueIds[start..<end])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ",")
                var arguments = StatementArguments()
                for id in chunk {
                    arguments += [id]
                }
                let rows = try MessageEntity.fetchAll(
                    db,
                    sql: "SELECT * FROM messages WHERE id IN (\(placeholders))",
                    arguments: arguments
                )
                for row in rows {
                    map[row.id] = row
                }
                start = end
            }
            return map
        }
    }

    func fetchLatestMessageId() throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT id FROM messages ORDER BY receivedAt DESC, id DESC LIMIT 1")
        }
    }

    func upsertMessage(_ msg: MessageEntity) throws {
        try dbQueue.write { db in
            try msg.save(db)
            try upsertFTS(db: db, msg: msg)
        }
    }

    func deleteMessages(ids: [String]) throws {
        guard !ids.isEmpty else { return }
        try dbQueue.write { db in
            for id in ids {
                try MessageEntity.deleteOne(db, key: id)
                try BodyCacheEntity.deleteOne(db, key: id)
                try db.execute(sql: "DELETE FROM messages_fts WHERE id = ?", arguments: [id])
            }
        }
    }

    func resetAllData() throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM messages")
            try db.execute(sql: "DELETE FROM body_cache")
            try db.execute(sql: "DELETE FROM messages_fts")
            try db.execute(sql: "DELETE FROM pending_mutations")
            try db.execute(sql: "DELETE FROM glance_cache")
            try db.execute(sql: "DELETE FROM sync_meta")
        }
    }

    // MARK: - Offline Pending Mutations

    func enqueuePendingMutation(
        messageId: String,
        kind: PendingMutationKind,
        boolValue: Bool? = nil,
        stringValue: String? = nil,
        lastError: String? = nil,
        now: Date = Date()
    ) throws {
        try dbQueue.write { db in
            if kind == .delete {
                try db.execute(sql: "DELETE FROM pending_mutations WHERE messageId = ?", arguments: [messageId])
            } else {
                try db.execute(
                    sql: "DELETE FROM pending_mutations WHERE messageId = ? AND kind = ?",
                    arguments: [messageId, kind.rawValue]
                )
            }

            let entity = PendingMutationEntity(
                id: UUID().uuidString,
                messageId: messageId,
                kind: kind.rawValue,
                boolValue: boolValue,
                stringValue: stringValue,
                createdAt: DateFormatting.toISO8601(now),
                attempts: lastError == nil ? 0 : 1,
                lastError: lastError
            )
            try entity.save(db)
        }
    }

    func clearPendingMutation(messageId: String, kind: PendingMutationKind? = nil) throws {
        try dbQueue.write { db in
            if let kind {
                try db.execute(
                    sql: "DELETE FROM pending_mutations WHERE messageId = ? AND kind = ?",
                    arguments: [messageId, kind.rawValue]
                )
            } else {
                try db.execute(sql: "DELETE FROM pending_mutations WHERE messageId = ?", arguments: [messageId])
            }
        }
    }

    func fetchPendingMutations() throws -> [PendingMutationEntity] {
        try dbQueue.read { db in
            try PendingMutationEntity.fetchAll(
                db,
                sql: "SELECT * FROM pending_mutations ORDER BY createdAt ASC, id ASC"
            )
        }
    }

    func pendingMutationsCount() throws -> Int {
        try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_mutations") ?? 0
        }
    }

    func hasPendingMutations(messageId: String) throws -> Bool {
        try dbQueue.read { db in
            let count = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM pending_mutations WHERE messageId = ?",
                arguments: [messageId]
            ) ?? 0
            return count > 0
        }
    }

    func deletePendingMutation(id: String) throws {
        _ = try dbQueue.write { db in
            try PendingMutationEntity.deleteOne(db, key: id)
        }
    }

    func recordPendingMutationFailure(id: String, error: String) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE pending_mutations SET attempts = attempts + 1, lastError = ? WHERE id = ?",
                arguments: [error, id]
            )
        }
    }

    private func upsertFTS(db: Database, msg: MessageEntity) throws {
        try db.execute(sql: "DELETE FROM messages_fts WHERE id = ?", arguments: [msg.id])
        try db.execute(
            sql: """
            INSERT INTO messages_fts (
                id, subject, fromName, fromAddress, toAddress, summary, snippet, verificationCode, trackingNumber
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                msg.id,
                msg.subject,
                msg.fromName ?? "",
                msg.fromAddress,
                msg.toAddress,
                msg.summary ?? "",
                msg.snippet ?? "",
                msg.verificationCode ?? "",
                msg.trackingNumber ?? "",
            ]
        )
    }

    // MARK: - AI Glance Cache

    private static let glanceCacheKey = "latest"

    func saveGlanceCache(_ response: V1GlanceResponse, now: Date = Date()) throws {
        let data = try JSONEncoder().encode(response)
        guard let json = String(data: data, encoding: .utf8) else { return }
        let updatedAt = DateFormatting.toISO8601(now)
        try dbQueue.write { db in
            try db.execute(
                sql: """
                INSERT INTO glance_cache (id, payloadJson, updatedAt)
                VALUES (?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    payloadJson = excluded.payloadJson,
                    updatedAt = excluded.updatedAt
                """,
                arguments: [Self.glanceCacheKey, json, updatedAt]
            )
        }
    }

    func fetchGlanceCache() throws -> V1GlanceResponse? {
        try dbQueue.read { db in
            guard let raw = try String.fetchOne(
                db,
                sql: "SELECT payloadJson FROM glance_cache WHERE id = ?",
                arguments: [Self.glanceCacheKey]
            ),
            let data = raw.data(using: .utf8) else {
                return nil
            }
            return try? JSONDecoder().decode(V1GlanceResponse.self, from: data)
        }
    }

    // MARK: - Body Cache

    func cachedBody(id: String) throws -> BodyCacheEntity? {
        try dbQueue.read { db in
            try BodyCacheEntity.fetchOne(db, key: id)
        }
    }

    func saveBodyCache(_ cache: BodyCacheEntity, maxEntries: Int = 300) throws {
        try dbQueue.write { db in
            try cache.save(db)
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_cache") ?? 0
            if count > maxEntries {
                let overflow = count - maxEntries
                try db.execute(
                    sql: "DELETE FROM body_cache WHERE id IN (SELECT id FROM body_cache ORDER BY fetchedAt ASC LIMIT ?)",
                    arguments: [overflow]
                )
            }
        }
    }

    // MARK: - Queries

    func fetchMessages(
        view: MailboxViewKind,
        categoryFilter: MailCategory? = nil,
        unreadOnly: Bool = false,
        keyInfoOnly: Bool = false,
        originFilter: ForwardOrigin? = nil,
        senderFilter: String? = nil,
        gmailAlias: String = "",
        outlookAlias: String = "",
        neteaseAlias: String = "",
        searchQuery: String = "",
        now: Date = Date()
    ) throws -> [MessageEntity] {
        try dbQueue.read { db in
            var clauses: [String] = []
            var arguments = StatementArguments()
            let nowIso = DateFormatting.toISO8601(now)

            switch view {
            case .focus:
                clauses.append("direction = 'inbound'")
                clauses.append("action = 'forward'")
                clauses.append("archivedAt IS NULL")
                clauses.append("(snoozedUntil IS NULL OR snoozedUntil <= ?)")
                arguments += [nowIso]
            case .inbox:
                clauses.append("direction = 'inbound'")
                clauses.append("action = 'inbox'")
                clauses.append("archivedAt IS NULL")
                clauses.append("(snoozedUntil IS NULL OR snoozedUntil <= ?)")
                arguments += [nowIso]
            case .quarantine:
                clauses.append("direction = 'inbound'")
                clauses.append("action = 'quarantine'")
                clauses.append("archivedAt IS NULL")
            case .snoozed:
                clauses.append("archivedAt IS NULL")
                clauses.append("snoozedUntil IS NOT NULL")
                clauses.append("snoozedUntil > ?")
                arguments += [nowIso]
            case .sent:
                clauses.append("direction = 'outbound'")
                clauses.append("archivedAt IS NULL")
            case .starred:
                clauses.append("isStarred = 1")
            case .archived:
                clauses.append("archivedAt IS NOT NULL")
            case .all:
                break
            }

            if let categoryFilter {
                clauses.append("category = ?")
                arguments += [categoryFilter.rawValue]
            }

            if unreadOnly && view != .sent {
                clauses.append("isRead = 0")
            }

            if keyInfoOnly {
                clauses.append("(verificationCode IS NOT NULL OR amount IS NOT NULL OR deadline IS NOT NULL OR trackingNumber IS NOT NULL)")
            }

            if let trimmedSender = senderFilter?.trimmingCharacters(in: .whitespacesAndNewlines),
               !trimmedSender.isEmpty {
                clauses.append("LOWER(fromAddress) = ?")
                arguments += [trimmedSender.lowercased()]
            }

            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let like = "%\(trimmed)%"
                clauses.append("""
                    (id IN (SELECT id FROM messages_fts WHERE messages_fts MATCH ?)
                     OR subject LIKE ?
                     OR fromAddress LIKE ?
                     OR fromName LIKE ?
                     OR summary LIKE ?
                     OR verificationCode LIKE ?)
                """)
                let ftsTerm = trimmed
                    .split(whereSeparator: { $0.isWhitespace })
                    .map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"*" }
                    .joined(separator: " ")
                arguments += [
                    ftsTerm.isEmpty ? trimmed : ftsTerm,
                    like,
                    like,
                    like,
                    like,
                    like,
                ]
            }

            let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let sql = "SELECT * FROM messages \(whereSQL) ORDER BY receivedAt DESC, id DESC LIMIT 400"
            let rows = try MessageEntity.fetchAll(db, sql: sql, arguments: arguments)

            if let originFilter {
                return rows.filter {
                    ForwardOrigin.detect(
                        toAddress: $0.toAddress,
                        gmailAlias: gmailAlias,
                        outlookAlias: outlookAlias,
                        neteaseAlias: neteaseAlias
                    ) == originFilter
                }
            }
            return rows
        }
    }

    func fetchThread(threadId: String) throws -> [MessageEntity] {
        try dbQueue.read { db in
            try MessageEntity.fetchAll(
                db,
                sql: "SELECT * FROM messages WHERE threadId = ? ORDER BY receivedAt ASC, id ASC",
                arguments: [threadId]
            )
        }
    }

    func fetchLocalCounts(now: Date = Date()) throws -> MailboxCounts {
        try dbQueue.read { db in
            let nowIso = DateFormatting.toISO8601(now)
            let row = try Row.fetchOne(db, sql: """
                SELECT
                  COALESCE(SUM(CASE WHEN direction = 'inbound' AND action = 'forward' AND archivedAt IS NULL AND (snoozedUntil IS NULL OR snoozedUntil <= ?) AND isRead = 0 THEN 1 ELSE 0 END), 0) AS focusUnread,
                  COALESCE(SUM(CASE WHEN direction = 'inbound' AND action = 'inbox' AND archivedAt IS NULL AND (snoozedUntil IS NULL OR snoozedUntil <= ?) AND isRead = 0 THEN 1 ELSE 0 END), 0) AS inboxUnread,
                  COALESCE(SUM(CASE WHEN direction = 'inbound' AND action = 'quarantine' AND archivedAt IS NULL AND isRead = 0 THEN 1 ELSE 0 END), 0) AS quarantineUnread,
                  COALESCE(SUM(CASE WHEN archivedAt IS NULL AND snoozedUntil IS NOT NULL AND snoozedUntil > ? THEN 1 ELSE 0 END), 0) AS snoozedCount,
                  COALESCE(SUM(CASE WHEN direction = 'inbound' AND archivedAt IS NULL AND (snoozedUntil IS NULL OR snoozedUntil <= ?) AND isRead = 0 THEN 1 ELSE 0 END), 0) AS totalUnread
                FROM messages
            """, arguments: [nowIso, nowIso, nowIso, nowIso])

            return MailboxCounts(
                focusUnread: row?["focusUnread"] ?? 0,
                inboxUnread: row?["inboxUnread"] ?? 0,
                quarantineUnread: row?["quarantineUnread"] ?? 0,
                snoozedCount: row?["snoozedCount"] ?? 0,
                totalUnread: row?["totalUnread"] ?? 0
            )
        }
    }

    func fetchKeyInfoUnreadCount() throws -> Int {
        try dbQueue.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM messages
                WHERE direction = 'inbound' AND archivedAt IS NULL AND isRead = 0
                  AND (verificationCode IS NOT NULL OR amount IS NOT NULL OR deadline IS NOT NULL OR trackingNumber IS NOT NULL)
            """) ?? 0
        }
    }

    func fetchStarredCount() throws -> Int {
        try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM messages WHERE isStarred = 1") ?? 0
        }
    }

    func threadCountsMap() throws -> [String: Int] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT threadId, COUNT(*) AS cnt FROM messages GROUP BY threadId HAVING cnt > 1")
            var map: [String: Int] = [:]
            for r in rows {
                if let tid: String = r["threadId"], let cnt: Int = r["cnt"] {
                    map[tid] = cnt
                }
            }
            return map
        }
    }

    func fetchTestableMessages(limit: Int = 50) throws -> [MessageEntity] {
        try dbQueue.read { db in
            try MessageEntity.fetchAll(
                db,
                sql: """
                SELECT * FROM messages
                WHERE direction = 'inbound' AND hasRaw = 1
                ORDER BY receivedAt DESC, id DESC
                LIMIT ?
                """,
                arguments: [limit]
            )
        }
    }
}
