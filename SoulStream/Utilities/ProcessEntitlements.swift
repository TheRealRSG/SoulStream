import Foundation
import Intents

@_silgen_name("SoulStreamSiriAuthorizationStatus")
nonisolated func SoulStreamSiriAuthorizationStatus() -> INSiriAuthorizationStatus

@_silgen_name("SoulStreamSiriEntitlementAvailable")
nonisolated func SoulStreamSiriEntitlementAvailable() -> Bool

@_silgen_name("SoulStreamRequestSiriAuthorization")
nonisolated func SoulStreamRequestSiriAuthorization(_ handler: @escaping (INSiriAuthorizationStatus) -> Void)

@_silgen_name("SoulStreamProcessHasEntitlement")
nonisolated func SoulStreamProcessHasEntitlement(_ entitlement: NSString) -> Bool

/// Runtime checks for capabilities the free Personal Team install strips.
/// `INPreferences` aborts when `com.apple.developer.siri` is missing; the throw
/// comes from `dispatch_once`, so an Objective-C `@try` around the call cannot
/// keep Settings › Application alive. Probe the signed entitlements first.
nonisolated enum ProcessEntitlements {
    static var hasSiri: Bool { SoulStreamSiriEntitlementAvailable() }

    static var hasGroupSession: Bool {
        SoulStreamProcessHasEntitlement("com.apple.developer.group-session" as NSString)
    }

    static var hasCarPlayAudio: Bool {
        SoulStreamProcessHasEntitlement("com.apple.developer.carplay-audio" as NSString)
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
