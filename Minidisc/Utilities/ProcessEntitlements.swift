import Foundation
import Intents

@_silgen_name("MinidiscSiriAuthorizationStatus")
nonisolated func MinidiscSiriAuthorizationStatus() -> INSiriAuthorizationStatus

@_silgen_name("MinidiscSiriEntitlementAvailable")
nonisolated func MinidiscSiriEntitlementAvailable() -> Bool

@_silgen_name("MinidiscRequestSiriAuthorization")
nonisolated func MinidiscRequestSiriAuthorization(_ handler: @escaping (INSiriAuthorizationStatus) -> Void)

@_silgen_name("MinidiscProcessHasEntitlement")
nonisolated func MinidiscProcessHasEntitlement(_ entitlement: NSString) -> Bool

/// Runtime checks for capabilities the free Personal Team install strips.
/// `INPreferences` aborts when `com.apple.developer.siri` is missing; the throw
/// comes from `dispatch_once`, so an Objective-C `@try` around the call cannot
/// keep Settings › Application alive. Probe the signed entitlements first.
nonisolated enum ProcessEntitlements {
    static var hasSiri: Bool { MinidiscSiriEntitlementAvailable() }

    static var hasGroupSession: Bool {
        MinidiscProcessHasEntitlement("com.apple.developer.group-session" as NSString)
    }

    static var hasCarPlayAudio: Bool {
        MinidiscProcessHasEntitlement("com.apple.developer.carplay-audio" as NSString)
    }

    /// MultipeerConnectivity uses Bluetooth. iOS kills the process if the
    /// always-usage description is missing from Info.plist.
    static var hasBluetoothAlwaysUsage: Bool {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") as? String else {
            return false
        }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
