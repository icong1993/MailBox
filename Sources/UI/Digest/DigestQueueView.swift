import SwiftUI

struct DigestQueueView: View {
    @Environment(AppContainer.self) private var app
    @Binding var selectedMessage: MessageEntity?
    var onOpenMessage: ((MessageEntity) -> Void)? = nil

    @State private var digest: V1DigestLatestResponse?
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryBanner

                if let items = digest?.items, !items.isEmpty {
                    ForEach(items) { dto in
                        let entity = MessageEntity(from: dto)
                        Button {
                            if let onOpenMessage {
                                onOpenMessage(entity)
                            } else {
                                selectedMessage = entity
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(entity.senderDisplayName)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(MailTheme.ink)
                                    Spacer()
                                    if let cat = entity.mailCategory {
                                        Text(cat.displayName)
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(MailTheme.color(for: cat).opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                            .foregroundStyle(MailTheme.color(for: cat))
                                    }
                                }
                                Text(entity.subject)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(MailTheme.ink)
                                    .lineLimit(2)
                                Text(entity.previewText)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(MailTheme.secondaryInk)
                                    .lineLimit(3)
                            }
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(MailTheme.divider, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                } else if !isLoading {
                    VStack(spacing: 8) {
                        Image(systemName: "sun.horizon")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(MailTheme.tertiaryInk)
                        Text("当前没有待汇总的早报邮件")
                            .font(.system(size: 15))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                }
            }
            .padding(14)
        }
        .background(MailTheme.canvas)
        .navigationTitle("待发早报队列")
        .refreshable { await load() }
        .task { await load() }
    }

    private var summaryBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("待汇总 \(digest?.pendingCount ?? app.syncEngine.counts.digestPending) 封")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                if let last = digest?.lastDigestAt {
                    Text("上次早报：\(DateFormatting.fullTimestamp(last))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                } else {
                    Text("每天早上按 Worker 定时汇总发送")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
            }
            Spacer()
            Image(systemName: "sun.horizon.fill")
                .font(.system(size: 28))
                .foregroundStyle(MailTheme.digestPurple)
        }
        .padding(14)
        .background(MailTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MailTheme.divider, lineWidth: 1))
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if let res = try? await app.session.client.fetchLatestDigest(limit: 50) {
            digest = res
            for dto in res.items {
                try? app.database.upsertMessage(MessageEntity(from: dto))
            }
        }
    }
}
