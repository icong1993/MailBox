import CryptoKit
import Foundation
import XCTest
#if canImport(MailBox)
@testable import MailBox
#endif

final class MailBoxTests: XCTestCase {
    private func makeSummaryDTO(
        id: String,
        syncSeq: Int = 1,
        threadId: String = "thread-1",
        fromAddress: String = "noreply@github.com",
        fromName: String? = "GitHub",
        toAddress: String = "assistant-gmail@example.com",
        subject: String = "Test Subject",
        action: StoredAction = .forward,
        isRead: Bool = false,
        isStarred: Bool = false,
        archivedAt: String? = nil
    ) -> V1MessageSummaryDTO {
        V1MessageSummaryDTO(
            id: id,
            syncSeq: syncSeq,
            threadId: threadId,
            direction: .inbound,
            receivedAt: "2026-12-08T01:00:00.000Z",
            updatedAt: "2026-12-08T01:00:00.000Z",
            fromAddress: fromAddress,
            fromName: fromName,
            toAddress: toAddress,
            subject: subject,
            snippet: "Your verification code is 849201",
            summary: "GitHub 安全登录验证码 849201",
            keyInfo: KeyInfo(verificationCode: "849201", amount: nil, deadline: nil, trackingNumber: nil),
            category: .verification,
            importance: .high,
            confidence: 0.98,
            action: action,
            path: "ai",
            escalated: false,
            dmarc: .pass,
            digested: false,
            hasRaw: true,
            hasAttachments: false,
            isRead: isRead,
            isStarred: isStarred,
            archivedAt: archivedAt,
            snoozedUntil: nil
        )
    }

    func testEmptyBodySHA256MatchesServerConstant() {
        XCTAssertEqual(
            Base64URL.sha256(Data()),
            "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU"
        )
    }

    func testCanonicalStringFormat() {
        let canonical = MailSigV1Signer.buildCanonicalString(
            method: "get",
            target: "/api/v1/messages/sync?afterSeq=12&limit=100",
            timestamp: "1764583200",
            nonce: "abcdefghijklmnopqr",
            body: Data(),
            rawToken: "mt_live_test_token"
        )

        let lines = canonical.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(lines.count, 7)
        XCTAssertEqual(lines[0], "MAIL-SIG-V1")
        XCTAssertEqual(lines[1], "GET")
        XCTAssertEqual(lines[2], "/api/v1/messages/sync?afterSeq=12&limit=100")
        XCTAssertEqual(lines[3], "1764583200")
        XCTAssertEqual(lines[4], "abcdefghijklmnopqr")
        XCTAssertEqual(lines[5], "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")
        XCTAssertEqual(lines[6], Base64URL.sha256("mt_live_test_token"))
    }

    func testP256PublicKeyAndRawSignatureRoundTrip() throws {
        let privateKey = P256.Signing.PrivateKey()
        let x963 = privateKey.publicKey.x963Representation
        XCTAssertEqual(x963.count, 65)
        XCTAssertEqual(x963.first, 0x04)

        let payload = Data("MAIL-SIG-V1\nGET\n/api/v1/me\n1\nabcdefghijklmnopqr\n47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU\ntok".utf8)
        let rawSig = try privateKey.signature(for: payload).rawRepresentation
        XCTAssertEqual(rawSig.count, 64)

        let reconstructed = try P256.Signing.ECDSASignature(rawRepresentation: rawSig)
        XCTAssertTrue(privateKey.publicKey.isValidSignature(reconstructed, for: payload))
    }

    func testDatabaseSyncAndFTS5Search() throws {
        let db = try MailDatabase(path: nil)
        let dto = makeSummaryDTO(
            id: "11111111-1111-1111-1111-111111111111",
            syncSeq: 5,
            subject: "GitHub 登录验证码"
        )

        try db.applySyncBatch(updated: [MessageEntity(from: dto)], deletedIds: [], newSeq: 5)
        XCTAssertEqual(try db.lastSyncSeq(), 5)

        let focus = try db.fetchMessages(view: .focus)
        XCTAssertEqual(focus.count, 1)
        XCTAssertEqual(focus.first?.verificationCode, "849201")

        let searched = try db.fetchMessages(view: .all, searchQuery: "849201")
        XCTAssertEqual(searched.count, 1)
        XCTAssertEqual(searched.first?.id, dto.id)

        let counts = try db.fetchLocalCounts()
        XCTAssertEqual(counts.focusUnread, 1)
        XCTAssertEqual(try db.fetchKeyInfoUnreadCount(), 1)
    }

    func testForwardOriginDetection() {
        XCTAssertEqual(
            ForwardOrigin.detect(
                toAddress: "assistant-gmail@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com"
            ),
            .gmail
        )
        XCTAssertEqual(
            ForwardOrigin.detect(
                toAddress: "assistant-outlook@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com"
            ),
            .outlook
        )
        XCTAssertEqual(
            ForwardOrigin.detect(
                toAddress: "hi@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com"
            ),
            .direct
        )
    }

