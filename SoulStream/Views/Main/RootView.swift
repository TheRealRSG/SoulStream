import SwiftUI

struct RootView: View {
    @Environment(\.appContainer) private var container
    @AppStorage("onboardingComplete") private var onboardingComplete = false

    @AppStorage("minidisc.localMusicEnabled") private var localMusicEnabled = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .onOpenURL { url in
                if container?.soulSyncSettings.handleOpenURL(url) == true { return }
                container?.collaborativeSession.handleOpenURL(url)
            }
            .sheet(isPresented: Binding(
                get: { container?.soulSyncSettings.presentSignInSheet == true },
                set: { presented in
                    container?.soulSyncSettings.presentSignInSheet = presented
                }
            )) {
                NavigationStack {
                    SoulSyncSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") { container?.soulSyncSettings.presentSignInSheet = false }
                            }
                        }
                }
            }
            .sheet(isPresented: Binding(
                get: { container?.collaborativeSession.isPresentingGuestExperience == true },
                set: { presented in
                    if !presented { container?.collaborativeSession.dismissGuestExperience() }
                }
            )) {
                GuestSessionView()
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, let library = container?.localMusic else { return }
                while !Task.isCancelled {
                    await library.refresh()
                    do { try await Task.sleep(for: .seconds(30)) } catch { break }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .soulSyncOpenSignIn)) { _ in
                container?.soulSyncSettings.openSignInFromDeepLink()
            }
    }

    @ViewBuilder private var content: some View {
        if let serverState = container?.serverState {
            if serverState.isLoadingPersistedState {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if (serverState.activeServer != nil && onboardingComplete) || localMusicEnabled {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
    }
}
