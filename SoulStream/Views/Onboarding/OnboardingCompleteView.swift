import SwiftUI

struct OnboardingCompleteView: View {
    let onComplete: () -> Void

    @State private var appeared = false
    @State private var transitioning = false

    var body: some View {
        ZStack {
            SoulStreamColors.backgroundPrimary.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(SoulStreamColors.accent)
                    .scaleEffect(appeared ? 1 : 0.3)
                    .opacity(appeared ? 1 : 0)
                    .animation(.spring(duration: 0.6, bounce: 0.4), value: appeared)

                Spacer().frame(height: SoulStreamSpacing.xxxxl)

                VStack(spacing: SoulStreamSpacing.m) {
                    Text("You're all set.")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(SoulStreamColors.textPrimary)
                        .multilineTextAlignment(.center)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 24)
                        .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.2), value: appeared)

                    Text("Your library is waiting.\nTime to press play.")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(SoulStreamColors.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 24)
                        .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.3), value: appeared)

                    Text("You can adjust everything anytime in Settings.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(SoulStreamColors.textTertiary)
                        .multilineTextAlignment(.center)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 24)
                        .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.4), value: appeared)
                }
                .padding(.horizontal, SoulStreamSpacing.xxxl)

                Spacer()

                Button {
                    startTransition()
                } label: {
                    Text("Start Listening")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(SoulStreamColors.accent)
                .padding(.horizontal, SoulStreamSpacing.xxxl)
                .padding(.bottom, SoulStreamSpacing.xxxl)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 30)
                .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.5), value: appeared)
            }

            Color.black
                .ignoresSafeArea()
                .opacity(transitioning ? 1 : 0)
                .animation(.easeInOut(duration: 0.4), value: transitioning)
                .allowsHitTesting(false)
        }
        .onAppear { appeared = true }
    }

    private func startTransition() {
        transitioning = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            onComplete()
        }
    }
}
