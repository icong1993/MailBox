import Foundation

enum MailBoxDeepLink: Equatable, Sendable {
    case home
    case glance
    case message(id: String)

    static func parse(_ url: URL) -> MailBoxDeepLink? {
        guard let scheme = url.scheme?.lowercased(), scheme == "mailbox" else {
            return nil
        }

        let host = (url.host(percentEncoded: false) ?? "").lowercased()
        let pathComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        let queryId = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "id" })?
            .value

        if host == "glance" {
            return .glance
        }

        if host == "digest" || host == "digests" {
            if let first = pathComponents.first {
                return isValidId(first) ? .glance : nil
            }
            if let queryId {
                return isValidId(queryId) ? .glance : nil
            }
            return .glance
        }

        if host == "message" || host == "messages" {
            if let first = pathComponents.first, isValidId(first) {
                return .message(id: first)
            }
            if let queryId, isValidId(queryId) {
                return .message(id: queryId)
            }
            return nil
        }

        if host.isEmpty {
            if let first = pathComponents.first?.lowercased() {
                if first == "glance" {
                    return .glance
                }
                if first == "digest" || first == "digests" {
                    if pathComponents.count >= 2 {
                        return isValidId(pathComponents[1]) ? .glance : nil
                    }
                    if let queryId {
                        return isValidId(queryId) ? .glance : nil
                    }
                    return .glance
                }
                if first == "message" || first == "messages" {
                    if pathComponents.count >= 2, isValidId(pathComponents[1]) {
                        return .message(id: pathComponents[1])
                    }
                    if let queryId, isValidId(queryId) {
                        return .message(id: queryId)
                    }
                    return nil
                }
                return nil
            }
            if let queryId, isValidId(queryId) {
                return .message(id: queryId)
            }
            return .home
        }

        if host == "home" || host == "inbox" || host == "focus" {
            return .home
        }

        return nil
    }

    private static func isValidId(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...64).contains(trimmed.count) else { return false }
        return trimmed.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 70)
                || (scalar.value >= 97 && scalar.value <= 102)
                || scalar.value == 45
        }
    }
}
