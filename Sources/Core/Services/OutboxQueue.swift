import Foundation
import Observation

struct PendingSendPayload: Identifiable, Sendable {
    let id: String
    let idempotencyKey: String
    let draftId: String?
    let request: V1SendMailRequest
    let createdAt: Date
    let fireAt: Date
}

@MainActor
@Observable
final class OutboxQueue {
    private(set) var pending: PendingSendPayload?
    private(set) var remainingSeconds: Int = 0
    private(set) var isSendingNow: Bool = false

    private var timerTask: Task<Void, Never>?

    var onSent: ((V1MessageDetailDTO) -> Void)?
    var onFailed: ((PendingSendPayload, Error) -> Void)?
    var onUndone: ((PendingSendPayload) -> Void)?

    func scheduleSend(
        request: V1SendMailRequest,
        draftId: String?,
        delaySeconds: Int,
        client: CloudflareMailClient
    ) {
        // 如果之前有一封正在倒计时，立即发送上一封
        if let existing = pending {
            flushImmediately(existing, client: client)
        }

        let now = Date()
        let payload = PendingSendPayload(
            id: UUID().uuidString,
            idempotencyKey: UUID().uuidString.lowercased(),
            draftId: draftId,
            request: request,
            createdAt: now,
            fireAt: now.addingTimeInterval(TimeInterval(max(0, delaySeconds)))
        )

        if delaySeconds <= 0 {
            flushImmediately(payload, client: client)
            return
        }

        pending = payload
        remainingSeconds = delaySeconds

        timerTask?.cancel()
        timerTask = Task { [weak self] in
            guard let self else { return }
            for tick in stride(from: delaySeconds, through: 1, by: -1) {
                if Task.isCancelled { return }
                self.remainingSeconds = tick
                try? await Task.sleep(for: .seconds(1))
            }
            if Task.isCancelled { return }
            self.flushImmediately(payload, client: client)
        }
    }

    func undoPending() {
        guard let current = pending else { return }
        timerTask?.cancel()
        timerTask = nil
        pending = nil
        remainingSeconds = 0
        onUndone?(current)
    }

    func sendPendingNow(client: CloudflareMailClient) {
        guard let current = pending else { return }
        timerTask?.cancel()
        timerTask = nil
        flushImmediately(current, client: client)
    }

    private func flushImmediately(_ payload: PendingSendPayload, client: CloudflareMailClient) {
        pending = nil
        remainingSeconds = 0
        isSendingNow = true

        Task { [weak self] in
            guard let self else { return }
            defer { self.isSendingNow = false }
            do {
                let res: V1SendMailResponse
                if let draftId = payload.draftId {
                    res = try await client.sendDraft(id: draftId, idempotencyKey: payload.idempotencyKey)
                } else {
                    res = try await client.sendMail(payload.request, idempotencyKey: payload.idempotencyKey)
                }
                self.onSent?(res.message)
            } catch {
                self.onFailed?(payload, error)
            }
        }
    }
}
