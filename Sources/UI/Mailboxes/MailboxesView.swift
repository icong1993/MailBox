import SwiftUI

struct MailboxesView: View {
    @Environment(AppContainer.self) private var app
    var selection: Binding<MailboxDestination?>? = nil

    private let bentoColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlanceHeroCard(
                    glance: app.syncEngine.glance,
                    isRefreshing: app.syncEngine.isGlanceRunning,
                    selection: selection,
                    fallbackUnreadCount: app.syncEngine.counts.totalUnread,
                    onRefresh: { Task { await refreshGlanceFromOverview() } }
                )

                bentoOverviewGrid

                mailboxGroupSection(title: "收件视图") {
                    groupRow(
                        destination: .view(.snoozed),
                        title: "稍后提醒",
                        icon: "clock",
                        iconColor: MailTheme.snoozeTeal,
                        count: app.syncEngine.counts.snoozedCount,
                        showsDivider: true
                    )
                    groupRow(
                        destination: .view(.all),
                        title: "全部邮件",
                        icon: "tray.2",
                        iconColor: MailTheme.secondaryInk,
                        count: app.syncEngine.counts.totalUnread,
                        showsDivider: false
                    )
                }

                mailboxGroupSection(title: "来源渠道") {
                    originGroupRow(
                        destination: .origin(.gmail),
                        title: "Gmail 转发",
                        dotColor: MailTheme.color(for: .gmail),
                        showsDivider: true
                    )
                    originGroupRow(
                        destination: .origin(.outlook),
                        title: "Outlook 转发",
                        dotColor: MailTheme.color(for: .outlook),
                        showsDivider: true
                    )
                    originGroupRow(
                        destination: .origin(.netease163),
                        title: "163 邮箱转发",
                        dotColor: MailTheme.color(for: .netease163),
                        showsDivider: true
                    )
                    originGroupRow(
                        destination: .origin(.direct),
                        title: "个人域名直收",
                        dotColor: MailTheme.color(for: .direct),
                        showsDivider: false
                    )
                }

