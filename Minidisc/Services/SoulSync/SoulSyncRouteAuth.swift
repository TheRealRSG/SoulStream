import Foundation

/// How a SoulSync request authenticates. Chosen per route, not guessed from the path at send time
/// except for the documented fallback after an API-key refusal.
nonisolated enum SoulSyncRequestAuth: Sendable, Equatable {
    /// `/api/v1/*` public API. Header key only.
    case apiKey
    /// Cookie session. Used for `@admin_only` routes and session key management.
    case session
    /// Prefer the session when signed in; otherwise the API key. If the key is refused
    /// with an admin-style message, retry once with the session.
    case sessionPreferred
}

nonisolated enum SoulSyncRouteAuth {
    /// `@admin_only` routes the app calls, plus session-only key management.
    /// `is_admin_request()` refuses API-key-only callers when Require login or a
    /// launch PIN is on and there is no session cookie.
    static func preferred(path: String, method: String) -> SoulSyncRequestAuth {
        let normalized = normalize(path)
        let verb = method.uppercased()

        if isAdminOnly(path: normalized, method: verb) {
            return .sessionPreferred
        }
        if normalized.hasPrefix("/api/v1/") {
            return .apiKey
        }
        return .apiKey
    }

    static func isAdminOnly(path: String, method: String) -> Bool {
        let normalized = normalize(path)
        let verb = method.uppercased()

        if normalized == "/api/v1/api-keys-internal" || normalized.hasPrefix("/api/v1/api-keys-internal/") {
            return true
        }
        if verb == "POST", normalized.range(of: #"^/api/quarantine/[^/]+/approve$"#, options: .regularExpression) != nil {
            return true
        }
        if verb == "DELETE", normalized.range(of: #"^/api/quarantine/[^/]+$"#, options: .regularExpression) != nil {
            return true
        }
        if verb == "POST", normalized.range(of: #"^/api/verification/\d+/(approve|delete)$"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    static func isSessionExpired(statusCode: Int, data: Data) -> Bool {
        if statusCode == 401 {
            if let flags = sessionFlags(from: data) {
                if flags.loginRequired || flags.launchPINRequired || flags.profileRequired || flags.signedOut {
                    return true
                }
            }
            if let message = SoulSyncClient.serverErrorMessage(from: data)?.lowercased() {
                if message.contains("login_required") || message.contains("launch_pin") || message.contains("sign in") {
                    return true
                }
            }
            // Bare 401 on a session route is treated as expiry so one re-login can run.
            return true
        }
        if statusCode == 403, let flags = sessionFlags(from: data), flags.signedOut || flags.loginRequired {
            return true
        }
        return false
    }

    static func isAdminRefusal(statusCode: Int, data: Data, error: SoulSyncError?) -> Bool {
        if let error {
            switch error {
            case .api(_, let message):
                if isAdminRefusalMessage(message) { return true }
            case .unauthorized:
                return statusCode == 401 || statusCode == 403
            default:
                break
            }
        }
        if statusCode == 403, let message = SoulSyncClient.serverErrorMessage(from: data) {
            return isAdminRefusalMessage(message)
        }
        return false
    }

    static func isAdminRefusalMessage(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("admin access required")
            || lowered.contains("admin only")
            || (lowered.contains("admin") && lowered.contains("required"))
    }

    static func isReauthRequired(statusCode: Int, data: Data) -> Bool {
        guard statusCode == 403 else { return false }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? String, error == "reauth_required" { return true }
            if let code = object["code"] as? String, code == "reauth_required" { return true }
        }
        if let envelope = try? JSONDecoder().decode(SoulSyncEnvelope<SoulSyncEmptyAuthData>.self, from: data),
           envelope.error?.code == "reauth_required" {
            return true
        }
        return false
    }

    private static func normalize(_ path: String) -> String {
        if let query = path.firstIndex(of: "?") {
            return String(path[..<query])
        }
        return path
    }

    private struct SessionFlags {
        var loginRequired = false
        var launchPINRequired = false
        var profileRequired = false
        var signedOut = false
    }

    private static func sessionFlags(from data: Data) -> SessionFlags? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var flags = SessionFlags()
        flags.loginRequired = object["login_required"] as? Bool ?? false
        flags.launchPINRequired = object["launch_pin_required"] as? Bool ?? false
        flags.profileRequired = object["profile_required"] as? Bool ?? false
        flags.signedOut = object["signed_out"] as? Bool ?? false
        if let error = object["error"] as? String {
            if error == "login_required" { flags.loginRequired = true }
            if error == "locked" { flags.launchPINRequired = true }
            if error == "profile_required" { flags.profileRequired = true }
        }
        if flags.loginRequired || flags.launchPINRequired || flags.profileRequired || flags.signedOut {
            return flags
        }
        return flags
    }
}

private nonisolated struct SoulSyncEmptyAuthData: Decodable, Sendable {}
