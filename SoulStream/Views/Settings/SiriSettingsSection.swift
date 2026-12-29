import Intents
import SwiftUI
import UIKit

struct SiriSettingsSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var authorization = INSiriAuthorizationStatus.notDetermined
    @State private var siriAvailable = false

    var body: some View {
        Section {
            if siriAvailable {
                Button(action: configure) {
                    switch authorization {
                    case .authorized:
                        Label("Manage Siri Access", systemImage: "gearshape")
                    case .denied, .restricted:
                        Label("Open Settings", systemImage: "gearshape")
                    default:
                        Label("Enable Siri", systemImage: "waveform")
                    }
                }
                .accessibilityIdentifier("siri-authorization")
            } else {
                Text("Siri isn't available in this install.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("siri-unavailable")
            }
        } header: {
            Text("Siri")
        } footer: {
            if siriAvailable {
                Text("Allow Siri to search your SoulStream library and control music playback.")
                Text("You can revoke Siri access in iOS Settings.")
            } else {
                Text("This build is missing the Siri entitlement, so SoulStream cannot ask for Siri access.")
            }
        }
        .onAppear { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .accessibilityIdentifier("application-siri-section")
    }

    private func refresh() {
        siriAvailable = SiriAuthorization.isAvailable
        authorization = SiriAuthorization.currentStatus()
    }

    private func configure() {
        guard siriAvailable else { return }
        if authorization != .notDetermined {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } else {
            SoulStreamRequestSiriAuthorization { _ in
                Task { @MainActor in refresh() }
            }
        }
    }
}

/// `INPreferences` aborts when the Siri entitlement is missing. Status is read
/// only after `ProcessEntitlements.hasSiri` is true.
enum SiriAuthorization {
    static var isAvailable: Bool { ProcessEntitlements.hasSiri }

    static func currentStatus() -> INSiriAuthorizationStatus {
        guard isAvailable else { return .denied }
        return SoulStreamSiriAuthorizationStatus()
    }
}
