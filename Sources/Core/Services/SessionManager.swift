import Foundation
import Observation

@MainActor
@Observable
final class SessionManager {
    private let keychain: KeychainStore
    let keyManager: DeviceKeyManager
    let signer: MailSigV1Signer
    let client: CloudflareMailClient

    private let tokenAccount = "cf_api_token_v1"
    private let serverURLKey = "mailbox.server_url"
    private let gmailAliasKey = "mailbox.alias.gmail"
    private let outlookAliasKey = "mailbox.alias.outlook"
    private let neteaseAliasKey = "mailbox.alias.netease163"
    private let undoDelayKey = "mailbox.undo_send_seconds"
    private let notifyOTPKey = "mailbox.notify.otp"
    nonisolated static let otpCopyActionDefaultsKey = "mailbox.otp_copy_action"
    nonisolated static let launchDestinationDefaultsKey = "mailbox.launch_destination"

    var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: serverURLKey) }
    }

    var gmailAlias: String {
        didSet { UserDefaults.standard.set(gmailAlias, forKey: gmailAliasKey) }
    }

    var outlookAlias: String {
        didSet { UserDefaults.standard.set(outlookAlias, forKey: outlookAliasKey) }
    }

    var neteaseAlias: String {
        didSet { UserDefaults.standard.set(neteaseAlias, forKey: neteaseAliasKey) }
    }

    var undoSendSeconds: Int {
        didSet { UserDefaults.standard.set(undoSendSeconds, forKey: undoDelayKey) }
    }

    var notifyImportantInBackground: Bool {
        didSet { UserDefaults.standard.set(notifyImportantInBackground, forKey: notifyOTPKey) }
    }

    var otpCopyAction: OTPCopyAction {
        didSet { Self.saveOTPCopyAction(otpCopyAction) }
    }

    var launchDestination: LaunchDestination {
        didSet { Self.saveLaunchDestination(launchDestination) }
    }

    private(set) var isAuthenticated: Bool = false
    private(set) var me: V1MeResponse?
    private(set) var capabilities: V1CapabilitiesResponse?
    private(set) var identities: [V1IdentityItem] = []
    private(set) var publicKeyBase64URL: String = ""
    private(set) var keyStorageKind: DeviceKeyStorageKind = .keychainP256
    var sessionExpiredNotice: String?

    init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
        self.keyManager = DeviceKeyManager(keychain: keychain)
        self.signer = MailSigV1Signer(keyManager: keyManager)
        self.client = CloudflareMailClient(signer: signer)

        self.serverURL = UserDefaults.standard.string(forKey: serverURLKey) ?? ""
        self.gmailAlias = UserDefaults.standard.string(forKey: gmailAliasKey) ?? ""
        self.outlookAlias = UserDefaults.standard.string(forKey: outlookAliasKey) ?? ""
        self.neteaseAlias = UserDefaults.standard.string(forKey: neteaseAliasKey) ?? ""
        let savedUndo = UserDefaults.standard.object(forKey: undoDelayKey) as? Int
        self.undoSendSeconds = savedUndo ?? 8
        let savedNotify = UserDefaults.standard.object(forKey: notifyOTPKey) as? Bool
        self.notifyImportantInBackground = savedNotify ?? true
        self.otpCopyAction = Self.loadOTPCopyAction()
        self.launchDestination = Self.loadLaunchDestination()

        if let ensured = try? keyManager.ensurePublicKeyBase64URL() {
            self.publicKeyBase64URL = ensured.publicKey
            self.keyStorageKind = ensured.kind
        }

        restoreSavedSession()
    }

    nonisolated static func loadOTPCopyAction(defaults: UserDefaults = .standard) -> OTPCopyAction {
        defaults.string(forKey: otpCopyActionDefaultsKey)
            .flatMap(OTPCopyAction.init(rawValue:)) ?? .markRead
    }

    nonisolated static func saveOTPCopyAction(_ action: OTPCopyAction, defaults: UserDefaults = .standard) {
        defaults.set(action.rawValue, forKey: otpCopyActionDefaultsKey)
    }

    nonisolated static func loadLaunchDestination(defaults: UserDefaults = .standard) -> LaunchDestination {
        defaults.string(forKey: launchDestinationDefaultsKey)
            .flatMap(LaunchDestination.init(rawValue:)) ?? .glance
    }

    nonisolated static func saveLaunchDestination(_ dest: LaunchDestination, defaults: UserDefaults = .standard) {
        defaults.set(dest.rawValue, forKey: launchDestinationDefaultsKey)
    }

    var effectiveLaunchDestination: LaunchDestination {
        GlancePresentation.effectiveLaunchDestination(
            preference: launchDestination,
            aiGlanceCapEnabled: capabilities?.aiGlance?.enabled
        )
    }

    var dashboardTokensURL: URL? {
        let base = CloudflareMailClient.normalizeBaseURL(serverURL)
        return URL(string: "\(base)/dashboard")
    }

    func restoreSavedSession() {
        guard let token = keychain.loadString(account: tokenAccount), !token.isEmpty else {
            isAuthenticated = false
            return
        }
        do {
            try client.configure(baseURLString: serverURL, token: token)
            isAuthenticated = true
        } catch {
            isAuthenticated = false
        }
    }

    func rotateDeviceKey() throws {
        let generated = try keyManager.rotateKeyPair()
        publicKeyBase64URL = generated.publicKey
        keyStorageKind = generated.kind
    }

    func pair(serverURLInput: String, rawTokenInput: String) async throws {
        let cleanURL = CloudflareMailClient.normalizeBaseURL(serverURLInput)
        let cleanToken = rawTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else {
            throw MailAPIError.invalidURL(serverURLInput)
        }
        guard !cleanToken.isEmpty else {
            throw MailAPIError.server(
                status: 400,
                code: "BAD_REQUEST",
                message: "请输入 API Token",
                reason: nil,
                serverTime: nil,
                requestId: nil
            )
        }

        if !keyManager.hasKey() {
            let ensured = try keyManager.ensurePublicKeyBase64URL()
            publicKeyBase64URL = ensured.publicKey
            keyStorageKind = ensured.kind
        }

        try client.configure(baseURLString: cleanURL, token: cleanToken)

        do {
            async let meReq = client.fetchMe()
            async let capReq = client.fetchCapabilities()
            let (meRes, capRes) = try await (meReq, capReq)

            self.serverURL = cleanURL
            try keychain.saveString(cleanToken, account: tokenAccount)
            self.me = meRes
            self.capabilities = capRes
            self.sessionExpiredNotice = nil
            self.isAuthenticated = true

            if let idRes = try? await client.fetchIdentities() {
                self.identities = idRes.items
            }
        } catch {
            client.clearConfiguration()
            throw error
        }
    }

    func refreshProfile() async {
        guard isAuthenticated else { return }
        do {
            async let meReq = client.fetchMe()
            async let capReq = client.fetchCapabilities()
            async let idReq = client.fetchIdentities()
            let (meRes, capRes, idRes) = try await (meReq, capReq, idReq)
            self.me = meRes
            self.capabilities = capRes
            self.identities = idRes.items
        } catch let err as MailAPIError where err.isSessionEnded {
            handleSessionInvalidated(message: err.localizedDescription)
        } catch {
            // 离线时保留本地状态
        }
    }

    func handleSessionInvalidated(message: String) {
        keychain.delete(account: tokenAccount)
        client.clearConfiguration()
        isAuthenticated = false
        me = nil
        capabilities = nil
        identities = []
        sessionExpiredNotice = message
    }

    func logout(database: MailDatabase) async {
        if isAuthenticated {
            _ = try? await client.logout()
        }
        keychain.delete(account: tokenAccount)
        keyManager.destroyKey()
        client.clearConfiguration()
        try? database.resetAllData()

        isAuthenticated = false
        me = nil
        capabilities = nil
        identities = []
        sessionExpiredNotice = nil

        if let fresh = try? keyManager.ensurePublicKeyBase64URL() {
            publicKeyBase64URL = fresh.publicKey
            keyStorageKind = fresh.kind
        }
    }

#if DEBUG
    init(screenshotDemo: Bool) {
        self.keychain = KeychainStore()
        self.keyManager = DeviceKeyManager(keychain: keychain)
        self.signer = MailSigV1Signer(keyManager: keyManager)
        self.client = CloudflareMailClient(signer: signer)

        self.serverURL = "https://mail.example.com"
        self.gmailAlias = "assistant-gmail@example.com"
        self.outlookAlias = "assistant-outlook@example.com"
        self.neteaseAlias = "assistant-163@example.com"
        self.undoSendSeconds = 8
        self.notifyImportantInBackground = true
        self.otpCopyAction = .markRead
        self.launchDestination = .glance

        self.publicKeyBase64URL = "BExamplePublicKeyForScreenshotDemoMode00000000000000000000000000000000000000000000000"
        self.keyStorageKind = .keychainP256
        self.isAuthenticated = screenshotDemo
        self.me = V1MeResponse(
            id: "demo-token",
            email: "demo@example.com",
            scopes: ["messages:read", "messages:write"],
            timezone: "Asia/Shanghai",
            sender: MailAddress(address: "mail@example.com", name: "MailBox Demo"),
            destination: "demo@example.com"
        )
    }
#endif
}
