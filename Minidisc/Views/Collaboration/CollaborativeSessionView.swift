import SwiftUI

struct CollaborativeSessionView: View {
    @Environment(\.appContainer) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var showScanner = false

    private var session: CollaborativeSessionService? { container?.collaborativeSession }

    var body: some View {
        NavigationStack {
            List {
                if let session {
                    Section {
                        LabeledContent("Status") {
                            Text(session.statusMessage ?? (session.isActive ? "Active" : "Idle"))
                        }
                        LabeledContent("Role") { Text(session.role.rawValue.capitalized) }
                        if session.role == .host {
                            LabeledContent("PIN") { Text(session.pairingPIN).monospacedDigit() }
                        }
                    }

                    if session.role == .host, let image = session.qrImage {
                        Section("Passenger QR Code") {
                            Image(uiImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 240, maxHeight: 240)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                            if let url = session.joinURL {
                                Text(url.absoluteString)
                                    .font(.minidiscCaption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Text("A passenger can scan this code with the Camera app or SoulStream. The phones pair over peer-to-peer Wi-Fi and Bluetooth, even in a car with no router.")
                                .font(.minidiscCaption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if session.role == .host, !session.pendingGuests.isEmpty {
                        Section("Waiting for Approval") {
                            ForEach(session.pendingGuests) { guest in
                                HStack {
                                    Text(guest.displayName)
                                    Spacer()
                                    Button("Approve") { session.approveGuest(guest) }
                                    Button("Decline", role: .destructive) { session.rejectGuest(guest) }
                                }
                            }
                        }
                    }

                    if session.role == .host, !session.connectedGuests.isEmpty {
                        Section("Connected") {
                            ForEach(session.connectedGuests) { guest in
                                Text(guest.displayName)
                            }
                        }
                    }

                    Section("Host") {
                        Button("Start Passenger Session", systemImage: "qrcode") {
                            session.startLocalHostSession()
                        }
                        Button("Start SharePlay", systemImage: "person.2.wave.2") {
                            Task { await session.startSharePlaySession() }
                        }
                        Toggle("Auto-approve passengers", isOn: Binding(
                            get: { session.autoApproveGuests },
                            set: { session.autoApproveGuests = $0 }
                        ))
                        Toggle("Allow guest playback controls", isOn: Binding(
                            get: { session.allowsGuestControls },
                            set: { session.allowsGuestControls = $0 }
                        ))
                    }

                    Section("Join") {
                        Button("Scan QR Code", systemImage: "qrcode.viewfinder") {
                            showScanner = true
                        }
                    }

                    if session.isActive {
                        Section {
                            Button("End Session", role: .destructive) {
                                session.stopSession()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Listen Together")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerView { value in
                    showScanner = false
                    if let url = URL(string: value) {
                        session?.handleOpenURL(url)
                    }
                }
            }
        }
    }
}
