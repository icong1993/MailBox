import CryptoKit
import Foundation

enum DeviceKeyStorageKind: String, Codable, Sendable {
    case secureEnclave
    case keychainP256

    var displayName: String {
        switch self {
        case .secureEnclave: return "Secure Enclave 硬件安全区"
        case .keychainP256: return "iOS 钥匙串 (P-256)"
        }
    }
}

enum DeviceKeyError: LocalizedError {
    case noActiveKey
    case invalidPublicKey

    var errorDescription: String? {
        switch self {
        case .noActiveKey: return "本地设备密钥不存在，请重新生成密钥并绑定"
        case .invalidPublicKey: return "设备公钥格式异常"
        }
    }
}

/// 管理 MAIL-SIG-V1 设备 NIST P-256 密钥对：优先 Secure Enclave，不支持时自动降级 Keychain P256
final class DeviceKeyManager: @unchecked Sendable {
    private let keychain: KeychainStore
    private let kindAccount = "device_key_kind_v1"
    private let blobAccount = "device_key_blob_v1"
    private let lock = NSLock()

    init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
    }

    var storageKind: DeviceKeyStorageKind? {
        lock.withLock {
            guard let raw = keychain.loadString(account: kindAccount) else { return nil }
            return DeviceKeyStorageKind(rawValue: raw)
        }
    }

    func hasKey() -> Bool {
        lock.withLock {
            keychain.load(account: blobAccount) != nil && keychain.loadString(account: kindAccount) != nil
        }
    }

    /// 获取当前 65 字节非压缩公钥 (0x04 || X || Y) 的 Base64URL；如不存在则新建
    func ensurePublicKeyBase64URL() throws -> (publicKey: String, kind: DeviceKeyStorageKind) {
        if let existing = try? loadPublicKeyBase64URL() {
            return existing
        }
        return try rotateKeyPair()
    }

    func loadPublicKeyBase64URL() throws -> (publicKey: String, kind: DeviceKeyStorageKind) {
        try lock.withLock {
            guard let kindRaw = keychain.loadString(account: kindAccount),
                  let kind = DeviceKeyStorageKind(rawValue: kindRaw),
                  let blob = keychain.load(account: blobAccount) else {
                throw DeviceKeyError.noActiveKey
            }
            let x963: Data
            switch kind {
            case .secureEnclave:
                let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
                x963 = key.publicKey.x963Representation
            case .keychainP256:
                let key = try P256.Signing.PrivateKey(rawRepresentation: blob)
                x963 = key.publicKey.x963Representation
            }
            guard x963.count == 65, x963.first == 0x04 else {
                throw DeviceKeyError.invalidPublicKey
            }
            return (Base64URL.encode(x963), kind)
        }
    }

    /// 强制重新生成设备密钥对（用于重新绑定或退出登录后重配）
    @discardableResult
    func rotateKeyPair() throws -> (publicKey: String, kind: DeviceKeyStorageKind) {
        try lock.withLock {
            if SecureEnclave.isAvailable {
                do {
                    let seKey = try SecureEnclave.P256.Signing.PrivateKey()
                    let x963 = seKey.publicKey.x963Representation
                    guard x963.count == 65, x963.first == 0x04 else {
                        throw DeviceKeyError.invalidPublicKey
                    }
                    try keychain.save(seKey.dataRepresentation, account: blobAccount)
                    try keychain.saveString(DeviceKeyStorageKind.secureEnclave.rawValue, account: kindAccount)
                    return (Base64URL.encode(x963), .secureEnclave)
                } catch {
                    // 模拟器或极端受限环境降级到 Keychain 软件 P-256
                }
            }

            let swKey = P256.Signing.PrivateKey()
            let x963 = swKey.publicKey.x963Representation
            guard x963.count == 65, x963.first == 0x04 else {
                throw DeviceKeyError.invalidPublicKey
            }
            try keychain.save(swKey.rawRepresentation, account: blobAccount)
            try keychain.saveString(DeviceKeyStorageKind.keychainP256.rawValue, account: kindAccount)
            return (Base64URL.encode(x963), .keychainP256)
        }
    }

    /// 对规范字符串字节计算 ECDSA P-256 / SHA-256 的 64 字节定长 r || s 签名
    func signRaw(_ data: Data) throws -> Data {
        try lock.withLock {
            guard let kindRaw = keychain.loadString(account: kindAccount),
                  let kind = DeviceKeyStorageKind(rawValue: kindRaw),
                  let blob = keychain.load(account: blobAccount) else {
                throw DeviceKeyError.noActiveKey
            }
            switch kind {
            case .secureEnclave:
                let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
                return try key.signature(for: data).rawRepresentation
            case .keychainP256:
                let key = try P256.Signing.PrivateKey(rawRepresentation: blob)
                return try key.signature(for: data).rawRepresentation
            }
        }
    }

    func destroyKey() {
        lock.withLock {
            keychain.delete(account: blobAccount)
            keychain.delete(account: kindAccount)
        }
    }
}
