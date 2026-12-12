import SwiftUI

struct MailboxesView: View {
    @Environment(AppContainer.self) private var app
    var selection: Binding<MailboxDestination?>? = nil

    var body: some View {
        Group {
            if let selection {
                List(selection: selection) {
                    mailboxSections
                }
            } else {
                List {
                    mailboxSections
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MailTheme.canvas)
        .navigationTitle("邮箱")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.isSettingsPresented = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                }
            }
        }
        .refreshable {
            await app.syncEngine.syncNow()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            classicBottomBar
        }
        .sheet(isPresented: Binding(
            get: { app.isSettingsPresented },
            set: { app.isSettingsPresented = $0 }
        )) {
            SettingsView()
        }
    }

    @ViewBuilder
    private var mailboxSections: some View {
        Section {
            mailboxRow(
                destination: .view(.focus),
                title: "焦点收件箱",
                icon: "tray.fill",
                iconColor: MailTheme.accent,
                count: app.syncEngine.counts.focusUnread
            )
            mailboxRow(
                destination: .keyInfoOnly,
                title: "验证码与待办",
                icon: "key.fill",
                iconColor: MailTheme.flagOrange,
                count: app.syncEngine.keyInfoUnreadCount
            )
            mailboxRow(
                destination: .glance,
                title: "AI 速览",
                icon: "sparkles",
                iconColor: MailTheme.digestPurple,
                count: app.syncEngine.openGlanceTodosCount
            )
            mailboxRow(
                destination: .view(.inbox),
                title: "普通收件",
                icon: "tray.fill",
                iconColor: MailTheme.accent,
                count: app.syncEngine.counts.inboxUnread
            )
            mailboxRow(
                destination: .view(.starred),
                title: "旗标邮件",
                icon: "flag.fill",
                iconColor: MailTheme.flagOrange,
                count: app.syncEngine.starredCount
            )
            mailboxRow(
                destination: .view(.snoozed),
                title: "稍后提醒",
                icon: "clock.fill",
                iconColor: MailTheme.snoozeTeal,
                count: app.syncEngine.counts.snoozedCount
            )
            mailboxRow(
                destination: .view(.all),
                title: "全部邮件",
                icon: "tray.2.fill",
                iconColor: MailTheme.secondaryInk,
                count: app.syncEngine.counts.totalUnread
            )
        } header: {
            Text("智能邮箱")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.secondaryInk)
        }

        Section {
            mailboxRow(
                destination: .origin(.gmail),
                title: "Gmail 转发",
                icon: "arrow.turn.down.right",
                iconColor: MailTheme.color(for: .gmail),
                count: 0
            )
            mailboxRow(
                destination: .origin(.outlook),
                title: "Outlook 转发",
                icon: "arrow.turn.down.right",
                iconColor: MailTheme.color(for: .outlook),
                count: 0
            )
            mailboxRow(
                destination: .origin(.direct),
                title: "个人域名直收",
                icon: "at",
                iconColor: MailTheme.color(for: .direct),
                count: 0
            )
        } header: {
            Text("来源渠道")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.secondaryInk)
        }

        Section {
            mailboxRow(
                destination: .drafts,
                title: "草稿箱",
                icon: "doc.text.fill",
                iconColor: MailTheme.secondaryInk,
                count: app.syncEngine.draftsCount
            )
            mailboxRow(
                destination: .view(.sent),
                title: "已发送",
                icon: "paperplane.fill",
                iconColor: MailTheme.accent,
                count: 0
            )
            mailboxRow(
                destination: .view(.archived),
                title: "归档",
                icon: "archivebox.fill",
                iconColor: MailTheme.secondaryInk,
                count: 0
            )
            mailboxRow(
                destination: .view(.quarantine),
                title: "静默隔离",
                icon: "shield.slash.fill",
                iconColor: MailTheme.dangerRed,
                count: app.syncEngine.counts.quarantineUnread
            )
        } header: {
            Text(app.session.me?.sender.address ?? "Cloudflare Mail")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.secondaryInk)
        }
    }

    private func mailboxRow(
        destination: MailboxDestination,
        title: String,
        icon: String,
        iconColor: Color,
        count: Int
    ) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 24, alignment: .center)

                Text(title)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(MailTheme.ink)

                Spacer()

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(MailTheme.surface)
    }

    private var classicBottomBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(MailTheme.divider)
                .frame(height: 0.5)
            HStack {
                Button {
                    Task { await app.syncEngine.syncNow() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(MailTheme.accent)
                }
                .disabled(app.syncEngine.isSyncing)

                Spacer()

                VStack(spacing: 1) {
                    if app.syncEngine.isReplayingMutations {
                        Text("正在同步离线更改…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.accent)
                    } else if app.syncEngine.isSyncing {
                        Text("正在检查新邮件…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    } else if let synced = app.syncEngine.lastSyncedAt {
                        Text("更新于 \(synced.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    } else {
                        Text("下拉同步邮件")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MailTheme.secondaryInk)
                    }
                    if app.syncEngine.pendingMutationsCount > 0 {
                        Text("待同步 \(app.syncEngine.pendingMutationsCount) 项更改")
                            .font(.system(size: 11))
                            .foregroundStyle(MailTheme.flagOrange)
                    } else if app.syncEngine.counts.focusUnread > 0 {
                        Text("\(app.syncEngine.counts.focusUnread) 封焦点未读")
                            .font(.system(size: 11))
                            .foregroundStyle(MailTheme.tertiaryInk)
                    }
                }

                Spacer()

                Button {
                    app.presentNewCompose()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(MailTheme.accent)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(MailTheme.surface)
        }
    }
}
