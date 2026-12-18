import SwiftUI
import UIKit

struct ThreadDetailView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.colorScheme) private var colorScheme

    let initialMessage: MessageEntity
    var onDeleted: (() -> Void)? = nil

    @State private var threadMessages: [MessageEntity]
    @State private var expandedIds: Set<String>
    @State private var detailMap: [String: V1MessageDetailDTO]
    @State private var bodyMap: [String: V1MessageBodyResponse]
    @State private var remoteImagesAllowed: Set<String>
    @State private var webHeights: [String: CGFloat]
    @State private var wideHTMLIds: Set<String>
    @State private var rawScaleHTMLIds: Set<String> = []
    @State private var lightPaperHTMLIds: Set<String> = []
    @State private var loadingBodyIds: Set<String>
    @State private var failedBodyIds: Set<String> = []
    @State private var measuredWebIds: Set<String> = []
    @State private var cachedMetricIds: Set<String>

    @State private var showAICard: Bool = true
    @State private var showFeedbackSheet: Bool = false
    @State private var showReplyOptions: Bool = false
    @State private var showSnoozeSheet: Bool = false
    @State private var previewFileURL: URL? = nil
    @State private var downloadingAttachmentId: String? = nil

    @MainActor
    init(
        initialMessage: MessageEntity,
        database: MailDatabase? = nil,
        onDeleted: (() -> Void)? = nil
    ) {
        self.initialMessage = initialMessage
        self.onDeleted = onDeleted

        let localThread = (try? database?.fetchThread(threadId: initialMessage.threadId)) ?? []
        let resolvedThread = localThread.isEmpty ? [initialMessage] : localThread
        _threadMessages = State(initialValue: resolvedThread)
        _expandedIds = State(initialValue: [initialMessage.id])

        var initialDetails: [String: V1MessageDetailDTO] = [:]
        for item in resolvedThread {
            if let cachedDetail = ThreadRenderCache.shared.detail(for: item.id) {
                initialDetails[item.id] = cachedDetail
            }
        }
        _detailMap = State(initialValue: initialDetails)

        var initialBodies: [String: V1MessageBodyResponse] = [:]
        var initialRemoteAllowed: Set<String> = []
        var initialWebHeights: [String: CGFloat] = [:]
        var initialWideHTMLIds: Set<String> = []
        var initialCachedMetricIds: Set<String> = []
        var initialLoadingBodyIds: Set<String> = []

        if let cachedBody = try? database?.cachedBody(id: initialMessage.id) {
            initialBodies[initialMessage.id] = cachedBody.toBodyResponse()
            if cachedBody.allowRemoteImages {
                initialRemoteAllowed.insert(initialMessage.id)
            }
            if let cachedMetrics = ThreadRenderCache.shared.metrics(
                messageId: initialMessage.id,
                fitToWidth: true,
                allowRemoteImages: cachedBody.allowRemoteImages
            ) {
                initialWebHeights[initialMessage.id] = cachedMetrics.height
                if cachedMetrics.isWide {
                    initialWideHTMLIds.insert(initialMessage.id)
                }
                initialCachedMetricIds.insert(initialMessage.id)
            }
        } else if database != nil {
            initialLoadingBodyIds.insert(initialMessage.id)
        }

        _bodyMap = State(initialValue: initialBodies)
        _remoteImagesAllowed = State(initialValue: initialRemoteAllowed)
        _webHeights = State(initialValue: initialWebHeights)
        _wideHTMLIds = State(initialValue: initialWideHTMLIds)
        _cachedMetricIds = State(initialValue: initialCachedMetricIds)
        _loadingBodyIds = State(initialValue: initialLoadingBodyIds)
    }

    private var primaryMessage: MessageEntity {
        threadMessages.first(where: { $0.id == initialMessage.id }) ?? threadMessages.last ?? initialMessage
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                subjectHeader

                if shouldShowAIHeader {
                    aiIntelligenceCard(for: primaryMessage)
                }

                ForEach(threadMessages) { msg in
                    messageCard(for: msg)
                }
            }
            .padding(.horizontal, MailTheme.Spacing.pageH)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(MailTheme.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task {
                        try? await app.syncEngine.toggleStar(primaryMessage)
                        reloadLocalThread()
                    }
                } label: {
                    Image(systemName: primaryMessage.isStarred ? "flag.fill" : "flag")
                        .foregroundStyle(primaryMessage.isStarred ? MailTheme.flagOrange : MailTheme.secondaryInk)
                }

                Menu {
                    Button {
                        showFeedbackSheet = true
                    } label: {
                        Label("纠正 AI 分类 / 建规则", systemImage: "sparkles")
                    }
                    Button {
                        showSnoozeSheet = true
                    } label: {
                        Label("稍后提醒", systemImage: "clock")
                    }
                    Button {
                        Task {
                            try? await app.syncEngine.toggleRead(primaryMessage)
                            reloadLocalThread()
                        }
                    } label: {
                        Label(primaryMessage.isRead ? "标为未读" : "标为已读", systemImage: "envelope.badge")
                    }
                    if primaryMessage.hasRaw {
                        Button {
                            Task { await exportRawEml(for: primaryMessage) }
                        } label: {
                            Label("预览 / 导出 .eml 原文", systemImage: "doc.plaintext")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(MailTheme.secondaryInk)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            classicDetailBottomBar
        }
        .task(id: initialMessage.id) {
            await loadThread()
        }
        .onChange(of: app.syncEngine.dataRevision) { _, _ in
            reloadLocalThread()
        }
        .sheet(isPresented: $showFeedbackSheet) {
            FeedbackRuleSheet(message: primaryMessage)
        }
        .sheet(isPresented: Binding(
            get: { previewFileURL != nil },
            set: { if !$0 { previewFileURL = nil } }
        )) {
            if let url = previewFileURL {
                QuickLookPreviewSheet(url: url)
                    .ignoresSafeArea()
            }
        }
        .confirmationDialog("回复与操作", isPresented: $showReplyOptions) {
            Button("回复") { app.presentReply(to: primaryMessage) }
            Button("AI 起草回复") { app.presentAiReply(to: primaryMessage) }
            Button("转发") {
                let body = bodyMap[primaryMessage.id]?.text ?? primaryMessage.previewText
                app.presentForward(of: primaryMessage, originalText: body)
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("稍后提醒", isPresented: $showSnoozeSheet) {
            Button("3 小时后") {
                snoozePrimary(until: Date().addingTimeInterval(3 * 3600))
            }
            Button("明天早上 09:00") {
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                var c = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
                c.hour = 9
                c.minute = 0
                snoozePrimary(until: Calendar.current.date(from: c) ?? tomorrow)
            }
            if primaryMessage.snoozedUntil != nil {
                Button("取消提醒") { snoozePrimary(until: nil) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var subjectHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(primaryMessage.subject.isEmpty ? "（无主题）" : primaryMessage.subject)
                .font(.system(size: 20.5, weight: .bold))
                .foregroundStyle(MailTheme.ink)
                .lineSpacing(2)
                .textSelection(.enabled)

            HStack(spacing: 6) {
                if let cat = primaryMessage.mailCategory {
                    HStack(spacing: 4) {
                        Image(systemName: cat.systemImage)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(MailTheme.color(for: cat))
                        Text(cat.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(
                        MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                            .stroke(MailTheme.divider, lineWidth: 1)
                    )
                }

                let origin = ForwardOrigin.detect(
                    toAddress: primaryMessage.toAddress,
                    gmailAlias: app.session.gmailAlias,
                    outlookAlias: app.session.outlookAlias,
                    neteaseAlias: app.session.neteaseAlias
                )
                OriginBadge(origin: origin, style: .pill)

                dmarcBadge(for: primaryMessage.dmarcStatus)

                if threadMessages.count > 1 {
                    Text("\(threadMessages.count) 封会话")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.secondaryInk)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private func dmarcBadge(for status: AuthStatus) -> some View {
        let ok = (status == .pass)
        return HStack(spacing: 3.5) {
            Image(systemName: ok ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 10))
            Text(ok ? "DMARC 通过" : "DMARC \(status.rawValue)")
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            ok ? MailTheme.successBg : MailTheme.warnBg,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
        )
        .foregroundStyle(ok ? MailTheme.successGreen : MailTheme.warnFg)
    }

    private var shouldShowAIHeader: Bool {
        primaryMessage.summary != nil || !primaryMessage.keyInfo.isEmpty
    }

    private func aiIntelligenceCard(for msg: MessageEntity) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showAICard.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(MailTheme.accent)
                    Text("AI 摘要与关键信息")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(MailTheme.ink)
                    if let conf = msg.confidence {
                        Text("\(Int(conf * 100))%")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }
                    Spacer()
                    Image(systemName: showAICard ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
            }
            .buttonStyle(.plain)

            if showAICard {
                if let summary = msg.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 14))
                        .foregroundStyle(MailTheme.ink)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                }

                if !msg.keyInfo.isEmpty {
                    KeyInfoBadgesView(
                        keyInfo: msg.keyInfo,
                        compact: false,
                        freshOTPLabel: msg.freshOTPAgeLabel(),
                        onCopied: { toast in app.showToast(toast) },
                        onOTPCopied: { otp in app.handleOTPCopied(code: otp, for: msg) }
                    )
                }

                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)

                HStack(spacing: 8) {
                    Text(decisionFooterText(for: msg))
                        .font(.system(size: 12))
                        .foregroundStyle(MailTheme.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button("纠正") {
                        showFeedbackSheet = true
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(MailTheme.accent)
                }
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 13)
        .padding(.vertical, 13)
        .background(
            MailTheme.subtleSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(MailTheme.accent)
                .frame(width: 2.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func decisionFooterText(for msg: MessageEntity) -> String {
        if let detail = detailMap[msg.id] {
            let reason = detail.decisionReason.trimmingCharacters(in: .whitespacesAndNewlines)
            if reason.isEmpty {
                return detail.decisionSource.displayName
            }
            return "\(detail.decisionSource.displayName)：\(reason)"
        }
        if let cat = msg.mailCategory {
            return "AI 分类：\(cat.displayName)"
        }
        return "分类结果：\(msg.storedAction.displayName)"
    }

    private func messageCard(for msg: MessageEntity) -> some View {
        let isExpanded = expandedIds.contains(msg.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    if isExpanded {
                        expandedIds.remove(msg.id)
                    } else {
                        expandedIds.insert(msg.id)
                        hydrateLocalBodyIfAvailable(for: msg)
                        Task { await loadBodyIfNeeded(for: msg) }
                    }
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    SenderAvatar(name: msg.senderDisplayName, email: msg.fromAddress, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(msg.senderDisplayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(MailTheme.ink)
                                .lineLimit(1)
                            Spacer()
                            Text(DateFormatting.shortListTimestamp(msg.receivedAt))
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        if isExpanded {
                            if SenderDisplayFormatter.shouldShowAddressSubtitle(
                                displayName: msg.senderDisplayName,
                                fromAddress: msg.fromAddress
                            ) {
                                Text(msg.fromAddress)
                                    .font(.system(size: 13))
                                    .foregroundStyle(MailTheme.secondaryInk)
                                    .lineLimit(1)
                            }
                            Text("收件人：\(msg.toAddress) · \(DateFormatting.fullTimestamp(msg.receivedAt))")
                                .font(.system(size: 12))
                                .foregroundStyle(MailTheme.tertiaryInk)
                                .lineLimit(2)
                        } else {
                            Text(msg.previewText)
                                .font(.system(size: 13))
                                .foregroundStyle(MailTheme.secondaryInk)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(13)
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)
                    .padding(.horizontal, 10)

                bodyContentView(for: msg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 12)
            }
        }
        .background(
            MailTheme.surface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func bodyContentView(for msg: MessageEntity) -> some View {
        if bodyMap[msg.id] == nil {
            if failedBodyIds.contains(msg.id) {
                Text(msg.previewText)
                    .font(.system(size: 15))
                    .foregroundStyle(MailTheme.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                bodyLoadingPlaceholder
            }
        } else if let body = bodyMap[msg.id] {
            let visibleAttachments = body.attachments.filter { !$0.inline }

            VStack(alignment: .leading, spacing: 12) {
                if let html = body.html, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let isWide = wideHTMLIds.contains(msg.id)
                    let fitToWidth = !rawScaleHTMLIds.contains(msg.id)
                    let forceLightPaper = (colorScheme == .dark) && lightPaperHTMLIds.contains(msg.id)
                    let hasKnownLayout = measuredWebIds.contains(msg.id) || cachedMetricIds.contains(msg.id)
                    let isWebRendered = measuredWebIds.contains(msg.id)
                    let targetHeight = webHeights[msg.id] ?? 220

                    if hasKnownLayout {
                        if body.hasRemoteImages {
                            remoteImagesBanner(for: msg, body: body)
                        }

                        if isWide || colorScheme == .dark {
                            htmlControlBar(
                                for: msg.id,
                                isWide: isWide,
                                fitToWidth: fitToWidth,
                                forceLightPaper: forceLightPaper
                            )
                        }
                    }

                    let heightBinding = Binding<CGFloat>(
                        get: { webHeights[msg.id] ?? 220 },
                        set: { webHeights[msg.id] = $0 }
                    )

                    ZStack(alignment: .top) {
                        SanitizedHTMLWebView(
                            html: html,
                            isDarkMode: colorScheme == .dark,
                            fitToWidth: fitToWidth,
                            forceLightPaper: forceLightPaper,
                            dynamicHeight: heightBinding,
                            onMetricsMeasured: { metrics in
                                handleMeasuredHTML(
                                    metrics,
                                    for: msg.id,
                                    fitToWidth: fitToWidth,
                                    allowRemoteImages: remoteImagesAllowed.contains(msg.id)
                                )
                            }
                        )
                        .frame(height: hasKnownLayout ? targetHeight : 220)
                        .opacity(isWebRendered ? 1 : 0)
                        .allowsHitTesting(isWebRendered)
                        .padding(forceLightPaper && hasKnownLayout ? 8 : 0)
                        .background(
                            forceLightPaper && hasKnownLayout ? Color.white : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )

                        if !hasKnownLayout {
                            bodyLoadingPlaceholder
                        }
                    }

                    if hasKnownLayout, !visibleAttachments.isEmpty {
                        attachmentsSection(for: msg.id, attachments: visibleAttachments)
                    }
                } else {
                    if body.hasRemoteImages {
                        remoteImagesBanner(for: msg, body: body)
                    }

                    Text(body.text.isEmpty ? msg.previewText : body.text)
                        .font(.system(size: 15.5))
                        .foregroundStyle(MailTheme.ink)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if !visibleAttachments.isEmpty {
                        attachmentsSection(for: msg.id, attachments: visibleAttachments)
                    }
                }
            }
        }
    }

    private var bodyLoadingPlaceholder: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("正在加载正文…")
                .font(.system(size: 13.5))
                .foregroundStyle(MailTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .center)
    }

    private func remoteImagesBanner(for msg: MessageEntity, body: V1MessageBodyResponse) -> some View {
        let shown = remoteImagesAllowed.contains(msg.id)
        let source = body.remoteImagesDecision?.source
        let messageText: String = {
            if shown {
                switch source {
                case "ai": return "AI 已判定安全并自动加载远程图片"
                case "rule": return "已按信任规则加载远程图片"
                default: return "已显示远程图片"
                }
            } else {
                switch source {
                case "ai": return "AI 识别到可疑跟踪，已阻止加载远程图片"
                case "rule": return "安全规则已阻止加载远程图片"
                case "fallback": return "图片决策超时，已降级阻止远程图片"
                default: return "已阻止加载远程追踪图片"
                }
            }
        }()

        return HStack(spacing: 8) {
            Image(systemName: shown ? "photo" : "eye.slash.fill")
                .font(.system(size: 13))
                .foregroundStyle(shown ? MailTheme.accent : MailTheme.secondaryInk)
            Text(messageText)
                .font(.system(size: 12.5))
                .foregroundStyle(MailTheme.secondaryInk)
            Spacer()
            Button(shown ? "隐藏图片" : "载入图片") {
                Task { await loadBody(for: msg, remoteImages: shown ? .block : .show) }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(MailTheme.accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            MailTheme.subtleSurface,
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
    }

    private func attachmentsSection(for messageId: String, attachments: [V1AttachmentMetaDTO]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("附件（\(attachments.count)）")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.secondaryInk)

            ForEach(attachments) { att in
                Button {
                    Task { await openAttachment(messageId: messageId, attachment: att) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(MailTheme.secondaryInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(att.filename)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(MailTheme.ink)
                                .lineLimit(1)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(att.size), countStyle: .file))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        Spacer()
                        if downloadingAttachmentId == att.id {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 17))
                                .foregroundStyle(MailTheme.accent)
                        }
                    }
                    .padding(10)
                    .background(
                        MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            .stroke(MailTheme.divider, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    private func handleMeasuredHTML(
        _ metrics: HTMLContentMetrics,
        for messageId: String,
        fitToWidth: Bool,
        allowRemoteImages: Bool
    ) {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            let prevHeight = webHeights[messageId]
            if prevHeight == nil || abs((prevHeight ?? 0) - metrics.height) > 2 {
                webHeights[messageId] = metrics.height
            }
            if metrics.isWide {
                wideHTMLIds.insert(messageId)
            } else {
                wideHTMLIds.remove(messageId)
            }
            measuredWebIds.insert(messageId)
            cachedMetricIds.insert(messageId)
        }
        ThreadRenderCache.shared.saveMetrics(
            ThreadRenderCache.CachedHTMLMetrics(
                height: metrics.height,
                isWide: metrics.isWide,
                viewportWidth: metrics.viewportWidth
            ),
            messageId: messageId,
            fitToWidth: fitToWidth,
            allowRemoteImages: allowRemoteImages
        )
    }

    private func htmlControlBar(
        for messageId: String,
        isWide: Bool,
        fitToWidth: Bool,
        forceLightPaper: Bool
    ) -> some View {
        HStack(spacing: 8) {
            if isWide {
                Button {
                    if rawScaleHTMLIds.contains(messageId) {
                        rawScaleHTMLIds.remove(messageId)
                    } else {
                        rawScaleHTMLIds.insert(messageId)
                    }
                } label: {
                    Label(
                        fitToWidth ? "原始比例（可横滑）" : "适配屏幕",
                        systemImage: fitToWidth ? "arrow.left.and.right" : "arrow.down.right.and.arrow.up.left"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            .stroke(MailTheme.divider, lineWidth: 1)
                    )
                    .foregroundStyle(MailTheme.accent)
                }
                .buttonStyle(.plain)
            }

            if colorScheme == .dark {
                Button {
                    if lightPaperHTMLIds.contains(messageId) {
                        lightPaperHTMLIds.remove(messageId)
                    } else {
                        lightPaperHTMLIds.insert(messageId)
                    }
                } label: {
                    Label(
                        forceLightPaper ? "跟随深色" : "浅色纸面",
                        systemImage: forceLightPaper ? "moon.fill" : "doc.plaintext"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            .stroke(MailTheme.divider, lineWidth: 1)
                    )
                    .foregroundStyle(MailTheme.ink)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
    }

    private var classicDetailBottomBar: some View {
        HStack {
            Button {
                Task {
                    try? await app.syncEngine.deleteMessage(primaryMessage)
                    app.showToast("已删除邮件")
                    onDeleted?()
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.dangerRed)
            }

            Spacer()

            Button {
                Task {
                    try? await app.syncEngine.toggleArchive(primaryMessage)
                    app.showToast(primaryMessage.archivedAt == nil ? "已归档" : "已取消归档")
                    reloadLocalThread()
                }
            } label: {
                Image(systemName: primaryMessage.archivedAt == nil ? "archivebox" : "tray.and.arrow.down")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.ink.opacity(0.82))
            }

            Spacer()

            Button {
                app.presentAiReply(to: primaryMessage)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("AI 回复")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6.5)
                .background(
                    MailTheme.accentSoft,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        .stroke(MailTheme.accent.opacity(0.28), lineWidth: 1)
                )
                .foregroundStyle(MailTheme.accent)
            }

            Spacer()

            Button {
                showReplyOptions = true
            } label: {
                Image(systemName: "arrowshape.turn.up.left")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.ink.opacity(0.82))
            }

            Spacer()

            Button {
                app.presentNewCompose()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.ink.opacity(0.82))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .mailBottomBarChrome()
    }

    // MARK: - Loading

    private func reloadLocalThread() {
        let local = (try? app.database.fetchThread(threadId: initialMessage.threadId)) ?? []
        let next = local.isEmpty ? [initialMessage] : local
        if next != threadMessages {
            threadMessages = next
        }
    }

    private func hydrateLocalBodyIfAvailable(for msg: MessageEntity) {
        if bodyMap[msg.id] != nil { return }
        if let cached = try? app.database.cachedBody(id: msg.id) {
            bodyMap[msg.id] = cached.toBodyResponse()
            if cached.allowRemoteImages {
                remoteImagesAllowed.insert(msg.id)
            }
            if let cachedMetrics = ThreadRenderCache.shared.metrics(
                messageId: msg.id,
                fitToWidth: !rawScaleHTMLIds.contains(msg.id),
                allowRemoteImages: cached.allowRemoteImages
            ) {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    webHeights[msg.id] = cachedMetrics.height
                    if cachedMetrics.isWide {
                        wideHTMLIds.insert(msg.id)
                    }
                    cachedMetricIds.insert(msg.id)
                }
            }
        }
    }

    private func loadThread() async {
        reloadLocalThread()
        if !expandedIds.contains(initialMessage.id) {
            expandedIds.insert(initialMessage.id)
        }
        hydrateLocalBodyIfAvailable(for: initialMessage)

        let markReadTarget = initialMessage
        Task {
            await app.syncEngine.markReadIfNeeded(markReadTarget)
        }

        async let bodyTask: Void = loadBodyIfNeeded(for: initialMessage)
        async let detailTask: Void = refreshThreadDetails()
        _ = await (bodyTask, detailTask)
    }

    private func refreshThreadDetails() async {
        if let threadRes = try? await app.session.client.fetchThread(threadId: initialMessage.threadId) {
            for item in threadRes.items {
                detailMap[item.id] = item
                ThreadRenderCache.shared.saveDetail(item)
                try? app.database.upsertMessage(MessageEntity(from: item))
            }
            reloadLocalThread()
        } else if let detail = try? await app.session.client.fetchMessageDetail(id: initialMessage.id) {
            detailMap[detail.id] = detail
            ThreadRenderCache.shared.saveDetail(detail)
        }
    }

    private func loadBodyIfNeeded(for msg: MessageEntity) async {
        hydrateLocalBodyIfAvailable(for: msg)
        if bodyMap[msg.id] != nil { return }
        await loadBody(for: msg, remoteImages: .auto)
    }

    private func loadBody(for msg: MessageEntity, remoteImages: RemoteImagesMode) async {
        failedBodyIds.remove(msg.id)
        loadingBodyIds.insert(msg.id)
        defer { loadingBodyIds.remove(msg.id) }
        do {
            let body = try await app.session.client.fetchMessageBody(id: msg.id, remoteImages: remoteImages)
            bodyMap[msg.id] = body
            if body.remoteImagesShown {
                remoteImagesAllowed.insert(msg.id)
            } else {
                remoteImagesAllowed.remove(msg.id)
            }
            if remoteImages != .auto {
                measuredWebIds.remove(msg.id)
                cachedMetricIds.remove(msg.id)
                if let cachedMetrics = ThreadRenderCache.shared.metrics(
                    messageId: msg.id,
                    fitToWidth: !rawScaleHTMLIds.contains(msg.id),
                    allowRemoteImages: body.remoteImagesShown
                ) {
                    webHeights[msg.id] = cachedMetrics.height
                    cachedMetricIds.insert(msg.id)
                }
            }
            try? app.database.saveBodyCache(BodyCacheEntity(from: body))
        } catch {
            if bodyMap[msg.id] == nil {
                failedBodyIds.insert(msg.id)
            }
            app.showToast(error.localizedDescription, isError: true)
        }
    }

    private func openAttachment(messageId: String, attachment: V1AttachmentMetaDTO) async {
        downloadingAttachmentId = attachment.id
        defer { downloadingAttachmentId = nil }
        do {
            let data = try await app.session.client.downloadAttachment(messageId: messageId, attachmentId: attachment.id)
            let safeName = attachment.filename.replacingOccurrences(of: "/", with: "_")
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(messageId.prefix(8))-\(safeName)")
            try data.write(to: tmpURL, options: .atomic)
            previewFileURL = tmpURL
        } catch {
            app.showToast("附件下载失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func exportRawEml(for msg: MessageEntity) async {
        do {
            let data = try await app.session.client.downloadRawEml(id: msg.id)
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(msg.id).eml")
            try data.write(to: tmpURL, options: .atomic)
            previewFileURL = tmpURL
        } catch {
            app.showToast("原文下载失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func snoozePrimary(until date: Date?) {
        Task {
            do {
                try await app.syncEngine.snooze(primaryMessage, until: date)
                reloadLocalThread()
                app.showToast(date == nil ? "已取消稍后提醒" : "已设置稍后提醒")
            } catch {
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }
}

@MainActor
final class ThreadRenderCache {
    struct CachedHTMLMetrics: Sendable {
        let height: CGFloat
        let isWide: Bool
        let viewportWidth: CGFloat
    }

    static let shared = ThreadRenderCache()

    private var detailCache: [String: V1MessageDetailDTO] = [:]
    private var metricsCache: [String: CachedHTMLMetrics] = [:]

    private init() {}

    func detail(for messageId: String) -> V1MessageDetailDTO? {
        detailCache[messageId]
    }

    func saveDetail(_ detail: V1MessageDetailDTO) {
        if detailCache.count >= 200, detailCache[detail.id] == nil {
            detailCache.removeAll(keepingCapacity: true)
        }
        detailCache[detail.id] = detail
    }

    func metrics(messageId: String, fitToWidth: Bool, allowRemoteImages: Bool) -> CachedHTMLMetrics? {
        metricsCache[cacheKey(messageId: messageId, fitToWidth: fitToWidth, allowRemoteImages: allowRemoteImages)]
    }

    func saveMetrics(
        _ metrics: CachedHTMLMetrics,
        messageId: String,
        fitToWidth: Bool,
        allowRemoteImages: Bool
    ) {
        if metricsCache.count >= 300 {
            metricsCache.removeAll(keepingCapacity: true)
        }
        metricsCache[cacheKey(messageId: messageId, fitToWidth: fitToWidth, allowRemoteImages: allowRemoteImages)] = metrics
    }

    private func cacheKey(messageId: String, fitToWidth: Bool, allowRemoteImages: Bool) -> String {
        "\(messageId)|\(fitToWidth ? 1 : 0)|\(allowRemoteImages ? 1 : 0)"
    }
}
