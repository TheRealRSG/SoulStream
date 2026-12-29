import SwiftUI
import UIKit

struct OnboardingWelcomeView: View {
    let onServerConnected: () -> Void
    let onLocalFiles: () -> Void

    @Environment(\.appContainer) private var container
    @State private var viewModel: OnboardingViewModel?
    @State private var showingServerForm = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            SoulStreamColors.backgroundPrimary.ignoresSafeArea()

            GeometryReader { geometry in
                ScrollView {
                    welcomeContent
                        .frame(minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear {
            guard viewModel == nil, let container else { return }
            viewModel = OnboardingViewModel(serverService: container.serverService)
            appeared = true
        }
        .onChange(of: container?.serverState.activeServer != nil) { _, connected in
            if connected { showingServerForm = false }
        }
        .sheet(isPresented: $showingServerForm, onDismiss: {
            if container?.serverState.activeServer != nil { onServerConnected() }
        }) {
            if let viewModel {
                NavigationStack { ServerFormView(viewModel: viewModel) }
            }
        }
    }

    private var welcomeContent: some View {
        VStack(spacing: 0) {
            Spacer(minLength: SoulStreamSpacing.xl)

            Image("SoulStreamLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 180, height: 180)
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared ? 1 : 0.7)
                .animation(.spring(duration: 0.6, bounce: 0.4), value: appeared)
                .accessibilityHidden(true)

            Spacer().frame(height: SoulStreamSpacing.xxxxl)

            VStack(spacing: SoulStreamSpacing.m) {
                Text("Your music.\nYour rules.")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(SoulStreamColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(4)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 24)
                    .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.05), value: appeared)

                Text("Listen to your own music, from Files or your server.\nNo subscription required.", tableName: "LocalMusic")
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(SoulStreamColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 24)
                    .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.1), value: appeared)
            }
            .padding(.horizontal, SoulStreamSpacing.xxxl)

            Spacer(minLength: SoulStreamSpacing.xl)

            Button {
                triggerHaptic()
                onLocalFiles()
            } label: {
                Text("Use Local Files", tableName: "LocalMusic")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(SoulStreamColors.accent)
            .accessibilityIdentifier("onboarding.localFiles")
            .padding(.horizontal, SoulStreamSpacing.xxxl)
            .padding(.bottom, SoulStreamSpacing.m)

            getStartedButton
                .padding(.horizontal, SoulStreamSpacing.xxxl)
                .padding(.bottom, SoulStreamSpacing.xxxl)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 30)
                .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.2), value: appeared)
        }
    }

    private var getStartedButton: some View {
        Button {
            triggerHaptic()
            showingServerForm = true
        } label: {
            Text("Connect a Server", tableName: "LocalMusic")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(SoulStreamColors.accent)
        .disabled(viewModel == nil)
        .accessibilityIdentifier("onboarding.connectServer")
    }

    private func triggerHaptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
