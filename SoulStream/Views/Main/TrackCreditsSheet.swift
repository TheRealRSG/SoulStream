import SwiftUI

struct TrackCreditsSheet: View {
    let track: DisplayableSong
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(track.title).font(.headline)
                    if let artist = track.artist, !artist.isEmpty {
                        Text(artist).foregroundStyle(.secondary)
                    }
                }
                Section("Credits") {
                    ForEach(Array((track.credits ?? []).enumerated()), id: \.offset) { _, credit in
                        LabeledContent {
                            Text(credit.name).multilineTextAlignment(.trailing)
                        } label: {
                            Text(credit.subRole.map { "\(credit.role.capitalized) · \($0)" } ?? credit.role.capitalized)
                        }
                    }
                }
            }
            .navigationTitle("View Credits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.buttonStyle(.glass)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
