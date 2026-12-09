import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

final class BackgroundSyncManager: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let taskIdentifier = "moe.cong.mailbox.refresh"
    static let otpCategoryIdentifier = "MAILBOX_OTP_CATEGORY"
    static let messageCategoryIdentifier = "MAILBOX_MESSAGE_CATEGORY"
    static let copyOTPActionIdentifier = "MAILBOX_COPY_OTP"
    static let markReadActionIdentifier = "MAILBOX_MARK_READ"
    static let archiveActionIdentifier = "MAILBOX_ARCHIVE"

    private weak var syncEngine: SyncEngine?
    var onOpenMessage: (@MainActor (String) -> Void)?

    func attach(syncEngine: SyncEngine) {
        self.syncEngine = syncEngine
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let copyAction = UNNotificationAction(
            identifier: Self.copyOTPActionIdentifier,
            title: "复制验证码",
            options: []
        )
        let markReadAction = UNNotificationAction(
            identifier: Self.markReadActionIdentifier,
            title: "标为已读",
            options: []
        )
        let archiveAction = UNNotificationAction(
            identifier: Self.archiveActionIdentifier,
            title: "归档",
            options: [.destructive]
        )

        let otpCategory = UNNotificationCategory(
            identifier: Self.otpCategoryIdentifier,
            actions: [copyAction, markReadAction, archiveAction],
            intentIdentifiers: [],
            options: []
        )
        let messageCategory = UNNotificationCategory(
            identifier: Self.messageCategoryIdentifier,
            actions: [markReadAction, archiveAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([otpCategory, messageCategory])
    }

    func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskIdentifier, using: nil) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleAppRefresh(task: refreshTask)
        }
    }

    func scheduleNextRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func requestNotificationPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        scheduleNextRefresh()
        let opTask = Task { @MainActor [weak self] in
            guard let self, let engine = self.syncEngine else {
                task.setTaskCompleted(success: false)
                return
            }
            let arrived = await engine.syncNow(notifyNewImportant: engine.session.notifyImportantInBackground)
            if engine.session.notifyImportantInBackground {
                for msg in arrived.prefix(3) {
                    await self.postLocalNotification(for: msg)
                }
            }
            try? await UNUserNotificationCenter.current().setBadgeCount(engine.counts.focusUnread)
            task.setTaskCompleted(success: engine.lastError == nil)
        }

        task.expirationHandler = {
            opTask.cancel()
        }
    }

    func postLocalNotification(for msg: MessageEntity) async {
        let content = UNMutableNotificationContent()
        if let otp = msg.verificationCode, !otp.isEmpty {
            content.title = "验证码 \(otp) · \(msg.senderDisplayName)"
            content.categoryIdentifier = Self.otpCategoryIdentifier
            content.userInfo = ["otp": otp, "messageId": msg.id]
        } else {
            content.title = msg.senderDisplayName
            content.categoryIdentifier = Self.messageCategoryIdentifier
            content.userInfo = ["messageId": msg.id]
        }
        content.subtitle = msg.subject
        content.body = msg.previewText
        content.sound = .default

        let req = UNNotificationRequest(identifier: "msg-\(msg.id)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionId = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        let otp = userInfo["otp"] as? String
        let messageId = userInfo["messageId"] as? String

        Task { @MainActor [weak self] in
            defer { completionHandler() }

            if actionId == Self.copyOTPActionIdentifier, let otp {
                UIPasteboard.general.string = otp
                return
            }

            guard let self, let messageId, !messageId.isEmpty else { return }

            switch actionId {
            case Self.markReadActionIdentifier:
                if let engine = self.syncEngine,
                   let msg = try? engine.database.fetchMessage(id: messageId) {
                    await engine.markReadIfNeeded(msg)
                    try? await UNUserNotificationCenter.current().setBadgeCount(engine.counts.focusUnread)
                }
            case Self.archiveActionIdentifier:
                if let engine = self.syncEngine,
                   let msg = try? engine.database.fetchMessage(id: messageId),
                   msg.archivedAt == nil {
                    try? await engine.toggleArchive(msg)
                    try? await UNUserNotificationCenter.current().setBadgeCount(engine.counts.focusUnread)
                }
            case UNNotificationDefaultActionIdentifier:
                self.onOpenMessage?(messageId)
            default:
                break
            }
        }
    }
}
