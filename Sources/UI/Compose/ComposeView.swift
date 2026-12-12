import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ComposeView: View {
    @Environment(AppContainer.self) private var app
    @Binding var model: ComposeModel
    let onClose: () -> Void
    let onMinimize: () -> Void

    @State private var showCcBcc: Bool = false
    @State private var showAiPanel: Bool = false
    @State private var aiInstruction: String = ""
    @State private var aiTone: AiTone = .professional
    @State private var isAiRunning: Bool = false
    @State private var isUploadingAttachment: Bool = false
    @State private var isSavingDraft: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        headerField(label: "收件人：", text: $model.toText, keyboard: .emailAddress)
                        dividerLine

                        if showCcBcc || !model.ccText.isEmpty || !model.bccText.isEmpty {
                            headerField(label: "抄送：", text: $model.ccText, keyboard: .emailAddress)
                            dividerLine
                            headerField(label: "密送：", text: $model.bccText, keyboard: .emailAddress)
                            dividerLine
                        } else {
                            Button {
                                showCcBcc = true
                            } label: {
                                HStack {
                                    Text(availableIdentities.count > 1
                                        ? "添加抄送 / 密送"
                                        : "抄送/密送，发件人：\(selectedSenderLabel)")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(MailTheme.secondaryInk)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            dividerLine
                        }

                        if availableIdentities.count > 1 {
                            senderPickerRow
                            dividerLine
                        }

                        headerField(label: "主题：", text: $model.subject, keyboard: .default)
                        dividerLine

                        if let restrictedNotice = effectivePlanNotice {
                            planRestrictedBanner(message: restrictedNotice)
                            dividerLine
                        }

                        if showAiPanel {
                            aiAssistantCard
                            dividerLine
                        }

                        if !model.attachments.isEmpty {
                            attachmentsStrip
                            dividerLine
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(MailTheme.dangerRed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.top, 10)
                        }

                        TextEditor(text: $model.bodyText)
                            .font(.system(size: 16))
                            .foregroundStyle(MailTheme.ink)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 280)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                }
                .background(MailTheme.surface)

                composeActionBar
            }
            .navigationTitle(model.subject.isEmpty ? "新邮件" : model.subject)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu("取消") {
                        Button("最小化到草稿坞") { onMinimize() }
                        Button("保存为服务端草稿") {
                            Task {
                                await saveServerDraft()
                                onClose()
                            }
                        }
                        Button("放弃草稿", role: .destructive) { onClose() }
                    }
                    .foregroundStyle(MailTheme.secondaryInk)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        triggerSend()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(canSend ? MailTheme.accent : MailTheme.divider)
                    }
                    .disabled(!canSend)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await uploadLocalFile(url) }
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await uploadPhotoItem(newItem) }
            }
            .onAppear {
                if model.openAiOnAppear {
                    showAiPanel = true
                    model.openAiOnAppear = false
                }
            }
        }
    }

    private var availableIdentities: [V1IdentityItem] {
        if !app.session.identities.isEmpty {
            return app.session.identities
        }
        if let sender = app.session.me?.sender {
            let domain = sender.address.split(separator: "@").last.map(String.init) ?? ""
            return [V1IdentityItem(address: sender.address, name: sender.name, domain: domain, default: true)]
        }
        return []
    }

    private var selectedIdentity: V1IdentityItem? {
        if let addr = model.fromAddress?.lowercased(),
           let matched = availableIdentities.first(where: { $0.address.lowercased() == addr }) {
            return matched
        }
        return availableIdentities.first(where: \.default) ?? availableIdentities.first
    }

    private var selectedSenderLabel: String {
        if let selected = selectedIdentity {
            if let name = selected.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "\(name) <\(selected.address)>"
            }
            return selected.address
        }
        return model.fromAddress ?? "默认发件地址"
    }

    private var effectivePlanNotice: String? {
        if let notice = model.planRestrictedNotice, !notice.isEmpty {
            return notice
        }
        if app.session.capabilities?.outboundMail.enabled == false {
            return "当前服务端尚未启用对外发信能力；你仍可将内容保存为草稿或通过 AI 起草与润色。"
        }
        return nil
    }

    private var senderPickerRow: some View {
        HStack(spacing: 6) {
            Text("发件人：")
                .font(.system(size: 14.5))
                .foregroundStyle(MailTheme.secondaryInk)
            Menu {
                ForEach(availableIdentities) { identity in
                    Button {
                        model.fromAddress = identity.address
                        model.fromName = identity.name
                    } label: {
                        let label = (identity.name?.isEmpty == false)
                            ? "\(identity.name!) <\(identity.address)>"
                            : identity.address
                        if selectedIdentity?.address.lowercased() == identity.address.lowercased() {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(selectedSenderLabel)
                        .font(.system(size: 14.5))
                        .foregroundStyle(MailTheme.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func planRestrictedBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(MailTheme.warnFg)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("当前发信受限（Cloudflare 计划限制）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MailTheme.warnFg)
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(MailTheme.ink)
            }

            Spacer(minLength: 6)

            Button("存为草稿") {
                Task {
                    if await saveServerDraft() != nil {
                        app.showToast("已保存至草稿箱")
                        onClose()
                    }
                }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(MailTheme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(MailTheme.warnBg)
    }

    private var parsedTo: [MailAddress] { parseAddresses(model.toText) }
    private var parsedCc: [MailAddress] { parseAddresses(model.ccText) }
    private var parsedBcc: [MailAddress] { parseAddresses(model.bccText) }

    private var canSend: Bool {
        !parsedTo.isEmpty && !model.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func headerField(label: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 14.5))
                .foregroundStyle(MailTheme.secondaryInk)
            TextField("", text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
                .autocorrectionDisabled(keyboard == .emailAddress)
                .font(.system(size: 15))
                .foregroundStyle(MailTheme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(MailTheme.divider)
            .frame(height: 0.5)
            .padding(.leading, 16)
    }

    private var aiAssistantCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    model.replyToMessageId != nil && model.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "AI 起草回复"
                        : "AI 写作与润色",
                    systemImage: "sparkles"
                )
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(MailTheme.accent)
                Spacer()
                Button("收起") { showAiPanel = false }
                    .font(.system(size: 12.5))
                    .foregroundStyle(MailTheme.secondaryInk)
            }

            TextField("输入指令，例如：礼貌确认收到并约周三下午沟通 / 翻译成英文并精简", text: $aiInstruction, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 14))
                .padding(10)
                .background(
                    MailTheme.surface,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        .stroke(MailTheme.divider, lineWidth: 1)
                )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AiTone.allCases) { tone in
                        let selected = (aiTone == tone)
                        Button(tone.displayName) {
                            aiTone = tone
                        }
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            selected ? MailTheme.ink : MailTheme.surface,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                .stroke(selected ? Color.clear : MailTheme.divider, lineWidth: 1)
                        )
                        .foregroundStyle(selected ? MailTheme.surface : MailTheme.secondaryInk)
                    }
                }
            }

            HStack(spacing: 10) {
                if model.replyToMessageId != nil {
                    Button {
                        Task { await runAiReplyDraft() }
                    } label: {
                        HStack(spacing: 4) {
                            if isAiRunning { ProgressView().tint(.white) }
                            Text("生成回复")
                        }
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            MailTheme.accent,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .foregroundStyle(.white)
                    }
                    .disabled(isAiRunning || aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Button {
                    Task { await runAiPolish() }
                } label: {
                    HStack(spacing: 4) {
                        if isAiRunning { ProgressView() }
                        Text("润色当前正文")
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        MailTheme.surface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            .stroke(MailTheme.divider, lineWidth: 1)
                    )
                    .foregroundStyle(MailTheme.ink)
                }
                .disabled(isAiRunning || model.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .background(MailTheme.subtleSurface)
    }

    private var attachmentsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.attachments) { att in
                    HStack(spacing: 6) {
                        Image(systemName: "paperclip")
                            .font(.system(size: 11.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                        Text(att.filename)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                        Button {
                            model.attachments.removeAll { $0.id == att.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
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
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var composeActionBar: some View {
        HStack(spacing: 18) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showAiPanel.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("AI 助理")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(showAiPanel ? MailTheme.accent : MailTheme.ink.opacity(0.85))
            }

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Image(systemName: "photo")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.ink.opacity(0.85))
            }

            Button {
                showFileImporter = true
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 17.5))
                    .foregroundStyle(MailTheme.ink.opacity(0.85))
            }

            if isUploadingAttachment || isSavingDraft {
                ProgressView()
            }

            Spacer()

            Button {
                onMinimize()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.down")
                    Text("最小化")
                        .font(.system(size: 13))
                }
                .foregroundStyle(MailTheme.secondaryInk)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .mailBottomBarChrome()
    }

    // MARK: - Actions

    private func parseAddresses(_ raw: String) -> [MailAddress] {
        raw.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "，" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.contains("@") }
            .map { MailAddress(address: $0.lowercased(), name: nil) }
    }

    @discardableResult
    private func saveServerDraft() async -> DraftDTO? {
        isSavingDraft = true
        defer { isSavingDraft = false }
        let attIds = model.attachments.map(\.id)
        let resolvedFromAddress = model.fromAddress ?? selectedIdentity?.address
        let resolvedFromName = model.fromName ?? selectedIdentity?.name
        do {
            let saved: DraftDTO
            if let existingId = model.draftId {
                saved = try await app.session.client.updateDraft(
                    id: existingId,
                    input: V1UpdateDraftRequest(
                        fromAddress: resolvedFromAddress,
                        fromName: resolvedFromName,
                        to: parsedTo,
                        cc: parsedCc,
                        bcc: parsedBcc,
                        subject: model.subject,
                        textBody: model.bodyText,
                        attachmentIds: attIds
                    )
                )
            } else {
                saved = try await app.session.client.createDraft(
                    V1CreateDraftRequest(
                        threadId: model.threadId,
                        replyToMessageId: model.replyToMessageId,
                        fromAddress: resolvedFromAddress,
                        fromName: resolvedFromName,
                        to: parsedTo,
                        cc: parsedCc,
                        bcc: parsedBcc,
                        subject: model.subject,
                        textBody: model.bodyText,
                        attachmentIds: attIds
                    )
                )
                model.draftId = saved.id
            }
            return saved
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func runAiReplyDraft() async {
        guard let replyId = model.replyToMessageId else { return }
        isAiRunning = true
        errorMessage = nil
        defer { isAiRunning = false }
        do {
            let res = try await app.session.client.generateAiDraft(
                messageId: replyId,
                instruction: aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines),
                tone: aiTone,
                saveAsDraft: false
            )
            model.subject = res.generated.subject
            model.bodyText = res.generated.textBody
            app.showToast("AI 已生成回复草稿")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runAiPolish() async {
        isAiRunning = true
        errorMessage = nil
        defer { isAiRunning = false }
        guard let draft = await saveServerDraft() else { return }
        do {
            let res = try await app.session.client.polishDraft(
                draftId: draft.id,
                instruction: aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines),
                tone: aiTone,
                applyToDraft: true
            )
            model.subject = res.polished.subject
            model.bodyText = res.polished.textBody
            app.showToast("AI 润色完成")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func uploadLocalFile(_ url: URL) async {
        isUploadingAttachment = true
        errorMessage = nil
        defer { isUploadingAttachment = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let uploaded = try await app.session.client.uploadAttachment(
                data: data,
                filename: url.lastPathComponent,
                mimeType: mime
            )
            model.attachments.append(uploaded)
            app.showToast("已上传附件 \(uploaded.filename)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func uploadPhotoItem(_ item: PhotosPickerItem) async {
        isUploadingAttachment = true
        errorMessage = nil
        defer {
            isUploadingAttachment = false
            selectedPhotoItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let uploaded = try await app.session.client.uploadAttachment(
                data: data,
                filename: "photo-\(Int(Date().timeIntervalSince1970)).jpg",
                mimeType: "image/jpeg"
            )
            model.attachments.append(uploaded)
            app.showToast("已上传图片附件")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func triggerSend() {
        model.planRestrictedNotice = nil
        let resolvedFromAddress = model.fromAddress ?? selectedIdentity?.address
        let resolvedFromName = model.fromName ?? selectedIdentity?.name
        let sender = resolvedFromAddress.map { MailAddress(address: $0, name: resolvedFromName) }
        let req = V1SendMailRequest(
            from: sender,
            to: parsedTo,
            cc: parsedCc.isEmpty ? nil : parsedCc,
            bcc: parsedBcc.isEmpty ? nil : parsedBcc,
            subject: model.subject.trimmingCharacters(in: .whitespacesAndNewlines),
            textBody: model.bodyText,
            htmlBody: nil,
            replyToMessageId: model.replyToMessageId,
            attachmentIds: model.attachments.isEmpty ? nil : model.attachments.map(\.id)
        )
        let currentDraftId = model.draftId
        app.scheduleSend(request: req, draftId: currentDraftId)
        onClose()
    }
}
