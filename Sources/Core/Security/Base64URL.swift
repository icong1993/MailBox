import CryptoKit
import Foundation

enum Base64URL {
    static let emptyBodySHA256 = "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU"

    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }

    static func sha256(_ data: Data) -> String {
        if data.isEmpty { return emptyBodySHA256 }
        let digest = SHA256.hash(data: data)
        return encode(Data(digest))
    }

    static func sha256(_ string: String) -> String {
        sha256(Data(string.utf8))
    }
}
