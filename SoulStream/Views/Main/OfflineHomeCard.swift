import SwiftUI

struct OfflineHomeCard: View {
    let isManual: Bool
    let songCount: Int
    let isLoading: Bool
    let onDisable: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if songCount > 0 {
                NavigationLink(value: HomeDestination.librarySongs) {
                    OfflineHomeStatus(isManual: isManual, songCount: songCount, isLoading: isLoading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Browse music available offline")
            } else {
                OfflineHomeStatus(isManual: isManual, songCount: songCount, isLoading: isLoading)
            }

            if isManual {
                Divider().padding(.horizontal, SoulStreamSpacing.l)
                Button(action: onDisable) {
                    Text("Turn Off Offline Mode")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.soulStreamAccent)
                .padding(.horizontal, SoulStreamSpacing.l)
                .padding(.vertical, SoulStreamSpacing.xs)
                .accessibilityIdentifier("home.offline.disable")
            }
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: SoulStreamCornerRadius.hero))
        .accessibilityIdentifier("home.offline.card")
    }
}

private struct OfflineHomeStatus: View {
    let isManual: Bool
    let songCount: Int
    let isLoading: Bool

    var body: some View {
        HStack(spacing: SoulStreamSpacing.m) {
            Image(systemName: "wifi.slash")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.soulStreamAccent)
                .frame(width: 44, height: 44)
                .background(Color.soulStreamAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: SoulStreamCornerRadius.large))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                Text(isManual ? LocalizedStringKey("Offline Mode") : LocalizedStringKey("You're Offline"))
                    .font(.headline)
                    .foregroundStyle(.primary)
                Group {
                    if isLoading && songCount == 0 {
                        Text("Loading…")
                    } else if songCount > 0 {
                        Text("\(songCount) songs available offline")
                    } else {
                        Text("No music saved on this device.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if songCount > 0 {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(SoulStreamSpacing.l)
        .contentShape(Rectangle())
    }
}
