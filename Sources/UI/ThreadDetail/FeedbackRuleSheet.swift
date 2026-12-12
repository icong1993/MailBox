import SwiftUI

struct FeedbackRuleSheet: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.dismiss) private var dismiss

    let message: MessageEntity

    @State private var selectedAction: MailAction = .forward
    @State private var createRule: Bool = false
    @State private var matchType: String = "address"
    @State private var note: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("目标分流通道") {
                    Picker("归类为", selection: $selectedAction) {
                        ForEach(MailAction.allCases, id: \.self) { action in
                            Label(action.displayName, systemImage: action.systemImage)
                                .tag(action)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Toggle("同时为该发件人创建规则", isOn: $createRule)

                    if createRule {
                        Picker("匹配维度", selection: $matchType) {
                            Text("仅此邮箱（\(message.fromAddress)）").tag("address")
                            Text("整个域名（@\(domainPart)）").tag("domain")
                        }
                        TextField("规则备注（可选）", text: $note)
                    }
                } header: {
                    Text("自动反哺规则")
                } footer: {
                    Text("创建规则后，未来同发件人或同域名来信将直接按此策略处理。")
                }
                .listRowBackground(MailTheme.surface)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(MailTheme.dangerRed)
                    }
                    .listRowBackground(MailTheme.surface)
                }
            }
            .mailFormCanvas()
            .navigationTitle("纠正 AI 分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubmitting ? "保存中…" : "确认") {
                        Task { await submit() }
                    }
                    .disabled(isSubmitting)
                }
            }
        }
        .onAppear {
            if let current = MailAction(rawValue: message.action) {
                selectedAction = current
            }
        }
    }

    private var domainPart: String {
        message.fromAddress.split(separator: "@").last.map(String.init) ?? message.fromAddress
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            _ = try await app.syncEngine.submitFeedback(
                messageId: message.id,
                action: selectedAction,
                ruleMatch: createRule ? matchType : nil,
                ruleNote: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            app.showToast(createRule ? "已纠正分类并添加发件人规则" : "已更新邮件分类")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
