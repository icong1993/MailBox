import SwiftUI
import UIKit

struct PairingView: View {
    @Environment(AppContainer.self) private var app

    @State private var serverURL: String = ""
    @State private var apiToken: String = ""
    @State private var isPairing: Bool = false
    @State private var errorMessage: String?
    @State private var copiedKey: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard

                    if let expired = app.session.sessionExpiredNotice {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(MailTheme.warnFg)
                            Text(expired)
                                .font(.system(size: 13.5))
                                .foregroundStyle(MailTheme.warnFg)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(MailTheme.warnBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    step1ServerCard
                    step2PublicKeyCard
                    step3TokenCard

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(MailTheme.dangerRed)
                            .padding(.horizontal, 4)
                    }

                    Button {
                        Task { await performPairing() }
                    } label: {
                        HStack(spacing: 8) {
                            if isPairing {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isPairing ? "正在验证设备签名..." : "验证并进入 MailBox")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            canSubmit ? MailTheme.accent : MailTheme.tertiaryInk,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .foregroundStyle(.white)
                    }
                    .disabled(!canSubmit || isPairing)
                }
                .padding(16)
            }
            .background(MailTheme.canvas)
            .navigationTitle("连接邮件助手")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            if serverURL.isEmpty {
                serverURL = app.session.serverURL
            }
        }
    }

    private var canSubmit: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(MailTheme.accent)
                    .frame(width: 52, height: 52)
                Image(systemName: "envelope.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("MailBox")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(MailTheme.ink)
                Text("通过 MAIL-SIG-V1 设备公钥绑定你的 Cloudflare 邮件助手")
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
            }
        }
        .padding(.vertical, 4)
    }

    private var step1ServerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepHeader(number: "1", title: "服务地址")
            TextField("https://mail.example.com", text: $serverURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, design: .monospaced))
                .padding(12)
                .background(
                    MailTheme.subtleSurface,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        .stroke(MailTheme.divider, lineWidth: 1)
                )
        }
        .mailCard(padding: 14)
    }

    private var step2PublicKeyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                stepHeader(number: "2", title: "复制本机设备公钥")
                Spacer()
                Text(app.session.keyStorageKind.displayName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MailTheme.secondaryInk)
            }

            Text(app.session.publicKeyBase64URL)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(MailTheme.ink)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    MailTheme.subtleSurface,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        .stroke(MailTheme.divider, lineWidth: 1)
                )

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = app.session.publicKeyBase64URL
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    copiedKey = true
                    app.showToast("已复制设备公钥")
                } label: {
                    Label(copiedKey ? "已复制公钥" : "复制公钥", systemImage: copiedKey ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            MailTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        )
                        .foregroundStyle(MailTheme.accent)
                }

                if let dashURL = URL(string: "\(CloudflareMailClient.normalizeBaseURL(serverURL))/dashboard") {
                    Link(destination: dashURL) {
                        Label("打开看板签发", systemImage: "safari")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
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
            }

            HStack {
                Text("在看板「设置 → API 令牌」粘贴上方公钥并勾选读写权限。")
                    .font(.system(size: 12))
                    .foregroundStyle(MailTheme.secondaryInk)
                Spacer()
                Button("重建密钥") {
                    do {
                        try app.session.rotateDeviceKey()
                        copiedKey = false
                        app.showToast("已重新生成 P-256 密钥对")
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(MailTheme.secondaryInk)
            }
        }
        .mailCard(padding: 14)
    }

    private var step3TokenCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                stepHeader(number: "3", title: "粘贴签发的 API Token")
                Spacer()
                Button("从剪贴板粘贴") {
                    if let paste = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !paste.isEmpty {
                        apiToken = paste
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MailTheme.accent)
            }

            SecureField("mt_live_...", text: $apiToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14, design: .monospaced))
                .padding(12)
                .background(
                    MailTheme.subtleSurface,
                    in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                        .stroke(MailTheme.divider, lineWidth: 1)
                )
        }
        .mailCard(padding: 14)
    }

    private func stepHeader(number: String, title: String) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .frame(width: 20, height: 20)
                .background(MailTheme.ink, in: Circle())
                .foregroundStyle(MailTheme.surface)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.ink)
        }
    }

    private func performPairing() async {
        errorMessage = nil
        isPairing = true
        defer { isPairing = false }
        do {
            try await app.session.pair(serverURLInput: serverURL, rawTokenInput: apiToken)
            await app.syncEngine.syncNow()
            app.showToast("已连接至 \(app.session.serverURL)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
