import Foundation
import UserNotifications

nonisolated enum SoulSyncSessionCheckTrigger: Sendable, Equatable {
    case launch
    case foreground
    case requestsTab
    case adminAction
}

nonisolated enum SoulSyncReauthReason: String, Sendable, Equatable {
    case missingCookie
    case loginRequired
    case locked
    case signedOut
    case stepUpRequired
    case credentialsRejected
    case noStoredCredentials

    var shortMessage: String {
        switch self {
        case .missingCookie:
            String(localized: "The saved SoulSync session is missing.")
        case .loginRequired:
            String(localized: "SoulSync needs you to sign in again.")
        case .locked:
            String(localized: "SoulSync is locked and needs your PIN.")
        case .signedOut:
            String(localized: "SoulSync signed this device out.")
        case .stepUpRequired:
            String(localized: "SoulSync needs you to confirm it's you.")
        case .credentialsRejected:
            String(localized: "The saved SoulSync password or PIN was rejected.")
        case .noStoredCredentials:
            String(localized: "SoulSync needs a password or PIN to sign in again.")
        }
    }
}

nonisolated enum SoulSyncSessionHealth: Sendable, Equatable {
    case valid
    case expired(SoulSyncReauthReason)
    case unreachable
    case notRequired
}

nonisolated struct SoulSyncNeedsReauth: Sendable, Equatable {
    var reason: SoulSyncReauthReason
    var username: String
}

nonisolated enum SoulSyncSignInLink: Sendable {
    static let url = URL(string: "soulstream://soulsync/signin")!
    static let notificationID = "soulsync.session.reauth"

    static func matches(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "soulstream" || scheme == "minidisc" else {
            return false
        }
        let host = (url.host ?? "").lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        if host == "soulsync" && (path == "signin" || path.isEmpty) { return true }
        if host == "soulsync" && path.hasPrefix("signin") { return true }
        return false
    }
}

protocol SoulSyncNotificationScheduling: Sendable {
    func requestAuthorizationIfNeeded() async
    func postReauthNotification(reason: String) async
    func clearReauthNotifications() async
}

final class SoulSyncUserNotificationScheduler: SoulSyncNotificationScheduling, @unchecked Sendable {
    func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func postReauthNotification(reason: String) async {
        let content = UNMutableNotificationContent()
        content.title = "SoulSync sign-in needed"
        content.body = reason
        content.sound = .default
        content.userInfo = ["url": SoulSyncSignInLink.url.absoluteString]
        let request = UNNotificationRequest(
            identifier: SoulSyncSignInLink.notificationID,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    func clearReauthNotifications() async {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [SoulSyncSignInLink.notificationID])
        center.removePendingNotificationRequests(withIdentifiers: [SoulSyncSignInLink.notificationID])
    }
}