                mailboxGroupSection(title: app.session.me?.sender.address ?? "Cloudflare Mail") {
                    groupRow(
                        destination: .drafts,
                        title: "草稿箱",
                        icon: "doc.text",
                        iconColor: MailTheme.secondaryInk,
                        count: app.syncEngine.draftsCount,
                        showsDivider: true
                    )
                    groupRow(
                        destination: .view(.sent),
                        title: "已发送",
                        icon: "paperplane",
                        iconColor: MailTheme.secondaryInk,
                        count: 0,
                        showsDivider: true
                    )
                    groupRow(
                        destination: .view(.archived),
                        title: "归档",
                        icon: "archivebox",
                        iconColor: MailTheme.secondaryInk,
                        count: 0,
                        showsDivider: true
                    )
                    groupRow(
                        destination: .view(.quarantine),
                        title: "静默隔离",
                        icon: "shield.slash",
                        iconColor: MailTheme.dangerRed,
                        count: app.syncEngine.counts.quarantineUnread,
                        showsDivider: false
                    )
                }
            }
            .padding(.horizontal, MailTheme.Spacing.pageH)
            .padding(.top, 10)
            .padding(.bottom, 20)
        }
        .background(MailTheme.canvas)
        .navigationTitle("邮箱")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.isSettingsPresented = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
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

    // MARK: - 顶部 2×2 快捷概览磁贴

    private var bentoOverviewGrid: some View {
        LazyVGrid(columns: bentoColumns, spacing: 10) {
            bentoTile(
                destination: .view(.focus),
                title: "焦点收件箱",
                icon: "tray.fill",
                count: app.syncEngine.counts.focusUnread,
                showsFocusDot: true
            )
            bentoTile(
                destination: .view(.inbox),
                title: "普通收件",
                icon: "tray",
                count: app.syncEngine.counts.inboxUnread,
                showsFocusDot: false
            )
            bentoTile(
                destination: .keyInfoOnly,
                title: "验证码与待办",
                icon: "key",
                count: app.syncEngine.keyInfoUnreadCount,
                showsFocusDot: false
            )
            bentoTile(
                destination: .view(.starred),
                title: "旗标邮件",
                icon: "flag",
                count: app.syncEngine.starredCount,
                showsFocusDot: false
            )
        }
    }

    private func bentoTile(
        destination: MailboxDestination,
        title: String,
        icon: String,
        count: Int,
        showsFocusDot: Bool
    ) -> some View {
        let isSelected = (selection?.wrappedValue == destination)
        return destinationTrigger(destination: destination) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(showsFocusDot || isSelected ? MailTheme.accent : MailTheme.secondaryInk)
                            .frame(width: 30, height: 30)
                            .background(
                                showsFocusDot ? MailTheme.accentSoft : MailTheme.subtleSurface,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                            )

                        if showsFocusDot {
                            Circle()
                                .fill(MailTheme.accent)
                                .frame(width: 6, height: 6)
                        }
                    }

                    Spacer()

                    Text("\(count)")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(count > 0 ? MailTheme.ink : MailTheme.tertiaryInk)
                }

                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(MailTheme.ink)
                    .lineLimit(1)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? MailTheme.selectedRowBg : MailTheme.surface,
                in: RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: MailTheme.Radius.card, style: .continuous)
                    .stroke(isSelected ? MailTheme.accent : MailTheme.divider, lineWidth: 1)
            )
        }
    }

    // MARK: - 分组卡片

    private func mailboxGroupSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.secondaryInk)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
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
    }

    private func groupRow(
        destination: MailboxDestination,
        title: String,
        icon: String,
        iconColor: Color,
        count: Int,
        showsDivider: Bool
    ) -> some View {
        let isSelected = (selection?.wrappedValue == destination)
        return VStack(spacing: 0) {
            destinationTrigger(destination: destination) {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSelected ? MailTheme.accent : iconColor)
                        .frame(width: 22, alignment: .center)

                    Text(title)
                        .font(.system(size: 15.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(MailTheme.ink)

                    Spacer()

                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(MailTheme.secondaryInk)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(isSelected ? MailTheme.selectedRowBg : Color.clear)
                .contentShape(Rectangle())
            }

            if showsDivider {
                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 48)
            }
        }
    }

    private func originGroupRow(
        destination: MailboxDestination,
        title: String,
        dotColor: Color,
        showsDivider: Bool
    ) -> some View {
        let isSelected = (selection?.wrappedValue == destination)
        return VStack(spacing: 0) {
            destinationTrigger(destination: destination) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                        .frame(width: 22, alignment: .center)

                    Text(title)
                        .font(.system(size: 15.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(MailTheme.ink)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(isSelected ? MailTheme.selectedRowBg : Color.clear)
                .contentShape(Rectangle())
            }

            if showsDivider {
                Rectangle()
                    .fill(MailTheme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 48)
            }
        }
    }

    @ViewBuilder
    private func destinationTrigger<Label: View>(
        destination: MailboxDestination,
        @ViewBuilder label: () -> Label
    ) -> some View {
        if let selection {
            Button {
                selection.wrappedValue = destination
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: destination) {
                label()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 贴边实色底栏

    private var classicBottomBar: some View {
        HStack {
            Button {
                Task { await app.syncEngine.syncNow() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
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
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.secondaryInk)
                } else {
                    Text("下拉同步邮件")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MailTheme.secondaryInk)
                }
                if app.syncEngine.pendingMutationsCount > 0 {
                    Text("待同步 \(app.syncEngine.pendingMutationsCount) 项更改")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.flagOrange)
                } else if app.syncEngine.counts.focusUnread > 0 {
                    Text("\(app.syncEngine.counts.focusUnread) 封焦点未读")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(MailTheme.tertiaryInk)
                }
            }

            Spacer()

            Button {
                app.presentNewCompose()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17.5, weight: .medium))
                    .foregroundStyle(MailTheme.accent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .mailBottomBarChrome()
    }

    private func refreshGlanceFromOverview() async {
        guard app.session.isAuthenticated, !app.syncEngine.isGlanceRunning else { return }
        do {
            _ = try await app.syncEngine.triggerGlanceRefresh()
            app.showToast("已更新 AI 速览")
        } catch {
            app.showToast("刷新失败：\(error.localizedDescription)", isError: true)
        }
    }
}
