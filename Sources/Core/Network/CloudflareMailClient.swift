import Foundation

final class CloudflareMailClient: @unchecked Sendable {
    private let session: URLSession
    private let signer: MailSigV1Signer
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private let lock = NSLock()
    private var baseURL: URL?
    private var rawToken: String?

    init(signer: MailSigV1Signer, session: URLSession = .shared) {
        self.signer = signer
        self.session = session
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
    }

    func configure(baseURLString: String, token: String) throws {
        let normalized = Self.normalizeBaseURL(baseURLString)
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else {
            throw MailAPIError.invalidURL(baseURLString)
        }
        lock.withLock {
            self.baseURL = url
            self.rawToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func clearConfiguration() {
        lock.withLock {
            self.baseURL = nil
            self.rawToken = nil
        }
    }

    static func normalizeBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !trimmed.contains("://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix("/api/v1") {
            trimmed = String(trimmed.dropLast("/api/v1".count))
        }
        if trimmed.hasSuffix("/dashboard") {
            trimmed = String(trimmed.dropLast("/dashboard".count))
        }
        return trimmed
    }

    // MARK: - Core Request Engine

    private func currentCredentials() throws -> (URL, String) {
        try lock.withLock {
            guard let baseURL, let rawToken, !rawToken.isEmpty else {
                throw MailAPIError.notConfigured
            }
            return (baseURL, rawToken)
        }
    }

    private func buildURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let (baseURL, _) = try currentCredentials()
        let fullPath = "/api/v1" + (path.hasPrefix("/") ? path : "/\(path)")
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw MailAPIError.invalidURL(baseURL.absoluteString)
        }
        let basePath = components.path == "/" ? "" : components.path
        components.path = basePath + fullPath
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let finalURL = components.url else {
            throw MailAPIError.invalidURL(fullPath)
        }
        return finalURL
    }

    private func sendRaw(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data = Data(),
        contentType: String? = nil,
        extraHeaders: [String: String] = [:],
        timeoutInterval: TimeInterval = 30,
        allowClockSkewRetry: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        let (_, token) = try currentCredentials()
        let url = try buildURL(path: path, queryItems: queryItems)

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeoutInterval
        if !body.isEmpty {
            req.httpBody = body
        }
        if let contentType {
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }

        try signer.sign(request: &req, body: body, rawToken: token)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw MailAPIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw MailAPIError.network("非 HTTP 响应")
        }

        if (200..<300).contains(http.statusCode) {
            return (data, http)
        }

        let requestId = http.value(forHTTPHeaderField: "X-Request-Id")
        let apiErr = parseServerError(status: http.statusCode, data: data, requestId: requestId)

        if allowClockSkewRetry, let serverTime = apiErr.clockSkewServerTime {
            signer.updateClockOffset(serverUnixSeconds: serverTime)
            return try await sendRaw(
                method: method,
                path: path,
                queryItems: queryItems,
                body: body,
                contentType: contentType,
                extraHeaders: extraHeaders,
                timeoutInterval: timeoutInterval,
                allowClockSkewRetry: false
            )
        }

        throw apiErr
    }

    private func parseServerError(status: Int, data: Data, requestId: String?) -> MailAPIError {
        if let envelope = try? decoder.decode(V1ErrorEnvelope.self, from: data) {
            let serverTime = envelope.error.details?.metadata?["server_time"].flatMap(Int64.init)
            return .server(
                status: status,
                code: envelope.error.code,
                message: envelope.error.message,
                reason: envelope.error.details?.reason,
                serverTime: serverTime,
                requestId: requestId
            )
        }
        // Policy / Dashboard 委托接口可能返回 { "error": "...", "issues": [...] }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = obj["error"] as? String {
            var formatted = msg
            if let issues = obj["issues"] as? [[String: Any]], !issues.isEmpty {
                let details = issues.prefix(3).compactMap { item -> String? in
                    guard let issueMsg = item["message"] as? String, !issueMsg.isEmpty else { return nil }
                    let path = (item["path"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    if let path {
                        return "\(path): \(issueMsg)"
                    }
                    return issueMsg
                }
                if !details.isEmpty {
                    formatted += "（" + details.joined(separator: "；") + "）"
                }
            }
            return .server(
                status: status,
                code: "HTTP_\(status)",
                message: formatted,
                reason: nil,
                serverTime: nil,
                requestId: requestId
            )
        }
        return .server(
            status: status,
            code: "HTTP_\(status)",
            message: "服务端返回错误状态 \(status)",
            reason: nil,
            serverTime: nil,
            requestId: requestId
        )
    }

    private func requestJSON<R: Decodable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        extraHeaders: [String: String] = [:],
        timeoutInterval: TimeInterval = 30
    ) async throws -> R {
        let (data, _) = try await sendRaw(
            method: method,
            path: path,
            queryItems: queryItems,
            extraHeaders: extraHeaders,
            timeoutInterval: timeoutInterval
        )
        do {
            return try decoder.decode(R.self, from: data)
        } catch {
            throw MailAPIError.decoding("\(path): \(error.localizedDescription)")
        }
    }

    private func requestJSON<B: Encodable, R: Decodable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: B,
        extraHeaders: [String: String] = [:],
        timeoutInterval: TimeInterval = 30
    ) async throws -> R {
        let payload = try encoder.encode(body)
        let (data, _) = try await sendRaw(
            method: method,
            path: path,
            queryItems: queryItems,
            body: payload,
            contentType: "application/json; charset=utf-8",
            extraHeaders: extraHeaders,
            timeoutInterval: timeoutInterval
        )
        do {
            return try decoder.decode(R.self, from: data)
        } catch {
            throw MailAPIError.decoding("\(path): \(error.localizedDescription)")
        }
    }

    // MARK: - Account & Capabilities

    func fetchMe() async throws -> V1MeResponse {
        try await requestJSON(method: "GET", path: "/me")
    }

    func fetchCapabilities() async throws -> V1CapabilitiesResponse {
        try await requestJSON(method: "GET", path: "/capabilities")
    }

    func fetchIdentities() async throws -> V1IdentitiesResponse {
        try await requestJSON(method: "GET", path: "/identities")
    }

    func fetchCounts() async throws -> MailboxCounts {
        try await requestJSON(method: "GET", path: "/counts")
    }

    func logout() async throws -> V1LogoutResponse {
        try await requestJSON(method: "POST", path: "/auth/logout")
    }

    // MARK: - Sync & Messages

    func syncMessages(afterSeq: Int, cursor: String? = nil, limit: Int = 100) async throws -> V1SyncResponse {
        var items = [
            URLQueryItem(name: "afterSeq", value: String(afterSeq)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if let cursor, !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await requestJSON(method: "GET", path: "/messages/sync", queryItems: items)
    }

    func fetchMessageDetail(id: String) async throws -> V1MessageDetailDTO {
        try await requestJSON(method: "GET", path: "/messages/\(id)")
    }

    func fetchMessageBody(id: String, remoteImages: RemoteImagesMode = .auto) async throws -> V1MessageBodyResponse {
        let items = [URLQueryItem(name: "remoteImages", value: remoteImages.rawValue)]
        return try await requestJSON(method: "GET", path: "/messages/\(id)/body", queryItems: items)
    }

    func downloadRawEml(id: String) async throws -> Data {
        let (data, _) = try await sendRaw(method: "GET", path: "/messages/\(id)/raw")
        return data
    }

    func downloadAttachment(messageId: String, attachmentId: String) async throws -> Data {
        let encodedAtt = attachmentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? attachmentId
        let (data, _) = try await sendRaw(method: "GET", path: "/messages/\(messageId)/attachments/\(encodedAtt)")
        return data
    }

    func fetchThread(threadId: String) async throws -> V1ThreadResponse {
        let encoded = threadId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? threadId
        return try await requestJSON(method: "GET", path: "/threads/\(encoded)")
    }

    func patchMessage(id: String, patch: V1PatchMessageRequest) async throws -> V1MessageDetailDTO {
        try await requestJSON(method: "PATCH", path: "/messages/\(id)", body: patch)
    }

    func batchMessages(ids: [String], op: BatchOp) async throws -> V1BatchResponse {
        try await requestJSON(method: "POST", path: "/messages/batch", body: V1BatchRequest(ids: ids, op: op))
    }

    func deleteMessage(id: String) async throws -> V1DeleteResponse {
        try await requestJSON(method: "DELETE", path: "/messages/\(id)")
    }

    func submitFeedback(
        messageId: String,
        action: MailAction,
        ruleMatch: String? = nil,
        ruleNote: String? = nil
    ) async throws -> V1FeedbackResponse {
        let createRule = ruleMatch.map { V1FeedbackRequest.CreateSenderRule(match: $0, note: ruleNote) }
        return try await requestJSON(
            method: "POST",
            path: "/messages/\(messageId)/feedback",
            body: V1FeedbackRequest(action: action, createSenderRule: createRule)
        )
    }

    // MARK: - AI Glance

    func fetchGlance() async throws -> V1GlanceResponse {
        try await requestJSON(method: "GET", path: "/glance")
    }

    func refreshGlance(windowHours: Int? = nil) async throws -> V1GlanceResponse {
        try await requestJSON(
            method: "POST",
            path: "/glance/refresh",
            body: V1GlanceRefreshRequest(windowHours: windowHours),
            timeoutInterval: 65
        )
    }

    func patchGlanceTodo(
        id: String,
        status: GlanceTodoStatus,
        markMessagesRead: Bool = false
    ) async throws -> V1PatchGlanceTodoResponse {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await requestJSON(
            method: "PATCH",
            path: "/glance/todos/\(encoded)",
            body: V1PatchGlanceTodoRequest(
                status: status,
                markMessagesRead: markMessagesRead ? true : nil
            )
        )
    }

    // MARK: - AI Assistant

    func generateAiDraft(
        messageId: String,
        instruction: String,
        tone: AiTone? = nil,
        language: String? = nil,
        saveAsDraft: Bool = false
    ) async throws -> V1AiDraftResponse {
        try await requestJSON(
            method: "POST",
            path: "/messages/\(messageId)/ai-draft",
            body: V1AiDraftRequest(
                instruction: instruction,
                tone: tone,
                language: language,
                saveAsDraft: saveAsDraft
            )
        )
    }

    func polishDraft(
        draftId: String,
        instruction: String,
        tone: AiTone? = nil,
        language: String? = nil,
        applyToDraft: Bool = false
    ) async throws -> V1AiPolishResponse {
        try await requestJSON(
            method: "POST",
            path: "/drafts/\(draftId)/ai-polish",
            body: V1AiPolishRequest(
                instruction: instruction,
                tone: tone,
                language: language,
                applyToDraft: applyToDraft
            )
        )
    }

    // MARK: - Drafts, Attachments & Outbound

    func listDrafts() async throws -> [DraftDTO] {
        let res: V1DraftListResponse = try await requestJSON(method: "GET", path: "/drafts")
        return res.items
    }

    func createDraft(_ input: V1CreateDraftRequest) async throws -> DraftDTO {
        try await requestJSON(method: "POST", path: "/drafts", body: input)
    }

    func updateDraft(id: String, input: V1UpdateDraftRequest) async throws -> DraftDTO {
        try await requestJSON(method: "PATCH", path: "/drafts/\(id)", body: input)
    }

    func deleteDraft(id: String) async throws {
        struct DeleteRes: Decodable { let deleted: Bool }
        let _: DeleteRes = try await requestJSON(method: "DELETE", path: "/drafts/\(id)")
    }

    func uploadAttachment(data: Data, filename: String, mimeType: String) async throws -> DraftAttachmentDTO {
        let encodedName = filename.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "attachment"
        let (resData, _) = try await sendRaw(
            method: "POST",
            path: "/attachments",
            body: data,
            contentType: mimeType,
            extraHeaders: ["X-Filename": encodedName]
        )
        do {
            return try decoder.decode(DraftAttachmentDTO.self, from: resData)
        } catch {
            throw MailAPIError.decoding("/attachments: \(error.localizedDescription)")
        }
    }

    func sendMail(_ input: V1SendMailRequest, idempotencyKey: String) async throws -> V1SendMailResponse {
        try await requestJSON(
            method: "POST",
            path: "/messages/send",
            body: input,
            extraHeaders: ["Idempotency-Key": idempotencyKey]
        )
    }

    func sendDraft(id: String, idempotencyKey: String) async throws -> V1SendMailResponse {
        try await requestJSON(
            method: "POST",
            path: "/drafts/\(id)/send",
            extraHeaders: ["Idempotency-Key": idempotencyKey]
        )
    }

    // MARK: - Policy / Rules & Settings

    func fetchRules() async throws -> RulesResponse {
        try await requestJSON(method: "GET", path: "/rules")
    }

    func saveRules(baseUpdatedAt: String?, data: RulesData) async throws -> SavePolicyResponse {
        try await requestJSON(
            method: "PUT",
            path: "/rules",
            body: SavePolicyRequest(baseUpdatedAt: baseUpdatedAt, data: data)
        )
    }

    func testRules(messageId: String, rules: RulesData) async throws -> RuleTestResponse {
        try await requestJSON(
            method: "POST",
            path: "/rules/test",
            body: RuleTestRequest(messageId: messageId, rules: rules),
            timeoutInterval: 60
        )
    }

    func fetchSettings() async throws -> ServerSettingsResponse {
        try await requestJSON(method: "GET", path: "/settings")
    }

    func saveSettings(baseUpdatedAt: String?, data: ServerSettingsData) async throws -> SavePolicyResponse {
        try await requestJSON(
            method: "PUT",
            path: "/settings",
            body: SavePolicyRequest(baseUpdatedAt: baseUpdatedAt, data: data)
        )
    }

    func fetchBarkStatus() async throws -> BarkStatusResponse {
        try await requestJSON(method: "GET", path: "/bark")
    }

    func sendBarkTest(kind: String = "summary", messageId: String? = nil) async throws -> BarkTestResponse {
        try await requestJSON(
            method: "POST",
            path: "/bark/test",
            body: BarkTestRequest(kind: kind, messageId: messageId)
        )
    }
}