    func testPendingMutationQueueCoalescingAndSyncOverlay() throws {
        let db = try MailDatabase(path: nil)
        let baseDto = makeSummaryDTO(id: "msg-1", syncSeq: 1, isRead: false, isStarred: false)
        try db.applySyncBatch(updated: [MessageEntity(from: baseDto)], deletedIds: [], newSeq: 1)

        try db.enqueuePendingMutation(messageId: "msg-1", kind: .patchRead, boolValue: false)
        try db.enqueuePendingMutation(messageId: "msg-1", kind: .patchRead, boolValue: true)
        try db.enqueuePendingMutation(messageId: "msg-1", kind: .patchStar, boolValue: true)

        XCTAssertEqual(try db.pendingMutationsCount(), 2)
        let queued = try db.fetchPendingMutations()
        XCTAssertEqual(queued.first(where: { $0.mutationKind == .patchRead })?.boolValue, true)

        // 服务端同步返回旧状态时，应被未回放的本地离线操作叠加保护
        let staleServer = makeSummaryDTO(id: "msg-1", syncSeq: 2, isRead: false, isStarred: false)
        try db.applySyncBatch(updated: [MessageEntity(from: staleServer)], deletedIds: [], newSeq: 2)
        let stored = try db.fetchMessage(id: "msg-1")
        XCTAssertEqual(stored?.isRead, true)
        XCTAssertEqual(stored?.isStarred, true)
        XCTAssertEqual(try db.lastSyncSeq(), 2)

        try db.clearPendingMutation(messageId: "msg-1", kind: .patchRead)
        XCTAssertEqual(try db.pendingMutationsCount(), 1)
        XCTAssertTrue(try db.hasPendingMutations(messageId: "msg-1"))

        // 删除操作入队会清理同消息其它待回放项，并防止后续同步重新复活该消息
        try db.enqueuePendingMutation(messageId: "msg-1", kind: .delete)
        XCTAssertEqual(try db.pendingMutationsCount(), 1)
        XCTAssertEqual(try db.fetchPendingMutations().first?.mutationKind, .delete)

        try db.applySyncBatch(updated: [MessageEntity(from: staleServer)], deletedIds: [], newSeq: 3)
        XCTAssertNil(try db.fetchMessage(id: "msg-1"))
    }

    func testSenderFilterQuery() throws {
        let db = try MailDatabase(path: nil)
        let m1 = MessageEntity(from: makeSummaryDTO(
            id: "s1",
            fromAddress: "Billing@Example.com",
            action: .forward
        ))
        let m2 = MessageEntity(from: makeSummaryDTO(
            id: "s2",
            fromAddress: "billing@example.com",
            action: .digest,
            archivedAt: "2026-12-08T02:00:00.000Z"
        ))
        let m3 = MessageEntity(from: makeSummaryDTO(
            id: "s3",
            fromAddress: "other@example.com",
            action: .forward
        ))

        try db.applySyncBatch(updated: [m1, m2, m3], deletedIds: [], newSeq: 10)

        let matched = try db.fetchMessages(view: .all, senderFilter: "  billing@example.com ")
        XCTAssertEqual(Set(matched.map(\.id)), Set(["s1", "s2"]))
    }

