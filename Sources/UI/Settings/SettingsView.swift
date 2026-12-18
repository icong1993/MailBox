import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppContainer.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var showLogoutConfirm = false
    @State private var showResetCacheConfirm = false

    var body: some View {
        @Bindable var session = app.session

        NavigationStack {
            Form {
                Section("已绑定账号") {
                    LabeledContent("服务地址", value: session.serverURL)
                    if let me = session.me {
                        LabeledContent("发件身份", value: me.sender.address)
                        LabeledContent("授权邮箱", value: me.email)
                        LabeledContent("时区", value: me.timezone)
                    }
                    LabeledContent("密钥存储", value: session.keyStorageKind.displayName)
                    if let cap = session.capabilities {
                        LabeledContent("原文保留", value: "\(cap.retentionDays) 天")
                        LabeledContent(
                            "单封附件上限",
                            value: ByteCountFormatter.string(fromByteCount: Int64(cap.maxAttachmentBytes), countStyle: .file)
                        )
                    }
                }
                .listRowBackground(MailTheme.surface)

                Section("转发来源别名识别") {
                    TextField("Gmail 转发别名", text: $session.gmailAlias, prompt: Text("assistant-gmail@example.com"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Outlook 转发别名", text: $session.outlookAlias, prompt: Text("assistant-outlook@example.com"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("163 邮箱转发别名", text: $session.neteaseAlias, prompt: Text("assistant-163@example.com"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .listRowBackground(MailTheme.surface)

                Section {
                    Picker("启动默认打开", selection: $session.launchDestination) {
                        ForEach(LaunchDestination.allCases) { dest in
                            Text(dest.displayName).tag(dest)
                        }
                    }

                    Picker("撤销发送延迟", selection: $session.undoSendSeconds) {
                        Text("关闭").tag(0)
                        Text("5 秒").tag(5)
                        Text("8 秒").tag(8)
                        Text("10 秒").tag(10)
                    }

                    Picker("复制验证码后", selection: $session.otpCopyAction) {
                        ForEach(OTPCopyAction.allCases) { action in
                            Text(action.displayName).tag(action)
                        }
                    }

                    Toggle("后台刷新新焦点邮件本地通知", isOn: $session.notifyImportantInBackground)
                        .onChange(of: session.notifyImportantInBackground) { _, enabled in
                            if enabled {
                                Task { _ = await app.backgroundSync.requestNotificationPermission() }
                            }
                        }
                } header: {
                    Text("交互与通知")
                } footer: {
                    Text("\(session.launchDestination.subtitle)\n\(session.otpCopyAction.subtitle)")
                }
                .listRowBackground(MailTheme.surface)

                Section("Cloudflare 助手管理") {
                    NavigationLink {
                        RulesManagerView()
                    } label: {
                        Label("AI 分流规则与提示词", systemImage: "slider.horizontal.3")
                    }

                    NavigationLink {
                        ServerSettingsView()
                    } label: {
                        Label("服务端偏好与引擎设置", systemImage: "server.rack")
                    }

                    if let dashURL = session.dashboardTokensURL {
                        Link(destination: dashURL) {
                            Label("打开 Web 看板", systemImage: "safari")
                        }
                    }
                }
                .listRowBackground(MailTheme.surface)

                Section("数据与安全") {
                    Button("重建本地缓存并全量同步") {
                        showResetCacheConfirm = true
                    }

                    Button("吊销令牌并退出登录", role: .destructive) {
                        showLogoutConfirm = true
                    }
                }
                .listRowBackground(MailTheme.surface)
            }
            .mailFormCanvas()
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .confirmationDialog("确认清空本地数据库并重新同步？", isPresented: $showResetCacheConfirm) {
                Button("重建同步", role: .destructive) {
                    Task {
                        try? app.database.resetAllData()
                        app.syncEngine.reloadLocalMetrics()
                        await app.syncEngine.syncNow()
                        app.showToast("已完成全量同步")
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("吊销当前设备令牌并销毁本机私钥？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("退出并吊销", role: .destructive) {
                    Task {
                        app.clearMinimizedDraft()
                        await app.session.logout(database: app.database)
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将调用 /api/v1/auth/logout 吊销服务端令牌，并清空本机缓存与设备密钥。")
            }
        }
    }
}
