import Foundation
import Security

/// 严格遵循 docs/request-signing.md 的 MAIL-SIG-V1 签名器
final class MailSigV1Signer: @unchecked Sendable {
    static let version = "MAIL-SIG-V1"
    static let headerTimestamp = "X-Mail-Timestamp"
    static let headerNonce = "X-Mail-Nonce"
    static let headerSignature = "X-Mail-Signature"

    private let keyManager: DeviceKeyManager
    private let lock = NSLock()
    /// 服务端时钟与本地时钟偏差（server - local，秒）
    private var clockOffsetSeconds: Int64 = 0

    init(keyManager: DeviceKeyManager) {
        self.keyManager = keyManager
    }

    func updateClockOffset(serverUnixSeconds: Int64, now: Date = Date()) {
        let local = Int64(now.timeIntervalSince1970)
        lock.withLock {
            clockOffsetSeconds = serverUnixSeconds - local
        }
    }

    func adjustedUnixTimestamp(now: Date = Date()) -> Int64 {
        let offset = lock.withLock { clockOffsetSeconds }
        return Int64(now.timeIntervalSince1970) + offset
    }

    static func generateNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 18)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in bytes.indices {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return Base64URL.encode(Data(bytes))
    }

    /// 构造与服务端 `new URL(request.url)` 逐字节一致的 target = pathname + search
    static func requestTarget(for url: URL) -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.path.isEmpty ? "/" : url.path
        }
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        if let query = components.percentEncodedQuery, !query.isEmpty {
            return "\(path)?\(query)"
        }
        return path
    }

    /// 7 行规范字符串（LF 分隔，末尾无换行）
    static func buildCanonicalString(
        method: String,
        target: String,
        timestamp: String,
        nonce: String,
        body: Data,
        rawToken: String
    ) -> String {
        [
            version,
            method.uppercased(),
            target,
            timestamp,
            nonce,
            Base64URL.sha256(body),
            Base64URL.sha256(rawToken),
        ].joined(separator: "\n")
    }

    func sign(request: inout URLRequest, body: Data, rawToken: String, now: Date = Date()) throws {
        guard let url = request.url else { return }
        let method = (request.httpMethod ?? "GET").uppercased()
        let target = Self.requestTarget(for: url)
        let timestamp = String(adjustedUnixTimestamp(now: now))
        let nonce = Self.generateNonce()

        let canonical = Self.buildCanonicalString(
            method: method,
            target: target,
            timestamp: timestamp,
            nonce: nonce,
            body: body,
            rawToken: rawToken
        )

        let rawSig = try keyManager.signRaw(Data(canonical.utf8))
        let sigHeader = Base64URL.encode(rawSig)

        request.setValue("Bearer \(rawToken)", forHTTPHeaderField: "Authorization")
        request.setValue(timestamp, forHTTPHeaderField: Self.headerTimestamp)
        request.setValue(nonce, forHTTPHeaderField: Self.headerNonce)
        request.setValue(sigHeader, forHTTPHeaderField: Self.headerSignature)
    }
}
