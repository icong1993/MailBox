#if DEBUG
import Foundation

enum ScreenshotScreen: String, CaseIterable {
    case pairing
    case mailboxes
    case glance
    case list
    case detail
}

struct ScreenshotLaunchConfig {
    let screen: ScreenshotScreen

    static var current: ScreenshotLaunchConfig? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-UITEST_SCREENSHOT_MODE") else {
            return nil
        }
        if let idx = args.firstIndex(of: "-UITEST_SCREEN"), idx + 1 < args.count {
            let raw = args[idx + 1].lowercased()
            if let screen = ScreenshotScreen(rawValue: raw) {
                return ScreenshotLaunchConfig(screen: screen)
            }
        }
        return ScreenshotLaunchConfig(screen: .list)
    }
}

enum ScreenshotFixture {
    @discardableResult
    static func seed(database: MailDatabase, now: Date = Date()) -> MessageEntity {
        let ts1 = DateFormatting.toISO8601(now.addingTimeInterval(-8 * 60))
        let ts2 = DateFormatting.toISO8601(now.addingTimeInterval(-38 * 60))
        let ts3 = DateFormatting.toISO8601(now.addingTimeInterval(-2 * 3600))
        let ts4 = DateFormatting.toISO8601(now.addingTimeInterval(-5 * 3600))
        let ts5 = DateFormatting.toISO8601(now.addingTimeInterval(-18 * 3600))

        let dtos: [V1MessageSummaryDTO] = [
            V1MessageSummaryDTO(
                id: "demo-msg-otp",
                syncSeq: 101,
                threadId: "demo-thread-otp",
                direction: .inbound,
                receivedAt: ts1,
                updatedAt: ts1,
                fromAddress: "noreply@github.example.com",
                fromName: "GitHub Security",
                toAddress: "assistant-gmail@example.com",
                subject: "GitHub 登录验证码：849201",
                snippet: "Your verification code is 849201. It expires in 10 minutes.",
                summary: "GitHub 登录安全验证码 849201，10 分钟内有效，如非本人操作请忽略。",
                keyInfo: KeyInfo(
                    verificationCode: "849201",
                    amount: nil,
                    deadline: nil,
                    trackingNumber: nil
                ),
                category: .verification,
                importance: .high,
                confidence: 0.99,
                action: .forward,
                path: "ai",
                escalated: false,
                dmarc: .pass,
                hasRaw: true,
                hasAttachments: false,
                isRead: false,
                isStarred: false,
                archivedAt: nil,
                snoozedUntil: nil
            ),
            V1MessageSummaryDTO(
                id: "demo-msg-invoice",
                syncSeq: 102,
                threadId: "demo-thread-invoice",
                direction: .inbound,
                receivedAt: ts2,
                updatedAt: ts2,
                fromAddress: "billing@cloud.example.com",
                fromName: "Cloud Billing",
                toAddress: "mail@example.com",
                subject: "2026 年 12 月账单已出账（¥128.00）",
                snippet: "您的 12 月云服务账单已生成，总金额 ¥128.00，请在 12 月 20 日前完成结算。",
                summary: "12 月云主机与对象存储月结账单，共 ¥128.00，请于 12-20 前完成对账与自动扣款确认。",
                keyInfo: KeyInfo(
                    verificationCode: nil,
                    amount: "¥128.00",
                    deadline: "12月20日",
                    trackingNumber: nil
                ),
                category: .transaction,
                importance: .high,
                confidence: 0.96,
                action: .forward,
                path: "ai",
                escalated: false,
                dmarc: .pass,
                hasRaw: true,
                hasAttachments: true,
                isRead: false,
                isStarred: true,
                archivedAt: nil,
                snoozedUntil: nil
            ),
            V1MessageSummaryDTO(
                id: "demo-msg-personal",
                syncSeq: 103,
                threadId: "demo-thread-personal",
                direction: .inbound,
                receivedAt: ts3,
                updatedAt: ts3,
                fromAddress: "alex.lin@example.org",
                fromName: "Alex Lin",
                toAddress: "assistant-outlook@example.com",
                subject: "Re: 周五版本发布与真机测试安排",
                snippet: "我已经把最新的测试清单整理好了，下午三点一起核对一下边界条件。",
                summary: "Alex 建议周五下午三点同步发布前测试清单与真机兼容性回归结果。",
                keyInfo: KeyInfo(
                    verificationCode: nil,
                    amount: nil,
                    deadline: "周五 15:00",
                    trackingNumber: nil
                ),
                category: .personal,
                importance: .normal,
                confidence: 0.94,
                action: .forward,
                path: "ai",
                escalated: false,
                dmarc: .pass,
                hasRaw: true,
                hasAttachments: false,
                isRead: false,
                isStarred: false,
                archivedAt: nil,
                snoozedUntil: nil
            ),
            V1MessageSummaryDTO(
                id: "demo-msg-shipping",
                syncSeq: 104,
                threadId: "demo-thread-shipping",
                direction: .inbound,
                receivedAt: ts4,
                updatedAt: ts4,
                fromAddress: "express@logistics.example.com",
                fromName: "顺丰速运通知",
                toAddress: "assistant-gmail@example.com",
                subject: "您的快件已发出，预计明日上午送达",
                snippet: "运单号 SF1029384756102 已完成揽收发往分拨中心，请注意查收。",
                summary: "快件已发车，运单号 SF1029384756102，预计次日 11:00 前送达。",
                keyInfo: KeyInfo(
                    verificationCode: nil,
                    amount: nil,
                    deadline: nil,
                    trackingNumber: "SF1029384756102"
                ),
                category: .notification,
                importance: .normal,
                confidence: 0.93,
                action: .forward,
                path: "rule",
                escalated: false,
                dmarc: .pass,
                hasRaw: false,
                hasAttachments: false,
                isRead: false,
                isStarred: false,
                archivedAt: nil,
                snoozedUntil: nil
            ),
            V1MessageSummaryDTO(
                id: "demo-msg-inbox",
                syncSeq: 105,
                threadId: "demo-thread-inbox",
                direction: .inbound,
                receivedAt: ts5,
                updatedAt: ts5,
                fromAddress: "weekly@swiftbrief.example.com",
                fromName: "Swift Weekly Brief",
                toAddress: "mail@example.com",
                subject: "Issue #412: Swift Concurrency & SQLite WAL Best Practices",
                snippet: "Highlights on structured concurrency, Observation macro tips, and FTS5 indexing.",
                summary: "本周精选探讨 Swift 并发隔离、Observation 性能细节及 SQLite FTS5 优化实践。",
                keyInfo: .empty,
                category: .newsletter,
                importance: .low,
                confidence: 0.91,
                action: .inbox,
                path: "ai",
                escalated: false,
                dmarc: .pass,
                hasRaw: false,
                hasAttachments: false,
                isRead: false,
                isStarred: false,
                archivedAt: nil,
                snoozedUntil: nil
            ),
        ]

        let entities = dtos.map(MessageEntity.init(from:))
        try? database.applySyncBatch(updated: entities, deletedIds: [], newSeq: 105)
        try? database.setLastSyncedAt(now)

        let featured = entities[1]
        let demoBody = V1MessageBodyResponse(
            id: featured.id,
            text: "您好，您的 2026 年 12 月账单已生成，总金额 ¥128.00，请于 12 月 20 日前完成结算。",
            html: """
            <div style="font-size:15px; line-height:1.65;">
              <p>您好，</p>
              <p>您的 <strong>2026 年 12 月</strong> 云服务账单已完成出账，明细如下：</p>
              <table style="width:100%; border-collapse:collapse; margin:12px 0;">
                <tr>
                  <td style="padding:8px 0; border-bottom:1px solid #d8dee8;">Workers &amp; R2 存储计费</td>
                  <td style="padding:8px 0; border-bottom:1px solid #d8dee8; text-align:right;">¥68.00</td>
                </tr>
                <tr>
                  <td style="padding:8px 0; border-bottom:1px solid #d8dee8;">Cloudflare D1 增量同步</td>
                  <td style="padding:8px 0; border-bottom:1px solid #d8dee8; text-align:right;">¥60.00</td>
                </tr>
                <tr>
                  <td style="padding:10px 0; font-weight:700;">本期应付总额</td>
                  <td style="padding:10px 0; font-weight:700; text-align:right;">¥128.00</td>
                </tr>
              </table>
              <blockquote>请在 12 月 20 日前确认账户余额充足，电子发票已附于本邮件 PDF 附件中。</blockquote>
            </div>
            """,
            hasRemoteImages: false,
            attachments: [
                V1AttachmentMetaDTO(
                    id: "demo-att-pdf",
                    filename: "Statement-2026-12.pdf",
                    mimeType: "application/pdf",
                    size: 184_320,
                    inline: false,
                    contentId: nil
                ),
            ]
        )
        try? database.saveBodyCache(BodyCacheEntity(from: demoBody, now: now))

        let demoSources: [String: V1GlanceSourcePreviewDTO] = [
            "demo-msg-invoice": V1GlanceSourcePreviewDTO(
                id: "demo-msg-invoice",
                subject: "2026 年 12 月账单已出账（¥128.00）",
                fromAddress: "billing@cloud.example.com",
                fromName: "Cloud Billing",
                receivedAt: ts2,
                isRead: false,
                action: .forward
            ),
            "demo-msg-personal": V1GlanceSourcePreviewDTO(
                id: "demo-msg-personal",
                subject: "Re: 周五版本发布与真机测试安排",
                fromAddress: "alex.lin@example.org",
                fromName: "Alex Lin",
                receivedAt: ts3,
                isRead: false,
                action: .forward
            ),
            "demo-msg-shipping": V1GlanceSourcePreviewDTO(
                id: "demo-msg-shipping",
                subject: "您的快件已发出，预计明日上午送达",
                fromAddress: "express@logistics.example.com",
                fromName: "顺丰速运通知",
                receivedAt: ts4,
                isRead: false,
                action: .forward
            ),
            "demo-msg-inbox": V1GlanceSourcePreviewDTO(
                id: "demo-msg-inbox",
                subject: "Issue #412: Swift Concurrency & SQLite WAL Best Practices",
                fromAddress: "weekly@swiftbrief.example.com",
                fromName: "Swift Weekly Brief",
                receivedAt: ts5,
                isRead: false,
                action: .inbox
            ),
        ]

        let demoGlance = V1GlanceResponse(
            state: V1GlanceStateDTO(
                status: .ready,
                windowHours: 24,
                windowMaxMessages: 50,
                windowStart: DateFormatting.toISO8601(now.addingTimeInterval(-24 * 3600)),
                windowEnd: DateFormatting.toISO8601(now),
                sourceCount: 4,
                focusCount: 3,
                normalCount: 1,
                latestMessageAt: ts1,
                triggerReason: .email,
                triggerMessageId: "demo-msg-personal",
                report: V1GlanceReportDTO(
                    overview: "最近 24 小时共有 2 项重点事项待跟进：Alex Lin 邀请周五 15:00 对齐真机测试清单，Cloud 12 月账单 ¥128.00 需在 12 月 20 日前确认扣款；另有物流通知与技术周刊可快速浏览。",
                    importantItems: [
                        V1GlanceImportantItemDTO(
                            id: "demo-imp-1",
                            title: "12 月云服务账单 ¥128.00 待核对扣款",
                            summary: "Workers & R2 与 D1 本月计费共计 ¥128.00，请在 12 月 20 日前确认余额与电子发票。",
                            urgency: .urgent,
                            tag: "账单对账",
                            messageIds: ["demo-msg-invoice"],
                            threadIds: ["demo-thread-invoice"],
                            senderSummary: "Cloud Billing",
                            keyInfo: KeyInfo(
                                verificationCode: nil,
                                amount: "¥128.00",
                                deadline: "12月20日",
                                trackingNumber: nil
                            )
                        ),
                        V1GlanceImportantItemDTO(
                            id: "demo-imp-2",
                            title: "对齐周五版本发布真机测试清单",
                            summary: "Alex Lin 已整理最新版本测试范围，约下午三点同步边界条件与兼容性回归。",
                            urgency: .action,
                            tag: "日程沟通",
                            messageIds: ["demo-msg-personal"],
                            threadIds: ["demo-thread-personal"],
                            senderSummary: "Alex Lin",
                            keyInfo: KeyInfo(
                                verificationCode: nil,
                                amount: nil,
                                deadline: "周五 15:00",
                                trackingNumber: nil
                            )
                        ),
                    ],
                    normalItems: [
                        V1GlanceNormalItemDTO(
                            id: "demo-norm-1",
                            title: "顺丰快件已揽收发往分拨中心",
                            summary: "运单 SF1029384756102 预计明日上午 11:00 前送达。",
                            category: .notification,
                            messageIds: ["demo-msg-shipping"],
                            senderSummary: "顺丰速运通知",
                            keyInfo: KeyInfo(
                                verificationCode: nil,
                                amount: nil,
                                deadline: nil,
                                trackingNumber: "SF1029384756102"
                            )
                        ),
                        V1GlanceNormalItemDTO(
                            id: "demo-norm-2",
                            title: "多封相关来信汇总",
                            summary: "涵盖版本联调说明与云资源账单明细，点击可跳转对应原邮件。",
                            category: .personal,
                            messageIds: ["demo-msg-personal", "demo-msg-invoice"],
                            senderSummary: "Alex Lin 等",
                            keyInfo: .empty
                        ),
                    ],
                    lowPriorityGroups: [
                        V1GlanceLowPriorityGroupDTO(
                            category: .newsletter,
                            label: "技术周刊",
                            count: 1,
                            summary: "Swift Weekly Brief #412：Swift 并发隔离与 SQLite FTS5 优化实践。",
                            messageIds: ["demo-msg-inbox"]
                        ),
                        V1GlanceLowPriorityGroupDTO(
                            category: .promotion,
                            label: "服务资讯",
                            count: 1,
                            summary: "物流与订阅动态可一键归档降噪。",
                            messageIds: ["demo-msg-shipping"]
                        ),
                    ]
                ),
                lastError: nil,
                generation: 3,
                updatedAt: ts1,
                lastSucceededAt: ts1
            ),
            todos: [
                V1GlanceTodoDTO(
                    id: "demo-todo-1",
                    fingerprint: "demo-cloud-billing",
                    title: "核对 12 月云服务账单 ¥128.00 扣款余额",
                    detail: "检查自动扣款账户余额并留存 PDF 发票",
                    priority: .high,
                    dueAt: "12月20日",
                    status: .open,
                    sourceMessageIds: ["demo-msg-invoice"],
                    sourceThreadIds: ["demo-thread-invoice"],
                    firstSeenAt: ts2,
                    lastSeenAt: ts2,
                    completedAt: nil,
                    updatedAt: ts2,
                    sources: [demoSources["demo-msg-invoice"]!]
                ),
                V1GlanceTodoDTO(
                    id: "demo-todo-2",
                    fingerprint: "demo-release-sync",
                    title: "与 Alex Lin 核对真机测试清单",
                    detail: "确认边界条件与 iOS 兼容性测试结果",
                    priority: .medium,
                    dueAt: "周五 15:00",
                    status: .open,
                    sourceMessageIds: ["demo-msg-personal"],
                    sourceThreadIds: ["demo-thread-personal"],
                    firstSeenAt: ts3,
                    lastSeenAt: ts3,
                    completedAt: nil,
                    updatedAt: ts3,
                    sources: [demoSources["demo-msg-personal"]!]
                ),
                V1GlanceTodoDTO(
                    id: "demo-todo-3",
                    fingerprint: "demo-sf-tracking",
                    title: "查看顺丰快件运单物流进度",
                    detail: "单号 SF1029384756102",
                    priority: .medium,
                    dueAt: nil,
                    status: .done,
                    sourceMessageIds: ["demo-msg-shipping"],
                    sourceThreadIds: ["demo-thread-shipping"],
                    firstSeenAt: ts4,
                    lastSeenAt: ts4,
                    completedAt: ts1,
                    updatedAt: ts1,
                    sources: [demoSources["demo-msg-shipping"]!]
                ),
            ],
            sources: demoSources,
            config: V1GlanceConfigDTO(enabled: true, windowHours: 24, maxMessages: 50)
        )
        try? database.saveGlanceCache(demoGlance, now: now)

        return featured
    }
}
#endif
