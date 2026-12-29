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

                    if session.role == .host, session.transport == .multipeer {
                        Section("Passenger QR Code") {
                            if let image = session.qrImage {
                                Image(uiImage: image)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: 240, maxHeight: 240)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            if session.showsAppPairingQR, let url = session.joinURL {
                                Text(url.absoluteString)
                                    .font(.soulStreamCaption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            } else if let url = session.browserJoinURL {
                                Text(url.absoluteString)
                                    .font(.soulStreamCaption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Text("The QR code opens a passenger web page in any phone’s browser, including Android. SoulStream guests can scan the same code with the in-app scanner.")
                                .font(.soulStreamCaption)
                                .foregroundStyle(.secondary)
                            Text("Passengers must be on the same Wi-Fi or your Personal Hotspot.")
                                .font(.soulStreamCaption)
                                .foregroundStyle(.secondary)
                            Toggle("Show SoulStream app pairing code", isOn: Binding(
                                get: { session.showsAppPairingQR },
                                set: { session.showsAppPairingQR = $0 }
                            ))
                        }

                        Section("Guest Page") {
                            LabeledContent("Server") {
                                Text(session.browserServerStatus ?? "Starting…")
                            }
                            if let address = session.lanAddress, let port = session.httpPort {
                                LabeledContent("Address") {
                                    Text("\(address):\(port)")
                                        .monospacedDigit()
                                }
                            }
                            if let label = session.lanInterfaceLabel {
                                LabeledContent("Network") { Text(label) }
                            }
                            if session.availableLANEndpoints.contains(where: { $0.kind == .wifi })
                                && session.availableLANEndpoints.contains(where: { $0.kind == .hotspot }) {
                                Toggle("Use Personal Hotspot address", isOn: Binding(
                                    get: { session.prefersHotspotAddress },
                                    set: { session.prefersHotspotAddress = $0 }
                                ))
                            }
                        }

                        Section("Optional Hotspot Wi-Fi Code") {
                            Text("iOS does not let apps read the Personal Hotspot password. If you want a second QR that joins the hotspot, type the network name and password yourself.")
                                .font(.soulStreamCaption)
                                .foregroundStyle(.secondary)
                            TextField("Hotspot name", text: Binding(
                                get: { session.hotspotSSID },
                                set: { session.hotspotSSID = $0 }
                            ))
                            .textInputAutocapitalization(.never)
                            SecureField("Hotspot password", text: Binding(
                                get: { session.hotspotPassword },
                                set: { session.hotspotPassword = $0 }
                            ))
                            if let image = session.wifiQRImage {
                                Image(uiImage: image)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: 180, maxHeight: 180)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }

                    if session.role == .host, !session.pendingGuests.isEmpty {
                        Section("Waiting for Approval") {
                            ForEach(session.pendingGuests) { guest in
                                HStack {
                                    Text(guest.displayName)
                                    if guest.isBrowserGuest {
                                        Text("Browser")
                                            .font(.soulStreamCaption)
                                            .foregroundStyle(.secondary)
                                    }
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
                                HStack {
                                    Text(guest.displayName)
                                    if guest.isBrowserGuest {
                                        Text("Browser")
                                            .font(.soulStreamCaption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Remove", role: .destructive) {
                                        session.removeGuest(guest)
                                    }
                                }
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
