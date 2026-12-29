import SwiftUI

struct RequestsTabView: View {
    @Environment(\.appContainer) private var container
    @State private var backend: Backend = .soulSync

    private enum Backend: String, CaseIterable, Identifiable {
        case soulSync, lidarr
        var id: String { rawValue }
        var title: String {
            switch self {
            case .soulSync: "SoulSync"
            case .lidarr: "Lidarr"
            }
        }
    }

    private var soulSyncConnected: Bool { container?.soulSyncSettings.isConnected == true }
    private var lidarrConnected: Bool { container?.lidarrSettings.isConnected == true }

    var body: some View {
        Group {
            if soulSyncConnected && lidarrConnected {
                VStack(spacing: 0) {
                    Picker("Requests backend", selection: $backend) {
                        ForEach(Backend.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding()
                    backendView
                }
            } else if soulSyncConnected {
                SoulSyncRequestsView()
            } else if lidarrConnected {
                LidarrLibraryView()
            } else {
                ContentUnavailableView {
                    Label("No Request Service", systemImage: "tray")
                } description: {
                    Text("Connect SoulSync or Lidarr in Settings to request music.")
                }
            }
        }
        .navigationTitle("Requests")
        .onAppear {
            if soulSyncConnected {
                backend = .soulSync
            } else if lidarrConnected {
                backend = .lidarr
            }
        }
    }

    @ViewBuilder
    private var backendView: some View {
        switch backend {
        case .soulSync:
            SoulSyncRequestsView()
        case .lidarr:
            LidarrLibraryView()
        }
    }
}
