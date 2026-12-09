import Foundation

struct V1ErrorEnvelope: Codable, Sendable {
    struct Payload: Codable, Sendable {
        struct Details: Codable, Sendable {
            let reason: String?
            let metadata: [String: String]?
        }

        let code: String
        let message: String
        let details: Details?
    }

    let error: Payload
}

enum MailAPIError: LocalizedError, Sendable {
    case notConfigured
    case invalidURL(String)
    case network(String)
    case decoding(String)
    case server(status: Int, code: String, message: String, reason: String?, serverTime: Int64?, requestId: String?)

    var isSessionEnded: Bool {
        if case .server(let status, _, _, let reason, _, _) = self {
            return status == 401 && (reason == "SESSION_ENDED" || reason == "DEVICE_BINDING_REQUIRED")
        }
        return false
    }

    var clockSkewServerTime: Int64? {
        if case .server(let status, _, _, let reason, let serverTime, _) = self,
           status == 401, reason == "CLOCK_SKEW" {
            return serverTime
        }
        return nil
    }

    var isPlanRestricted: Bool {
        if case .server(let status, let code, _, _, _, _) = self {
            return status == 402 || code == "PLAN_RESTRICTED"
        }
        return false
    }

    var isConflict: Bool {
        if case .server(let status, _, _, _, _, _) = self {
            return status == 409
        }
        return false
    }

    var isRetryableOfflineError: Bool {
        switch self {
        case .network:
            return true
        case .server(let status, _, _, _, _, _):
            return status == 408 || status == 429 || status >= 500
        case .notConfigured, .invalidURL, .decoding:
            return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未绑定 Cloudflare 邮件助手"
        case .invalidURL(let raw):
            return "无效的服务地址：\(raw)"
        case .network(let msg):
            return "网络请求失败：\(msg)"
        case .decoding(let msg):
            return "数据解析失败：\(msg)"
        case .server(_, _, let message, _, _, let requestId):
            if let requestId, !requestId.isEmpty {
                return "\(message)（\(requestId.prefix(8))）"
            }
            return message
        }
    }
}
