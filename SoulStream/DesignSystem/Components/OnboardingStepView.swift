import SwiftUI

struct OnboardingStepView<Content: View>: View {
    let icon: String
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let stepIndex: Int
    let totalSteps: Int
    let onSkip: () -> Void
    let onContinue: () -> Void
    @ViewBuilder let content: () -> Content

    private var continueLabel: String {
        stepIndex == totalSteps - 1 ? "Done" : "Continue"
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .background(SoulStreamColors.backgroundPrimary)
            content()
                .safeAreaInset(edge: .bottom) {
                    bottomActions
                }
        }
    }

    private var headerView: some View {
        VStack(spacing: SoulStreamSpacing.m) {
            ZStack {
                Circle()
                    .fill(SoulStreamColors.accentBackground)
                    .frame(width: 60, height: 60)
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(SoulStreamColors.accent)
            }

            VStack(spacing: SoulStreamSpacing.xs) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(SoulStreamColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(SoulStreamColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            .padding(.horizontal, SoulStreamSpacing.xxxl)

            progressDots
        }
        .padding(.top, SoulStreamSpacing.xxl)
        .padding(.bottom, SoulStreamSpacing.l)
    }

    private var progressDots: some View {
        HStack(spacing: SoulStreamSpacing.s) {
            ForEach(0..<totalSteps, id: \.self) { i in
                Capsule()
                    .fill(i == stepIndex ? SoulStreamColors.accent : Color.secondary.opacity(0.3))
                    .frame(width: i == stepIndex ? 20 : 6, height: 6)
                    .animation(.easeInOut(duration: 0.25), value: stepIndex)
            }
        }
    }

    private var bottomActions: some View {
        VStack(spacing: SoulStreamSpacing.m) {
            Button(action: onContinue) {
                Text(continueLabel)
                    .font(.system(.body, design: .default, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(SoulStreamColors.accent)

            Button("Skip", action: onSkip)
                .font(.subheadline)
                .foregroundStyle(SoulStreamColors.textSecondary)
        }
        .padding(.horizontal, SoulStreamSpacing.xxxl)
        .padding(.top, SoulStreamSpacing.l)
        .padding(.bottom, SoulStreamSpacing.xxl)
        .background(.regularMaterial)
    }
}