    func testSenderDisplayFormatter() {
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: "GitHub Security", fromAddress: "noreply@github.com"),
            "GitHub Security"
        )
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: "  noreply@mail.ab.example ", fromAddress: "noreply@mail.ab.example"),
            "AB"
        )
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: nil, fromAddress: "wealth.management@ab.example"),
            "Wealth Management"
        )
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: nil, fromAddress: "noreply@notify.cloudflare.com"),
            "Cloudflare"
        )
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: nil, fromAddress: "no-reply@mail.ab.example"),
            "AB"
        )
        XCTAssertEqual(
            SenderDisplayFormatter.displayName(fromName: nil, fromAddress: "123456@qq.com"),
            "123456@qq.com"
        )
        XCTAssertTrue(
            SenderDisplayFormatter.shouldShowAddressSubtitle(
                displayName: "Wealth Management",
                fromAddress: "wealth.management@ab.example"
            )
        )
        XCTAssertFalse(
            SenderDisplayFormatter.shouldShowAddressSubtitle(
                displayName: "123456@qq.com",
                fromAddress: "123456@qq.com"
            )
        )
    }

    func testMailAPIErrorClassification() {
        XCTAssertTrue(MailAPIError.network("offline").isRetryableOfflineError)
        XCTAssertTrue(
            MailAPIError.server(status: 503, code: "ERR", message: "", reason: nil, serverTime: nil, requestId: nil)
                .isRetryableOfflineError
        )
        XCTAssertTrue(
            MailAPIError.server(status: 429, code: "RATE", message: "", reason: nil, serverTime: nil, requestId: nil)
                .isRetryableOfflineError
        )
        XCTAssertFalse(
            MailAPIError.server(status: 400, code: "BAD", message: "", reason: nil, serverTime: nil, requestId: nil)
                .isRetryableOfflineError
        )
        XCTAssertTrue(
            MailAPIError.server(status: 402, code: "PLAN_RESTRICTED", message: "", reason: nil, serverTime: nil, requestId: nil)
                .isPlanRestricted
        )
    }

    func testComposeModelPersistenceRoundTrip() throws {
        let model = ComposeModel(
            id: "draft-dock-1",
            draftId: "srv-1",
            replyToMessageId: "msg-orig",
            threadId: "thread-orig",
            fromAddress: "alias@example.com",
            fromName: "Alias Sender",
            toText: "alice@example.com",
            ccText: "bob@example.com",
            bccText: "",
            subject: "Quarterly Update",
            bodyText: "Hello Alice",
            attachments: [
                DraftAttachmentDTO(id: "att-1", filename: "report.pdf", mimeType: "application/pdf", size: 2048),
            ],
            openAiOnAppear: true,
            planRestrictedNotice: "transient warning"
        )

        let data = try JSONEncoder().encode(model)
        let decoded = try JSONDecoder().decode(ComposeModel.self, from: data)

        XCTAssertEqual(decoded.id, "draft-dock-1")
        XCTAssertEqual(decoded.draftId, "srv-1")
        XCTAssertEqual(decoded.fromAddress, "alias@example.com")
        XCTAssertEqual(decoded.fromName, "Alias Sender")
        XCTAssertEqual(decoded.toText, "alice@example.com")
        XCTAssertEqual(decoded.ccText, "bob@example.com")
        XCTAssertEqual(decoded.subject, "Quarterly Update")
        XCTAssertEqual(decoded.bodyText, "Hello Alice")
        XCTAssertEqual(decoded.attachments.count, 1)
        XCTAssertFalse(decoded.openAiOnAppear)
        XCTAssertNil(decoded.planRestrictedNotice)
    }

    func testSavePolicyRequestEncodesExplicitNullBaseUpdatedAt() throws {
        let settings = ServerSettingsData(
            senderName: "MailBox Assistant",
            classifierMode: .tiered,
            llmModel: "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            clairicModel: "@cf/cloudflare/clairic",
            maxBodyChars: 6000,
            clairicMaxBodyChars: 2500,
            aiGatewayId: "mail-assistant",
            aiGatewayCollectLog: false,
            immediateDelivery: .summary,
            retentionDays: 180,
            telegramSummaries: true,
            telegramDigests: false,
            telegramQuiet: true
        )

        let nilReqData = try JSONEncoder().encode(SavePolicyRequest(baseUpdatedAt: nil, data: settings))
        let nilObj = try XCTUnwrap(JSONSerialization.jsonObject(with: nilReqData) as? [String: Any])
        XCTAssertTrue(nilObj.keys.contains("baseUpdatedAt"))
        XCTAssertTrue(nilObj["baseUpdatedAt"] is NSNull)
        XCTAssertNotNil(nilObj["data"] as? [String: Any])

        let datedReqData = try JSONEncoder().encode(
            SavePolicyRequest(baseUpdatedAt: "2026-12-08T10:00:00.000Z", data: settings)
        )
        let datedObj = try XCTUnwrap(JSONSerialization.jsonObject(with: datedReqData) as? [String: Any])
        XCTAssertEqual(datedObj["baseUpdatedAt"] as? String, "2026-12-08T10:00:00.000Z")
    }

    func testRuleTestRequestAndResponseCodable() throws {
        let categoryPolicy = CategoryPolicy(description: "Test category", action: .digest, review: false)
        var categories: [String: CategoryPolicy] = [:]
        for cat in MailCategory.allCases {
            categories[cat.rawValue] = categoryPolicy
        }
        let draftRules = RulesData(
            senderRules: [
                SenderRule(
                    id: "rule0001",
                    enabled: true,
                    match: .domain,
                    value: "github.com",
                    action: .digest,
                    note: "digest updates"
                ),
            ],
            categories: categories,
            guidance: "Prefer digest for weekly newsletters",
            quarantineMinConfidence: 0.85,
            escalationConfidence: 0.75,
            reviewHighImportance: true,
            forwardHighImportance: true,
            forwardVerification: true
        )

        let reqData = try JSONEncoder().encode(RuleTestRequest(messageId: "msg-test-1", rules: draftRules))
        let reqObj = try XCTUnwrap(JSONSerialization.jsonObject(with: reqData) as? [String: Any])
        XCTAssertEqual(reqObj["messageId"] as? String, "msg-test-1")
        XCTAssertNotNil(reqObj["rules"] as? [String: Any])

        let responseJSON = """
        {
          "message": {
            "id": "msg-test-1",
            "subject": "Weekly Digest",
            "fromAddress": "news@github.com",
            "receivedAt": "2026-12-08T08:00:00.000Z"
          },
          "before": {
            "action": "forward",
            "reason": "AI 初筛重要",
            "category": "notification",
            "confidence": 0.72,
            "path": "clairic"
          },
          "after": {
            "action": "digest",
            "reason": "命中发件人规则",
            "source": "rule",
            "category": null,
            "importance": null,
            "confidence": null,
            "summary": "周报摘要内容",
            "path": "rule",
            "senderRule": {
              "id": "rule0001",
              "action": "digest",
              "label": "domain:github.com"
            },
            "trace": {
              "resolvedBy": "rule",
              "escalation": null,
              "steps": [
                {
                  "classifier": "clairic",
                  "ok": true,
                  "category": "newsletter",
                  "confidence": 0.91,
                  "error": null
                }
              ]
            },
            "error": null
          },
          "durationMs": 1420
        }
        """

        let decoded = try JSONDecoder().decode(RuleTestResponse.self, from: Data(responseJSON.utf8))
        XCTAssertTrue(decoded.isChanged)
        XCTAssertEqual(decoded.before.action, .forward)
        XCTAssertEqual(decoded.after.action, .digest)
        XCTAssertEqual(decoded.after.senderRule?.action, .digest)
        XCTAssertEqual(decoded.after.trace?.steps.count, 1)
        XCTAssertEqual(decoded.durationMs, 1420)
        XCTAssertEqual(ClassifierPathFormatter.displayName(for: "clairic+llm"), "双模型复核")
    }

    func testServerSettingsResponseCodableAndValidation() throws {
        let json = """
        {
          "kind": "settings",
          "data": {
            "senderName": "MailBox Assistant",
            "classifierMode": "tiered",
            "llmModel": "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            "clairicModel": "@cf/cloudflare/clairic",
            "maxBodyChars": 6000,
            "clairicMaxBodyChars": 2500,
            "aiGatewayId": "mail-gw",
            "aiGatewayCollectLog": true,
            "immediateDelivery": "both",
            "retentionDays": 180,
            "telegramSummaries": true,
            "telegramDigests": true,
            "telegramQuiet": false
          },
          "meta": {
            "updatedBy": "admin@example.com",
            "updatedAt": "2026-12-08T10:00:00.000Z"
          },
          "invalid": false,
          "defaults": {
            "senderName": "Default Assistant",
            "classifierMode": "tiered",
            "llmModel": "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            "clairicModel": "@cf/cloudflare/clairic",
            "maxBodyChars": 6000,
            "clairicMaxBodyChars": 2500,
            "aiGatewayId": "",
            "aiGatewayCollectLog": false,
            "immediateDelivery": "summary",
            "retentionDays": 90,
            "telegramSummaries": false,
            "telegramDigests": false,
            "telegramQuiet": true
          },
          "readonly": {
            "destination": "inbox@example.com",
            "senderAddress": "assistant@example.com",
            "timezone": "Asia/Shanghai",
            "trustedAuthservSuffix": "mx.cloudflare.net",
            "accessTeamDomain": "team.cloudflareaccess.com"
          }
        }
        """

        let decoded = try JSONDecoder().decode(ServerSettingsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.kind, "settings")
        XCTAssertEqual(decoded.data.classifierMode, .tiered)
        XCTAssertEqual(decoded.data.immediateDelivery, .both)
        XCTAssertEqual(decoded.data.retentionDays, 180)
        XCTAssertTrue(decoded.data.aiGatewayCollectLog)
        XCTAssertEqual(decoded.defaults?.retentionDays, 90)
        XCTAssertEqual(decoded.readonly?.destination, "inbox@example.com")
        XCTAssertEqual(decoded.readonly?.trustedAuthservSuffix, "mx.cloudflare.net")
        XCTAssertTrue(decoded.data.validationErrors().isEmpty)

        let notifyOnlyModes = try JSONDecoder().decode([ImmediateDeliveryMode].self, from: Data("[\"notify_only\"]".utf8))
        XCTAssertEqual(notifyOnlyModes, [.notifyOnly])
        let encodedNotifyOnlyModes = try String(data: JSONEncoder().encode([ImmediateDeliveryMode.notifyOnly]), encoding: .utf8)
        XCTAssertEqual(encodedNotifyOnlyModes, "[\"notify_only\"]")

        var notifyOnlySettings = decoded.data
        notifyOnlySettings.immediateDelivery = .notifyOnly
        let encodedNotifyOnlySettings = try JSONEncoder().encode(notifyOnlySettings)
        let roundTripNotifyOnlySettings = try JSONDecoder().decode(ServerSettingsData.self, from: encodedNotifyOnlySettings)
        XCTAssertEqual(roundTripNotifyOnlySettings.immediateDelivery, .notifyOnly)

        for mode in ImmediateDeliveryMode.allCases {
            XCTAssertFalse(mode.displayName.isEmpty)
            XCTAssertFalse(mode.subtitle.isEmpty)
        }

        var bad = decoded.data
        bad.senderName = "   "
        bad.llmModel = "invalid-model"
        bad.retentionDays = 0
        bad.aiGatewayId = "bad_gateway!"
        let errs = bad.validationErrors()
        XCTAssertEqual(errs.count, 4)

        let invalidSubjectRule = SenderRule(
            id: "subj01",
            enabled: true,
            match: .subject,
            value: "Invoice",
            action: .trust,
            note: ""
        )
        XCTAssertFalse(invalidSubjectRule.validationErrors(index: 0).isEmpty)

        let invalidDomainRule = SenderRule(
            id: "dom001",
            enabled: true,
            match: .domain,
            value: "not_a_domain",
            action: .quarantine,
            note: ""
        )
        XCTAssertFalse(invalidDomainRule.validationErrors(index: 0).isEmpty)
    }

    func testFetchTestableMessagesFiltersInboundWithRaw() throws {
        let db = try MailDatabase(path: nil)

        var oldInboundRaw = MessageEntity(from: makeSummaryDTO(id: "m-old-raw", syncSeq: 1))
        oldInboundRaw.receivedAt = "2026-12-08T01:00:00.000Z"

        var newInboundNoRaw = MessageEntity(from: makeSummaryDTO(id: "m-new-no-raw", syncSeq: 2))
        newInboundNoRaw.receivedAt = "2026-12-08T03:00:00.000Z"
        newInboundNoRaw.hasRaw = false

        var outboundRaw = MessageEntity(from: makeSummaryDTO(id: "m-out-raw", syncSeq: 3))
        outboundRaw.receivedAt = "2026-12-08T04:00:00.000Z"
        outboundRaw.direction = MessageDirection.outbound.rawValue

        var newInboundRaw = MessageEntity(from: makeSummaryDTO(id: "m-new-raw", syncSeq: 4))
        newInboundRaw.receivedAt = "2026-12-08T02:00:00.000Z"

        try db.applySyncBatch(
            updated: [oldInboundRaw, newInboundNoRaw, outboundRaw, newInboundRaw],
            deletedIds: [],
            newSeq: 4
        )

        let testable = try db.fetchTestableMessages(limit: 50)
        XCTAssertEqual(testable.map(\.id), ["m-new-raw", "m-old-raw"])
    }

    func testMailBoxDeepLinkParsing() throws {
        let msgId = "11111111-1111-4111-8111-111111111111"
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://message/\(msgId)"))),
            .message(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://messages/\(msgId)"))),
            .message(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://message?id=\(msgId)"))),
            .message(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///message/\(msgId)"))),
            .message(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest"))),
            .digestList
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digests"))),
            .digestList
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///digest"))),
            .digestList
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest/\(msgId)"))),
            .digest(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digests/\(msgId)"))),
            .digest(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest?id=\(msgId)"))),
            .digest(id: msgId)
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///digest/\(msgId)"))),
            .digest(id: msgId)
        )
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest/bad!"))))
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://"))),
            .home
        )
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "https://example.com/message/\(msgId)"))))
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://message/bad!"))))
    }

    func testDigestDTOsAndDatabaseCacheMigration() throws {
        let listJSON = """
        {
          "items": [
            {
              "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
              "digestDate": "2026-12-09",
              "dateLabel": "2026年12月9日",
              "title": "邮件日报 2026年12月9日：2 封待看，1 封已隔离",
              "timezone": "Asia/Shanghai",
              "counts": { "pending": 2, "quarantined": 1, "forwarded": 3, "total": 6 },
              "classifiedCount": 5,
              "escalatedCount": 1,
              "modelLine": "AI 分类 5 封，其中 1 封交给通用模型复核。",
              "categorySummary": [
                { "category": "newsletter", "label": "订阅", "count": 2 }
              ],
              "createdAt": "2026-12-09T00:00:00.000Z"
            }
          ],
          "nextCursor": "2026-12-09T00:00:00.000Z|aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
          "pendingCount": 4
        }
        """
        let decodedList = try JSONDecoder().decode(V1DigestListResponse.self, from: Data(listJSON.utf8))
        XCTAssertEqual(decodedList.pendingCount, 4)
        XCTAssertEqual(decodedList.items.first?.counts.total, 6)
        XCTAssertEqual(decodedList.items.first?.categorySummary.first?.category, .newsletter)

        let detailJSON = """
        {
          "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
          "digestDate": "2026-12-09",
          "dateLabel": "2026年12月9日",
          "title": "邮件日报 2026年12月9日：1 封待看，0 封已隔离",
          "timezone": "Asia/Shanghai",
          "counts": { "pending": 1, "quarantined": 0, "forwarded": 0, "total": 1 },
          "classifiedCount": 1,
          "escalatedCount": 0,
          "modelLine": "",
          "categorySummary": [
            { "category": "transaction", "label": "交易", "count": 1 }
          ],
          "createdAt": "2026-12-09T00:00:00.000Z",
          "groups": [
            {
              "category": "transaction",
              "label": "交易",
              "items": [
                {
                  "id": "11111111-1111-4111-8111-111111111111",
                  "receivedAt": "2026-12-08T10:00:00.000Z",
                  "time": "18:00",
                  "fromAddress": "billing@example.com",
                  "fromName": "Billing",
                  "toAddress": "me@example.com",
                  "sender": "Billing <billing@example.com>",
                  "subject": "十二月账单",
                  "category": "transaction",
                  "importance": "normal",
                  "summary": "账单金额 ¥128.00",
                  "keyInfo": { "amount": "¥128.00" },
                  "reason": "账单归入早报",
                  "dmarc": "pass"
                }
              ]
            }
          ],
          "quarantined": [],
          "forwarded": []
        }
        """
        let decodedDetail = try JSONDecoder().decode(V1DigestDetailDTO.self, from: Data(detailJSON.utf8))
        XCTAssertEqual(decodedDetail.groups.first?.items.first?.keyInfo.amount, "¥128.00")

        let legacyLatestJSON = """
        {
          "pendingCount": 2,
          "lastDigestAt": "2026-12-09T00:00:00.000Z",
          "items": []
        }
        """
        let decodedLegacyLatest = try JSONDecoder().decode(V1DigestLatestResponse.self, from: Data(legacyLatestJSON.utf8))
        XCTAssertNil(decodedLegacyLatest.latestDigest)

        let db = try MailDatabase(path: nil)
        try db.saveDigestDetail(decodedDetail)
        XCTAssertEqual(try db.fetchCachedDigestDetail(id: decodedDetail.id)?.id, decodedDetail.id)

        // 更新列表摘要不应覆盖已缓存的详情 JSON
        try db.upsertDigestSummaries(decodedList.items)
        XCTAssertEqual(try db.fetchCachedDigestSummaries().count, 1)
        XCTAssertEqual(try db.fetchCachedDigestDetail(id: decodedDetail.id)?.groups.count, 1)

        try db.resetAllData()
        XCTAssertTrue(try db.fetchCachedDigestSummaries().isEmpty)
        XCTAssertNil(try db.fetchCachedDigestDetail(id: decodedDetail.id))
    }

    func testBarkModelsAndBackwardCompatibleServerSettings() throws {
        let legacyJSON = """
        {
          "senderName": "MailBox Assistant",
          "classifierMode": "tiered",
          "llmModel": "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
          "clairicModel": "@cf/cloudflare/clairic",
          "maxBodyChars": 6000,
          "clairicMaxBodyChars": 2500,
          "aiGatewayId": "",
          "aiGatewayCollectLog": false,
          "immediateDelivery": "summary",
          "retentionDays": 180,
          "telegramSummaries": true,
          "telegramDigests": false,
          "telegramQuiet": true
        }
        """
        let decodedLegacy = try JSONDecoder().decode(ServerSettingsData.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decodedLegacy.barkSummaries)
        XCTAssertFalse(decodedLegacy.barkDigests)
        XCTAssertTrue(decodedLegacy.barkQuiet)
        XCTAssertFalse(decodedLegacy.barkAutoCopyOtp)

        let fullSettings = ServerSettingsData(
            senderName: "MailBox",
            classifierMode: .tiered,
            llmModel: "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            clairicModel: "@cf/cloudflare/clairic",
            maxBodyChars: 6000,
            clairicMaxBodyChars: 2500,
            aiGatewayId: "",
            aiGatewayCollectLog: false,
            immediateDelivery: .summary,
            retentionDays: 180,
            telegramSummaries: false,
            telegramDigests: false,
            telegramQuiet: true,
            barkSummaries: true,
            barkDigests: true,
            barkQuiet: false,
            barkAutoCopyOtp: true
        )
        let roundTripData = try JSONEncoder().encode(fullSettings)
        let roundTrip = try JSONDecoder().decode(ServerSettingsData.self, from: roundTripData)
        XCTAssertTrue(roundTrip.barkSummaries)
        XCTAssertTrue(roundTrip.barkDigests)
        XCTAssertFalse(roundTrip.barkQuiet)
        XCTAssertTrue(roundTrip.barkAutoCopyOtp)

        let statusJSON = """
        {
          "configured": true,
          "serverUrl": "https://api.day.app",
          "encrypted": true,
          "encryptAlgorithm": "AES-256-CBC",
          "issue": null
        }
        """
        let status = try JSONDecoder().decode(BarkStatusResponse.self, from: Data(statusJSON.utf8))
        XCTAssertTrue(status.configured)
        XCTAssertEqual(status.serverUrl, "https://api.day.app")
        XCTAssertTrue(status.encrypted)
        XCTAssertEqual(status.encryptAlgorithm, "AES-256-CBC")
        XCTAssertNil(status.issue)

        let testReqData = try JSONEncoder().encode(BarkTestRequest(kind: "summary", messageId: "11111111-1111-4111-8111-111111111111"))
        let testReqObj = try XCTUnwrap(JSONSerialization.jsonObject(with: testReqData) as? [String: Any])
        XCTAssertEqual(testReqObj["kind"] as? String, "summary")
        XCTAssertEqual(testReqObj["messageId"] as? String, "11111111-1111-4111-8111-111111111111")

        let testRes = try JSONDecoder().decode(BarkTestResponse.self, from: Data("{\"ok\":true}".utf8))
        XCTAssertTrue(testRes.ok)
    }

    func testMessageUrgencyAndFreshOTPWindow() throws {
        let baseDate = try XCTUnwrap(DateFormatting.parseISO8601("2026-12-10T03:00:00.000Z"))

        func makeEntity(
            id: String = "msg-1",
            direction: MessageDirection = .inbound,
            receivedOffset: TimeInterval = -10,
            code: String? = "849201",
            importance: MailImportance? = .normal,
            isRead: Bool = false,
            archivedAt: String? = nil
        ) -> MessageEntity {
            let base = makeSummaryDTO(
                id: id,
                isRead: isRead,
                archivedAt: archivedAt
            )
            let dto = V1MessageSummaryDTO(
                id: base.id,
                syncSeq: base.syncSeq,
                threadId: base.threadId,
                direction: direction,
                receivedAt: DateFormatting.toISO8601(baseDate.addingTimeInterval(receivedOffset)),
                updatedAt: base.updatedAt,
                fromAddress: base.fromAddress,
                fromName: base.fromName,
                toAddress: base.toAddress,
                subject: base.subject,
                snippet: base.snippet,
                summary: base.summary,
                keyInfo: KeyInfo(verificationCode: code, amount: nil, deadline: nil, trackingNumber: nil),
                category: base.category,
                importance: importance,
                confidence: base.confidence,
                action: base.action,
                path: base.path,
                escalated: base.escalated,
                dmarc: base.dmarc,
                digested: base.digested,
                hasRaw: base.hasRaw,
                hasAttachments: base.hasAttachments,
                isRead: isRead,
                isStarred: base.isStarred,
                archivedAt: archivedAt,
                snoozedUntil: base.snoozedUntil
            )
            return MessageEntity(from: dto)
        }

        // 新鲜验证码时间窗边界
        XCTAssertEqual(makeEntity(receivedOffset: -10).freshOTPAgeLabel(now: baseDate), "刚刚")
        XCTAssertEqual(makeEntity(receivedOffset: -120).freshOTPAgeLabel(now: baseDate), "2分钟前")
        XCTAssertEqual(makeEntity(receivedOffset: -599).freshOTPAgeLabel(now: baseDate), "9分钟前")
        XCTAssertNil(makeEntity(receivedOffset: -600).freshOTPAgeLabel(now: baseDate))
        XCTAssertEqual(makeEntity(receivedOffset: 30).freshOTPAgeLabel(now: baseDate), "刚刚")
        XCTAssertNil(makeEntity(receivedOffset: 120).freshOTPAgeLabel(now: baseDate))

        // 出站、已归档、空验证码不视为新鲜验证码
        XCTAssertNil(makeEntity(direction: .outbound, receivedOffset: -10).freshOTPAgeLabel(now: baseDate))
        XCTAssertNil(makeEntity(receivedOffset: -10, archivedAt: "2026-12-10T02:59:59.000Z").freshOTPAgeLabel(now: baseDate))
        XCTAssertNil(makeEntity(receivedOffset: -10, code: nil).freshOTPAgeLabel(now: baseDate))
        XCTAssertNil(makeEntity(receivedOffset: -10, code: "   ").freshOTPAgeLabel(now: baseDate))

        // 竖条优先级与已读撤条规则
        let freshHighUnread = makeEntity(receivedOffset: -90, code: "123456", importance: .high, isRead: false)
            .urgencyState(now: baseDate, isVIP: true)
        XCTAssertTrue(freshHighUnread.hasFreshOTP)
        XCTAssertEqual(freshHighUnread.freshOTPAgeLabel, "1分钟前")
        XCTAssertEqual(freshHighUnread.accentBar, .freshOTP)
        XCTAssertFalse(freshHighUnread.showsHighImportanceBadge)

        let freshRead = makeEntity(receivedOffset: -90, code: "123456", importance: .high, isRead: true)
            .urgencyState(now: baseDate, isVIP: true)
        XCTAssertTrue(freshRead.hasFreshOTP)
        XCTAssertEqual(freshRead.accentBar, .none)
        XCTAssertFalse(freshRead.showsHighImportanceBadge)

        let expiredHighUnread = makeEntity(receivedOffset: -700, code: "123456", importance: .high, isRead: false)
            .urgencyState(now: baseDate, isVIP: true)
        XCTAssertFalse(expiredHighUnread.hasFreshOTP)
        XCTAssertNil(expiredHighUnread.freshOTPAgeLabel)
        XCTAssertEqual(expiredHighUnread.accentBar, .highImportance)
        XCTAssertTrue(expiredHighUnread.showsHighImportanceBadge)

        let highRead = makeEntity(receivedOffset: -700, code: nil, importance: .high, isRead: true)
            .urgencyState(now: baseDate)
        XCTAssertEqual(highRead.accentBar, .none)
        XCTAssertTrue(highRead.showsHighImportanceBadge)

        let normalUnread = makeEntity(receivedOffset: -700, code: nil, importance: .normal, isRead: false)
            .urgencyState(now: baseDate)
        XCTAssertEqual(normalUnread.accentBar, .none)
        XCTAssertFalse(normalUnread.showsHighImportanceBadge)

        let vipUnread = makeEntity(receivedOffset: -700, code: nil, importance: .normal, isRead: false)
            .urgencyState(now: baseDate, isVIP: true)
        XCTAssertEqual(vipUnread.accentBar, .vip)
    }

    func testOTPCopyActionPersistenceAndToastFormatting() throws {
        // Codable 编解码
        for action in OTPCopyAction.allCases {
            let encoded = try JSONEncoder().encode(action)
            let decoded = try JSONDecoder().decode(OTPCopyAction.self, from: encoded)
            XCTAssertEqual(decoded, action)
            XCTAssertFalse(action.displayName.isEmpty)
            XCTAssertFalse(action.subtitle.isEmpty)
        }

        // UserDefaults 默认值、写入与非法值回退
        let suiteName = "moe.cong.mailbox.tests.otp.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        XCTAssertEqual(SessionManager.loadOTPCopyAction(defaults: defaults), .markRead)
        SessionManager.saveOTPCopyAction(.archive, defaults: defaults)
        XCTAssertEqual(SessionManager.loadOTPCopyAction(defaults: defaults), .archive)
        SessionManager.saveOTPCopyAction(.copyOnly, defaults: defaults)
        XCTAssertEqual(SessionManager.loadOTPCopyAction(defaults: defaults), .copyOnly)
        defaults.set("unexpected_value", forKey: SessionManager.otpCopyActionDefaultsKey)
        XCTAssertEqual(SessionManager.loadOTPCopyAction(defaults: defaults), .markRead)

        // Toast 文案覆盖
        let unreadActive = MessageEntity(from: makeSummaryDTO(id: "m1", isRead: false, archivedAt: nil))
        let readActive = MessageEntity(from: makeSummaryDTO(id: "m2", isRead: true, archivedAt: nil))
        let unreadArchived = MessageEntity(from: makeSummaryDTO(id: "m3", isRead: false, archivedAt: "2026-12-08T02:00:00.000Z"))
        let readArchived = MessageEntity(from: makeSummaryDTO(id: "m4", isRead: true, archivedAt: "2026-12-08T02:00:00.000Z"))

        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: unreadActive, action: .copyOnly), "已复制验证码 849201")
        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: unreadActive, action: .markRead), "已复制验证码 849201 · 已标为已读")
        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: readActive, action: .markRead), "已复制验证码 849201")
        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: unreadActive, action: .archive), "已复制验证码 849201 · 已归档")
        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: unreadArchived, action: .archive), "已复制验证码 849201 · 已标为已读")
        XCTAssertEqual(SyncEngine.otpCopyToastMessage(code: "849201", for: readArchived, action: .archive), "已复制验证码 849201")
    }

    @MainActor
    func testArchiveAndMarkReadNoOpsRollbackAndDualMutations() async throws {
        let db = try MailDatabase(path: nil)
        let unreadMsg = MessageEntity(from: makeSummaryDTO(id: "m-unread", syncSeq: 1, isRead: false, archivedAt: nil))
        let readMsg = MessageEntity(from: makeSummaryDTO(id: "m-read", syncSeq: 2, isRead: true, archivedAt: nil))
        let archivedReadMsg = MessageEntity(
            from: makeSummaryDTO(id: "m-arch", syncSeq: 3, isRead: true, archivedAt: "2026-12-08T02:00:00.000Z")
        )
        try db.applySyncBatch(updated: [unreadMsg, readMsg, archivedReadMsg], deletedIds: [], newSeq: 3)

        // 验证同封邮件可同时排队 patchRead 与 patchArchive 且互不覆盖
        try db.enqueuePendingMutation(messageId: unreadMsg.id, kind: .patchRead, boolValue: true)
        try db.enqueuePendingMutation(
            messageId: unreadMsg.id,
            kind: .patchArchive,
            boolValue: true,
            stringValue: "2026-12-10T03:00:00.000Z"
        )
        let queued = try db.fetchPendingMutations()
        XCTAssertEqual(queued.count, 2)
        XCTAssertEqual(Set(queued.compactMap(\.mutationKind)), [.patchRead, .patchArchive])
        try db.clearPendingMutation(messageId: unreadMsg.id, kind: .patchRead)
        XCTAssertEqual(try db.fetchPendingMutations().map(\.mutationKind), [.patchArchive])
        try db.clearPendingMutation(messageId: unreadMsg.id)
        XCTAssertEqual(try db.pendingMutationsCount(), 0)

        #if DEBUG
        let demoSession = SessionManager(screenshotDemo: true)
        let engine = SyncEngine(database: db, session: demoSession, enableNetworkMonitor: false)

        // 短路无网络请求路径
        try await engine.applyOTPCopyAction(for: unreadMsg, action: .copyOnly)
        try await engine.applyOTPCopyAction(for: readMsg, action: .markRead)
        try await engine.applyOTPCopyAction(for: archivedReadMsg, action: .archive)
        XCTAssertEqual(try db.fetchMessage(id: unreadMsg.id)?.isRead, false)

        // 未配置客户端（非可重试离线错误）会触发 archiveAndMarkRead 异常并自动回滚本地状态
        do {
            try await engine.archiveAndMarkRead(unreadMsg)
            XCTFail("Expected MailAPIError.notConfigured")
        } catch let error as MailAPIError {
            if case .notConfigured = error {
                // expected
            } else {
                XCTFail("Unexpected MailAPIError: \(error)")
            }
        }
        let rolledBack = try XCTUnwrap(try db.fetchMessage(id: unreadMsg.id))
        XCTAssertFalse(rolledBack.isRead)
        XCTAssertNil(rolledBack.archivedAt)
        XCTAssertEqual(try db.pendingMutationsCount(), 0)
        #endif
    }
}
