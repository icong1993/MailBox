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
                toAddress: "assistant-163@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com",
                neteaseAlias: "assistant-163@example.com"
            ),
            .netease163
        )
        XCTAssertEqual(
            ForwardOrigin.detect(
                toAddress: "assistant-163@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com"
            ),
            .netease163
        )
        XCTAssertEqual(
            ForwardOrigin.detect(
                toAddress: "hi@example.com",
                gmailAlias: "assistant-gmail@example.com",
                outlookAlias: "assistant-outlook@example.com",
                neteaseAlias: "assistant-163@example.com"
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
            action: .inbox,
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
        let categoryPolicy = CategoryPolicy(description: "Test category", action: .inbox, review: false)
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
                    action: .inbox,
                    note: "inbox updates"
                ),
            ],
            categories: categories,
            guidance: "Prefer inbox for weekly newsletters",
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
            "subject": "Weekly Newsletter",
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
            "action": "inbox",
            "reason": "命中发件人规则",
            "source": "rule",
            "category": null,
            "importance": null,
            "confidence": null,
            "summary": "周报摘要内容",
            "path": "rule",
            "senderRule": {
              "id": "rule0001",
              "action": "inbox",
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
        XCTAssertEqual(decoded.after.action, .inbox)
        XCTAssertEqual(decoded.after.senderRule?.action, .inbox)
        XCTAssertEqual(decoded.after.trace?.steps.count, 1)
        XCTAssertEqual(decoded.durationMs, 1420)
        XCTAssertEqual(ClassifierPathFormatter.displayName(for: "clairic+llm"), "双模型复核")

        // 向后兼容旧版 "digest" 字符串枚举解码
        let legacyAction = try JSONDecoder().decode(MailAction.self, from: Data("\"digest\"".utf8))
        let legacyStored = try JSONDecoder().decode(StoredAction.self, from: Data("\"digest\"".utf8))
        let legacyRuleAction = try JSONDecoder().decode(SenderRuleAction.self, from: Data("\"digest\"".utf8))
        XCTAssertEqual(legacyAction, .inbox)
        XCTAssertEqual(legacyStored, .inbox)
        XCTAssertEqual(legacyRuleAction, .inbox)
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
            "telegramQuiet": false,
            "glanceEnabled": true,
            "glanceWindowHours": 24,
            "glanceMaxMessages": 50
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
            "telegramQuiet": true,
            "glanceEnabled": true,
            "glanceWindowHours": 24,
            "glanceMaxMessages": 50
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
        XCTAssertTrue(decoded.data.glanceEnabled)
        XCTAssertEqual(decoded.data.glanceWindowHours, 24)
        XCTAssertEqual(decoded.data.glanceMaxMessages, 50)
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
        bad.glanceWindowHours = 0
        bad.glanceMaxMessages = 200
        let errs = bad.validationErrors()
        XCTAssertEqual(errs.count, 6)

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
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://glance"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///glance"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digests"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///digest"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest/\(msgId)"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digests/\(msgId)"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest?id=\(msgId)"))),
            .glance
        )
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox:///digest/\(msgId)"))),
            .glance
        )
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://digest/bad!"))))
        XCTAssertEqual(
            MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://"))),
            .home
        )
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "https://example.com/message/\(msgId)"))))
        XCTAssertNil(MailBoxDeepLink.parse(try XCTUnwrap(URL(string: "mailbox://message/bad!"))))
    }

    func testGlanceDTOsBodyDecisionAndV4Storage() throws {
        let countsV2JSON = """
        {
          "focusUnread": 2,
          "inboxUnread": 5,
          "quarantineUnread": 1,
          "snoozedCount": 0,
          "totalUnread": 8
        }
        """
        let countsV2 = try JSONDecoder().decode(MailboxCounts.self, from: Data(countsV2JSON.utf8))
        XCTAssertEqual(countsV2.inboxUnread, 5)

        let legacyCountsJSON = """
        {
          "focusUnread": 1,
          "digestPending": 3,
          "quarantineUnread": 0,
          "snoozedCount": 1,
          "totalUnread": 4
        }
        """
        let legacyCounts = try JSONDecoder().decode(MailboxCounts.self, from: Data(legacyCountsJSON.utf8))
        XCTAssertEqual(legacyCounts.inboxUnread, 3)

        let bodyAutoJSON = """
        {
          "id": "m-body-1",
          "text": "Hello",
          "html": "<p>Hi</p><img src=\\"https://cdn.example.com/logo.png\\">",
          "hasRemoteImages": true,
          "remoteImagesShown": true,
          "remoteImagesDecision": {
            "decision": "show",
            "source": "ai",
            "confidence": 0.93
          },
          "attachments": []
        }
        """
        let decodedBody = try JSONDecoder().decode(V1MessageBodyResponse.self, from: Data(bodyAutoJSON.utf8))
        XCTAssertTrue(decodedBody.remoteImagesShown)
        XCTAssertEqual(decodedBody.remoteImagesDecision?.decision, "show")
        XCTAssertEqual(decodedBody.remoteImagesDecision?.source, "ai")
        XCTAssertEqual(decodedBody.remoteImagesDecision?.confidence, 0.93)

        let legacyBodyJSON = """
        {
          "id": "m-body-legacy",
          "text": "Legacy",
          "html": null,
          "hasRemoteImages": false,
          "attachments": []
        }
        """
        let legacyBody = try JSONDecoder().decode(V1MessageBodyResponse.self, from: Data(legacyBodyJSON.utf8))
        XCTAssertFalse(legacyBody.remoteImagesShown)
        XCTAssertNil(legacyBody.remoteImagesDecision)

        let db = try MailDatabase(path: nil)
        try db.saveBodyCache(BodyCacheEntity(from: decodedBody))
        let cachedBody = try XCTUnwrap(try db.cachedBody(id: "m-body-1"))
        XCTAssertTrue(cachedBody.allowRemoteImages)
        XCTAssertEqual(cachedBody.remoteImagesDecision, "show")
        XCTAssertEqual(cachedBody.remoteImagesDecisionSource, "ai")
        let hydratedBody = cachedBody.toBodyResponse()
        XCTAssertTrue(hydratedBody.remoteImagesShown)
        XCTAssertEqual(hydratedBody.remoteImagesDecision?.source, "ai")

        let glanceJSON = """
        {
          "state": {
            "status": "ready",
            "windowHours": 24,
            "windowMaxMessages": 50,
            "windowStart": "2026-12-11T02:00:00.000Z",
            "windowEnd": "2026-12-12T02:00:00.000Z",
            "sourceCount": 3,
            "focusCount": 1,
            "normalCount": 2,
            "latestMessageAt": "2026-12-12T01:30:00.000Z",
            "triggerReason": "email",
            "triggerMessageId": "11111111-1111-4111-8111-111111111111",
            "report": {
              "overview": "最近 24 小时共 3 封未读，1 项紧急账单需要今日处理。",
              "importantItems": [
                {
                  "id": "imp-1",
                  "title": "Cloudflare 账单扣款失败",
                  "summary": "请于今天 23:59 前更新信用卡。",
                  "urgency": "urgent",
                  "tag": "今天截止",
                  "messageIds": ["11111111-1111-4111-8111-111111111111"],
                  "threadIds": ["thread-1"],
                  "senderSummary": "Cloudflare Billing",
                  "keyInfo": { "amount": "$20.00", "deadline": "今天 23:59" }
                }
              ],
              "normalItems": [
                {
                  "id": "norm-1",
                  "title": "GitHub 周报更新",
                  "summary": "本周仓库动态汇总。",
                  "category": "notification",
                  "messageIds": ["22222222-2222-4222-8222-222222222222"],
                  "senderSummary": "GitHub",
                  "keyInfo": {}
                }
              ],
              "lowPriorityGroups": [
                {
                  "category": "promotion",
                  "label": "促销推广",
                  "count": 1,
                  "summary": "1 封周末优惠通知。",
                  "messageIds": ["33333333-3333-4333-8333-333333333333"]
                }
              ]
            },
            "lastError": null,
            "generation": 4,
            "updatedAt": "2026-12-12T02:00:05.000Z",
            "lastSucceededAt": "2026-12-12T02:00:05.000Z"
          },
          "todos": [
            {
              "id": "todo-1",
              "fingerprint": "update-cf-card",
              "title": "更换 Cloudflare 扣款银行卡",
              "detail": "避免服务暂停",
              "priority": "high",
              "dueAt": "今天 23:59",
              "status": "open",
              "sourceMessageIds": ["11111111-1111-4111-8111-111111111111"],
              "sourceThreadIds": ["thread-1"],
              "firstSeenAt": "2026-12-12T02:00:05.000Z",
              "lastSeenAt": "2026-12-12T02:00:05.000Z",
              "completedAt": null,
              "updatedAt": "2026-12-12T02:00:05.000Z",
              "sources": [
                {
                  "id": "11111111-1111-4111-8111-111111111111",
                  "subject": "Payment failed",
                  "fromAddress": "billing@cloudflare.com",
                  "fromName": "Cloudflare",
                  "receivedAt": "2026-12-12T01:30:00.000Z",
                  "isRead": false,
                  "action": "forward"
                }
              ]
            }
          ],
          "sources": {
            "11111111-1111-4111-8111-111111111111": {
              "id": "11111111-1111-4111-8111-111111111111",
              "subject": "Payment failed",
              "fromAddress": "billing@cloudflare.com",
              "fromName": "Cloudflare",
              "receivedAt": "2026-12-12T01:30:00.000Z",
              "isRead": false,
              "action": "forward"
            }
          },
          "config": {
            "enabled": true,
            "windowHours": 24,
            "maxMessages": 50
          }
        }
        """
        let decodedGlance = try JSONDecoder().decode(V1GlanceResponse.self, from: Data(glanceJSON.utf8))
        XCTAssertEqual(decodedGlance.state.status, .ready)
        XCTAssertEqual(decodedGlance.state.report?.importantItems.first?.urgency, .urgent)
        XCTAssertEqual(decodedGlance.todos.first?.priority, .high)
        XCTAssertEqual(decodedGlance.todos.first?.sources.first?.action, .forward)

        let patchTodoJSON = """
        {
          "todo": {
            "id": "todo-1",
            "fingerprint": "update-cf-card",
            "title": "更换 Cloudflare 扣款银行卡",
            "detail": "避免服务暂停",
            "priority": "high",
            "dueAt": "今天 23:59",
            "status": "done",
            "sourceMessageIds": ["11111111-1111-4111-8111-111111111111"],
            "sourceThreadIds": ["thread-1"],
            "firstSeenAt": "2026-12-12T02:00:05.000Z",
            "lastSeenAt": "2026-12-12T02:00:05.000Z",
            "completedAt": "2026-12-12T03:00:00.000Z",
            "updatedAt": "2026-12-12T03:00:00.000Z",
            "sources": []
          },
          "markedReadCount": 1
        }
        """
        let decodedPatchTodo = try JSONDecoder().decode(V1PatchGlanceTodoResponse.self, from: Data(patchTodoJSON.utf8))
        XCTAssertEqual(decodedPatchTodo.todo.status, .done)
        XCTAssertEqual(decodedPatchTodo.markedReadCount, 1)

        try db.saveGlanceCache(decodedGlance)
        let cachedGlance = try XCTUnwrap(try db.fetchGlanceCache())
        XCTAssertEqual(cachedGlance.todos.count, 1)
        XCTAssertEqual(cachedGlance.state.report?.normalItems.count, 1)

        let inboxDto = makeSummaryDTO(
            id: "inbox-msg-1",
            syncSeq: 1,
            action: .inbox,
            isRead: false
        )
        try db.applySyncBatch(updated: [MessageEntity(from: inboxDto)], deletedIds: [], newSeq: 1)
        let inboxItems = try db.fetchMessages(view: .inbox)
        XCTAssertEqual(inboxItems.map(\.id), ["inbox-msg-1"])
        XCTAssertEqual(try db.fetchLocalCounts().inboxUnread, 1)

        try db.resetAllData()
        XCTAssertNil(try db.fetchGlanceCache())
        XCTAssertTrue(try db.fetchMessages(view: .inbox).isEmpty)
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
        XCTAssertTrue(decodedLegacy.barkQuiet)
        XCTAssertFalse(decodedLegacy.barkAutoCopyOtp)
        XCTAssertTrue(decodedLegacy.glanceEnabled)
        XCTAssertEqual(decodedLegacy.glanceWindowHours, 24)
        XCTAssertEqual(decodedLegacy.glanceMaxMessages, 50)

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
            telegramQuiet: true,
            barkSummaries: true,
            barkQuiet: false,
            barkAutoCopyOtp: true,
            glanceEnabled: false,
            glanceWindowHours: 48,
            glanceMaxMessages: 80
        )
        let roundTripData = try JSONEncoder().encode(fullSettings)
        let roundTrip = try JSONDecoder().decode(ServerSettingsData.self, from: roundTripData)
        XCTAssertTrue(roundTrip.barkSummaries)
        XCTAssertFalse(roundTrip.barkQuiet)
        XCTAssertTrue(roundTrip.barkAutoCopyOtp)
        XCTAssertFalse(roundTrip.glanceEnabled)
        XCTAssertEqual(roundTrip.glanceWindowHours, 48)
        XCTAssertEqual(roundTrip.glanceMaxMessages, 80)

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

    // MARK: - AI Glance Presentation & Strict DTO Tests

    private func makeGlanceSource(
        id: String,
        subject: String = "Source Subject",
        isRead: Bool = false
    ) -> V1GlanceSourcePreviewDTO {
        V1GlanceSourcePreviewDTO(
            id: id,
            subject: subject,
            fromAddress: "sender@example.com",
            fromName: "Sender",
            receivedAt: "2026-12-12T02:00:00.000Z",
            isRead: isRead,
            action: .forward
        )
    }

    private func makeGlanceTodo(
        id: String,
        status: GlanceTodoStatus = .open
    ) -> V1GlanceTodoDTO {
        V1GlanceTodoDTO(
            id: id,
            fingerprint: "fp-\(id)",
            title: "Todo \(id)",
            detail: "",
            priority: .medium,
            dueAt: nil,
            status: status,
            sourceMessageIds: ["m1"],
            sourceThreadIds: ["t1"],
            firstSeenAt: "2026-12-12T02:00:00.000Z",
            lastSeenAt: "2026-12-12T02:00:00.000Z",
            completedAt: nil,
            updatedAt: "2026-12-12T02:00:00.000Z",
            sources: []
        )
    }

    private func makeGlanceState(
        status: GlanceStatus = .ready,
        windowHours: Int = 24,
        sourceCount: Int = 2,
        report: V1GlanceReportDTO? = nil
    ) -> V1GlanceStateDTO {
        V1GlanceStateDTO(
            status: status,
            windowHours: windowHours,
            windowMaxMessages: 50,
            windowStart: "2026-12-11T02:00:00.000Z",
            windowEnd: "2026-12-12T02:00:00.000Z",
            sourceCount: sourceCount,
            focusCount: sourceCount,
            normalCount: 0,
            latestMessageAt: sourceCount > 0 ? "2026-12-12T01:30:00.000Z" : nil,
            triggerReason: .manual,
            triggerMessageId: nil,
            report: report,
            lastError: nil,
            generation: 1,
            updatedAt: "2026-12-12T02:00:00.000Z",
            lastSucceededAt: "2026-12-12T02:00:00.000Z"
        )
    }

    func testGlancePresentationFormattingAndWindowPresets() {
        XCTAssertEqual(GlancePresentation.rangeLabel(hours: 24), "最近 24 小时")
        XCTAssertEqual(GlancePresentation.rangeLabel(hours: 48), "最近 2 天")
        XCTAssertEqual(GlancePresentation.rangeLabel(hours: 72), "最近 3 天")
        XCTAssertEqual(GlancePresentation.rangeLabel(hours: 73), "最近 73 小时")
        XCTAssertEqual(GlancePresentation.rangeLabel(hours: 168), "最近 7 天")

        XCTAssertEqual(GlancePresentation.shortRangeLabel(hours: 24), "24 小时")
        XCTAssertEqual(GlancePresentation.shortRangeLabel(hours: 72), "3 天")
        XCTAssertEqual(GlancePresentation.shortRangeLabel(hours: 12), "12 小时")

        XCTAssertEqual(
            GlancePresentation.windowPresets(effectiveHours: 24, configHours: 24),
            [24, 72, 168]
        )
        XCTAssertEqual(
            GlancePresentation.windowPresets(effectiveHours: 12, configHours: 48),
            [12, 24, 48, 72, 168]
        )
    }

    func testGlanceSummaryBannerAndProjectionVisibility() {
        let emptyReport = V1GlanceReportDTO(
            overview: "   \n ",
            importantItems: [],
            normalItems: [],
            lowPriorityGroups: []
        )
        XCTAssertNil(GlancePresentation.trimmedOverview(for: emptyReport))
        XCTAssertFalse(
            GlancePresentation.shouldShowSummaryBanner(
                state: makeGlanceState(sourceCount: 3, report: emptyReport)
            )
        )

        // 动态投影在邮件状态变更后会清空过时 overview，但仍保留分组计数入口
        let projectedReport = V1GlanceReportDTO(
            overview: "",
            importantItems: [],
            normalItems: [],
            lowPriorityGroups: [
                V1GlanceLowPriorityGroupDTO(
                    category: .newsletter,
                    label: "周刊",
                    count: 2,
                    summary: "2 封周刊",
                    messageIds: ["m1", "m2", "m1"]
                ),
                V1GlanceLowPriorityGroupDTO(
                    category: .newsletter,
                    label: "订阅",
                    count: 1,
                    summary: "1 封订阅",
                    messageIds: ["m3"]
                ),
            ]
        )
        XCTAssertNotEqual(projectedReport.lowPriorityGroups[0].id, projectedReport.lowPriorityGroups[1].id)
        XCTAssertTrue(
            GlancePresentation.shouldShowSummaryBanner(
                state: makeGlanceState(sourceCount: 2, report: projectedReport)
            )
        )
        XCTAssertFalse(
            GlancePresentation.shouldShowSummaryBanner(
                state: makeGlanceState(sourceCount: 0, report: projectedReport)
            )
        )

        let counts = GlancePresentation.summaryCounts(for: projectedReport)
        XCTAssertEqual(counts.low, 3)
        XCTAssertTrue(counts.hasAnyPill)

        let sources: [String: V1GlanceSourcePreviewDTO] = [
            "m1": makeGlanceSource(id: "m1", isRead: true),
            "m2": makeGlanceSource(id: "m2", isRead: false),
        ]
        XCTAssertEqual(
            GlancePresentation.lowPriorityMessageIds(report: projectedReport, sources: sources),
            ["m1", "m2"]
        )
        XCTAssertTrue(GlancePresentation.hasUnread(["m1", "m2"], sources: sources))
        XCTAssertFalse(GlancePresentation.hasUnread(["m1", "missing"], sources: sources))
    }

    func testGlanceMiniBarModes() {
        let enabledConfig = V1GlanceConfigDTO(enabled: true, windowHours: 24, maxMessages: 50)
        let disabledConfig = V1GlanceConfigDTO(enabled: false, windowHours: 24, maxMessages: 50)

        let importantReport = V1GlanceReportDTO(
            overview: "今日有 1 封账单需处理",
            importantItems: [
                V1GlanceImportantItemDTO(
                    id: "imp-1",
                    title: "账单",
                    summary: "请尽快核对",
                    urgency: .urgent,
                    tag: "紧急",
                    messageIds: ["m1"],
                    threadIds: ["t1"],
                    senderSummary: "Billing",
                    keyInfo: .empty
                ),
            ],
            normalItems: [],
            lowPriorityGroups: []
        )

        let runningRes = V1GlanceResponse(
            state: makeGlanceState(status: .running, sourceCount: 0, report: nil),
            todos: [],
            sources: [:],
            config: enabledConfig
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: runningRes, isRefreshing: false, fallbackUnreadCount: 0),
            .running
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: nil, isRefreshing: true, fallbackUnreadCount: 0),
            .running
        )

        let highlightsRes = V1GlanceResponse(
            state: makeGlanceState(status: .ready, sourceCount: 3, report: importantReport),
            todos: [makeGlanceTodo(id: "t1", status: .open), makeGlanceTodo(id: "t2", status: .done)],
            sources: ["m1": makeGlanceSource(id: "m1")],
            config: enabledConfig
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: highlightsRes, isRefreshing: false, fallbackUnreadCount: 3),
            .highlights(importantCount: 1, openTodosCount: 1, overview: "今日有 1 封账单需处理")
        )

        let unreadOnlyRes = V1GlanceResponse(
            state: makeGlanceState(status: .ready, windowHours: 72, sourceCount: 4, report: nil),
            todos: [],
            sources: [:],
            config: enabledConfig
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: unreadOnlyRes, isRefreshing: false, fallbackUnreadCount: 4),
            .unreadSummary(rangeLabel: "最近 3 天", sourceCount: 4, overview: nil)
        )

        let idleWithUnreadRes = V1GlanceResponse(
            state: makeGlanceState(status: .idle, sourceCount: 0, report: nil),
            todos: [],
            sources: [:],
            config: enabledConfig
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: idleWithUnreadRes, isRefreshing: false, fallbackUnreadCount: 5),
            .readyToRun(unreadCount: 5)
        )

        let disabledEmptyRes = V1GlanceResponse(
            state: makeGlanceState(status: .ready, sourceCount: 0, report: nil),
            todos: [],
            sources: [:],
            config: disabledConfig
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: disabledEmptyRes, isRefreshing: false, fallbackUnreadCount: 2),
            .hidden
        )

        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: nil, isRefreshing: false, fallbackUnreadCount: 2),
            .readyToRun(unreadCount: 2)
        )
        XCTAssertEqual(
            GlancePresentation.miniBarMode(response: nil, isRefreshing: false, fallbackUnreadCount: 0),
            .hidden
        )
    }

    func testGlanceStrictRequestEncodingAndLaunchDestinationPersistence() throws {
        // 严格匹配后端 z.strictObject，nil 字段不输出 null 键
        let emptyRefreshData = try JSONEncoder().encode(V1GlanceRefreshRequest(windowHours: nil))
        let emptyRefreshObj = try XCTUnwrap(JSONSerialization.jsonObject(with: emptyRefreshData) as? [String: Any])
        XCTAssertTrue(emptyRefreshObj.isEmpty)

        let customRefreshData = try JSONEncoder().encode(V1GlanceRefreshRequest(windowHours: 72))
        let customRefreshObj = try XCTUnwrap(JSONSerialization.jsonObject(with: customRefreshData) as? [String: Any])
        XCTAssertEqual(customRefreshObj["windowHours"] as? Int, 72)

        let patchWithoutMarkRead = try JSONEncoder().encode(
            V1PatchGlanceTodoRequest(status: .done, markMessagesRead: nil)
        )
        let patchObj = try XCTUnwrap(JSONSerialization.jsonObject(with: patchWithoutMarkRead) as? [String: Any])
        XCTAssertEqual(patchObj["status"] as? String, "done")
        XCTAssertNil(patchObj["markMessagesRead"])

        // 优先级显示文案对齐 Web 端
        XCTAssertEqual(GlanceTodoPriority.high.displayName, "紧急")
        XCTAssertEqual(GlanceTodoPriority.medium.displayName, "普通")

        // LaunchDestination 持久化与 aiGlance 能力回退
        let suiteName = "moe.cong.mailbox.tests.launch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SessionManager.loadLaunchDestination(defaults: defaults), .glance)
        SessionManager.saveLaunchDestination(.focus, defaults: defaults)
        XCTAssertEqual(SessionManager.loadLaunchDestination(defaults: defaults), .focus)
        SessionManager.saveLaunchDestination(.mailboxes, defaults: defaults)
        XCTAssertEqual(SessionManager.loadLaunchDestination(defaults: defaults), .mailboxes)
        defaults.set("invalid_dest", forKey: SessionManager.launchDestinationDefaultsKey)
        XCTAssertEqual(SessionManager.loadLaunchDestination(defaults: defaults), .glance)

        XCTAssertEqual(
            GlancePresentation.effectiveLaunchDestination(preference: .glance, aiGlanceCapEnabled: false),
            .focus
        )
        XCTAssertEqual(
            GlancePresentation.effectiveLaunchDestination(preference: .glance, aiGlanceCapEnabled: true),
            .glance
        )
        XCTAssertEqual(
            GlancePresentation.effectiveLaunchDestination(preference: .mailboxes, aiGlanceCapEnabled: false),
            .mailboxes
        )
    }

    func testKeyInfoAmountSymbolMapping() {
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "HKD 2,000.00"), "dollarsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "$19.99"), "dollarsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "USD 100"), "dollarsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "NT$ 500"), "dollarsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "¥128.00"), "yensign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "￥99.00"), "yensign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "CNY 50"), "yensign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "RMB 120"), "yensign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "JPY 3000"), "yensign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "€45.00"), "eurosign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "EUR 25"), "eurosign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "£12.50"), "sterlingsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "GBP 10"), "sterlingsign.circle")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "CHF 100"), "banknote")
        XCTAssertEqual(KeyInfo.amountSymbolName(for: "100 积分"), "banknote")
    }

    func testGlanceLocalProjectionAndDatabaseBatchFetch() throws {
        let db = try MailDatabase(path: nil)
        XCTAssertTrue(try db.fetchMessages(ids: []).isEmpty)

        let now = try XCTUnwrap(DateFormatting.parseISO8601("2026-12-15T12:00:00.000Z"))
        let futureSnooze = "2026-12-15T20:00:00.000Z"

        var m1 = MessageEntity(from: makeSummaryDTO(id: "m1", syncSeq: 1, action: .forward, isRead: false))
        var m2 = MessageEntity(from: makeSummaryDTO(id: "m2", syncSeq: 2, action: .forward, isRead: false))
        var m3 = MessageEntity(from: makeSummaryDTO(id: "m3", syncSeq: 3, action: .inbox, isRead: false))
        var m4 = MessageEntity(from: makeSummaryDTO(id: "m4", syncSeq: 4, action: .inbox, isRead: false))
        try db.applySyncBatch(updated: [m1, m2, m3, m4], deletedIds: [], newSeq: 4)

        let fetched = try db.fetchMessages(ids: ["m1", "m2", "m1", "missing"])
        XCTAssertEqual(Set(fetched.keys), ["m1", "m2"])

        let sources: [String: V1GlanceSourcePreviewDTO] = [
            "m1": makeGlanceSource(id: "m1", isRead: false),
            "m2": makeGlanceSource(id: "m2", isRead: false),
            "m3": makeGlanceSource(id: "m3", isRead: false),
            "m4": makeGlanceSource(id: "m4", isRead: false),
        ]

        let report = V1GlanceReportDTO(
            overview: "原始 4 封未读汇总",
            importantItems: [
                V1GlanceImportantItemDTO(
                    id: "imp-1",
                    title: "确认 Mox 入账",
                    summary: "请核对 HKD 2,000.00",
                    urgency: .urgent,
                    tag: "入账确认",
                    messageIds: ["m1"],
                    threadIds: ["t1"],
                    senderSummary: "Mox",
                    keyInfo: .empty
                ),
            ],
            normalItems: [
                V1GlanceNormalItemDTO(
                    id: "norm-1",
                    title: "GitHub 通知",
                    summary: "两条构建记录",
                    category: .notification,
                    messageIds: ["m2", "m3"],
                    senderSummary: "GitHub",
                    keyInfo: .empty
                ),
            ],
            lowPriorityGroups: [
                V1GlanceLowPriorityGroupDTO(
                    category: .newsletter,
                    label: "周刊",
                    count: 1,
                    summary: "1 封技术周刊",
                    messageIds: ["m4"]
                ),
            ]
        )

        let todo = V1GlanceTodoDTO(
            id: "todo-1",
            fingerprint: "fp-mox",
            title: "核实 Mox 入账",
            detail: "",
            priority: .high,
            dueAt: nil,
            status: .open,
            sourceMessageIds: ["m1"],
            sourceThreadIds: ["t1"],
            firstSeenAt: "2026-12-15T10:00:00.000Z",
            lastSeenAt: "2026-12-15T10:00:00.000Z",
            completedAt: nil,
            updatedAt: "2026-12-15T10:00:00.000Z",
            sources: [sources["m1"]!]
        )

        let rawResponse = V1GlanceResponse(
            state: V1GlanceStateDTO(
                status: .ready,
                windowHours: 24,
                windowMaxMessages: 50,
                windowStart: "2026-12-14T12:00:00.000Z",
                windowEnd: "2026-12-15T12:00:00.000Z",
                sourceCount: 4,
                focusCount: 2,
                normalCount: 2,
                latestMessageAt: "2026-12-15T10:00:00.000Z",
                triggerReason: .manual,
                triggerMessageId: nil,
                report: report,
                lastError: nil,
                generation: 1,
                updatedAt: "2026-12-15T10:00:00.000Z",
                lastSucceededAt: "2026-12-15T10:00:00.000Z"
            ),
            todos: [todo],
            sources: sources,
            config: V1GlanceConfigDTO(enabled: true, windowHours: 24, maxMessages: 50)
        )

        // 1. 全部未读：保留原始 overview 与分组
        let unpruned = GlancePresentation.project(
            rawResponse,
            localMessages: try db.fetchMessages(ids: ["m1", "m2", "m3", "m4"]),
            now: now
        )
        XCTAssertEqual(unpruned.state.report?.overview, "原始 4 封未读汇总")
        XCTAssertEqual(unpruned.state.sourceCount, 4)

        // 2. m1 本地标为已读：需要跟进移除，overview 置空，sourceCount 减 1，待办保留但来源反映已读
        m1.isRead = true
        try db.upsertMessage(m1)
        let afterReadM1 = GlancePresentation.project(
            rawResponse,
            localMessages: try db.fetchMessages(ids: ["m1", "m2", "m3", "m4"]),
            now: now
        )
        XCTAssertEqual(afterReadM1.state.report?.overview, "")
        XCTAssertTrue(afterReadM1.state.report?.importantItems.isEmpty ?? false)
        XCTAssertEqual(afterReadM1.state.sourceCount, 3)
        XCTAssertEqual(afterReadM1.todos.first?.status, .open)
        XCTAssertEqual(afterReadM1.todos.first?.sources.first?.isRead, true)

        // 3. 多封条目中 m2 归档、m3 设为未来稍后提醒：先保留 1 封，两者都处理后整条移除
        m2.archivedAt = "2026-12-15T11:30:00.000Z"
        try db.upsertMessage(m2)
        let afterArchiveM2 = GlancePresentation.project(
            rawResponse,
            localMessages: try db.fetchMessages(ids: ["m1", "m2", "m3", "m4"]),
            now: now
        )
        XCTAssertEqual(afterArchiveM2.state.report?.normalItems.first?.messageIds, ["m3"])
        XCTAssertEqual(afterArchiveM2.state.sourceCount, 2)

        m3.snoozedUntil = futureSnooze
        try db.upsertMessage(m3)
        let afterSnoozeM3 = GlancePresentation.project(
            rawResponse,
            localMessages: try db.fetchMessages(ids: ["m1", "m2", "m3", "m4"]),
            now: now
        )
        XCTAssertTrue(afterSnoozeM3.state.report?.normalItems.isEmpty ?? false)
        XCTAssertEqual(afterSnoozeM3.state.sourceCount, 1)

        // 4. m4 本地删除：全部处理完毕，sourceCount 归零，3 个分组全空，未完成待办仍保留
        let afterDeleteAll = GlancePresentation.project(
            rawResponse,
            localMessages: try db.fetchMessages(ids: ["m1", "m2", "m3", "m4"]),
            deletedIds: ["m4"],
            now: now
        )
        XCTAssertEqual(afterDeleteAll.state.sourceCount, 0)
        XCTAssertTrue(afterDeleteAll.state.report?.importantItems.isEmpty ?? false)
        XCTAssertTrue(afterDeleteAll.state.report?.normalItems.isEmpty ?? false)
        XCTAssertTrue(afterDeleteAll.state.report?.lowPriorityGroups.isEmpty ?? false)
        XCTAssertEqual(afterDeleteAll.todos.count, 1)
    }
}
