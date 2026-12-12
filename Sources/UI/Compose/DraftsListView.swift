import SwiftUI

struct DraftsListView: View {
    @Environment(AppContainer.self) private var app
    @State private var drafts: [DraftDTO] = []
    @State private var isLoading = false

    var body: some View {
        List {
            ForEach(drafts) { draft in
                Button {
                    app.presentCompose(ComposeModel.fromDraft(draft))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(draft.to.isEmpty ? "（无收件人）" : draft.to.map(\.displayLabel).joined(separator: ", "))
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(MailTheme.ink)
                                .lineLimit(1)
                            Spacer()
                            Text(DateFormatting.shortListTimestamp(draft.updatedAt))
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .foregroundStyle(MailTheme.tertiaryInk)
                        }
                        Text(draft.subject.isEmpty ? "（无主题）" : draft.subject)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(MailTheme.ink)
                            .lineLimit(1)
                        Text(draft.textBody.isEmpty ? "（无正文）" : draft.textBody)
                            .font(.system(size: 13.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .lineSpacing(1.5)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .listRowBackground(MailTheme.surface)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        Task { await deleteDraft(draft) }
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(drafts.isEmpty && !isLoading ? MailTheme.canvas : MailTheme.surface)
        .overlay(alignment: .center) {
            if drafts.isEmpty && !isLoading {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(MailTheme.surface)
                            .frame(width: 60, height: 60)
                            .overlay(Circle().stroke(MailTheme.divider, lineWidth: 1))
                        Image(systemName: "doc.text")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }
                    VStack(spacing: 4) {
                        Text("草稿箱为空")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(MailTheme.ink)
                        Text("下拉页面可同步云端草稿")
                            .font(.system(size: 13))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                }
                .padding(.horizontal, 28)
                .allowsHitTesting(false)
            }
        }
        .navigationTitle("草稿箱")
        .refreshable { await loadDrafts() }
        .task { await loadDrafts() }
    }

    private func loadDrafts() async {
        isLoading = true
        defer { isLoading = false }
        if let list = try? await app.session.client.listDrafts() {
            drafts = list
        }
    }

    private func deleteDraft(_ draft: DraftDTO) async {
        do {
            try await app.session.client.deleteDraft(id: draft.id)
            drafts.removeAll { $0.id == draft.id }
            app.showToast("已删除草稿")
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}
