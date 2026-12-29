import Foundation
import Intents

@_silgen_name("MinidiscSiriAuthorizationStatus")
nonisolated func MinidiscSiriAuthorizationStatus() -> INSiriAuthorizationStatus

@_silgen_name("MinidiscSiriEntitlementAvailable")
nonisolated func MinidiscSiriEntitlementAvailable() -> Bool

@_silgen_name("MinidiscRequestSiriAuthorization")
nonisolated func MinidiscRequestSiriAuthorization(_ handler: @escaping (INSiriAuthorizationStatus) -> Void)

/// Siri entitlement probe. `INPreferences` throws an Objective-C exception when
/// the signed app is missing `com.apple.developer.siri`, which is true of the
/// device install recipe that only keeps the keychain access group.
nonisolated enum ProcessEntitlements {
    static var hasSiri: Bool { MinidiscSiriEntitlementAvailable() }
}
