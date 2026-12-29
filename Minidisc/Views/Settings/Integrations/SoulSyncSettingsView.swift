import SwiftUI
import OSLog

struct SoulSyncSettingsView: View {
    @Environment(\.appContainer) private var container

    @State private var urlInput = ""
    @State private var apiKeyInput = ""
    @State private var headerRows: [CustomHeaderEntry] = []
    @State private var isTesting = false
    @State private var testResult: TestResult?
    @State private var status: SoulSyncSystemStatus?
    @State private var showDisconnectAlert = false
    @State private var didLoad = false

    private enum TestResult: Equatable {
        case success
        case failure(String)
    }

    private var settings: SoulSyncSettings? { container?.soulSyncSettings }
    private var isConnected: Bool { settings?.isConnected == true }

    var body: some View {
        Form {
            aboutSection
            connectionSection
            headersSection
            if isConnected {
                statusSection
            }
        }
        .navigationTitle("SoulSync")
        .navigationBarTitleDisplayModeInline()
        .task {
            guard !didLoad else { return }
            didLoad = true
            urlInput = settings?.baseURL ?? ""
            if let creds = await settings?.currentCredentials() {
                apiKeyInput = creds.apiKey
                headerRows = creds.headers.map { CustomHeaderEntry(key: $0.key, value: $0.value) }
            }
            if isConnected { await refreshStatus() }
        }
    }

    private var aboutSection: some View {
        Section {
            Text("SoulSync searches external catalogs and downloads requested music into your library. Connect it to request tracks from SoulStream.")
                .font(.minidiscCaption)
                .foregroundStyle(.secondary)
            Link("Learn about SoulSync →", destination: URL(string: "https://github.com/Nezreka/SoulSync")!)
                .font(.minidiscCaption)
        }
    }

    private var connectionSection: some View {
        Section {
            TextField("", text: $urlInput, prompt: Text(verbatim: "http://nas.local:8008"))
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .accessibilityIdentifier("soulsync.settings.url")
            SecureField("API key", text: $apiKeyInput)
                .textContentType(.password)
                .autocorrectionDisabled()
                .accessibilityIdentifier("soulsync.settings.api-key")

            Button {
                Task { await testAndSave() }
            } label: {
                HStack {
                    Text(isConnected ? "Test and Update" : "Connect")
                    if isTesting {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(!canConnect || isTesting)
            .accessibilityIdentifier("soulsync.settings.connect")

            if let testResult {
                switch testResult {
                case .success:
                    Label("Connected.", systemImage: "checkmark.circle")
                        .font(.minidiscCaption)
                        .foregroundStyle(.green)
                case .failure(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.minidiscCaption)
                        .foregroundStyle(.orange)
                }
            }
        } header: {
            Text("Instance")
        } footer: {
            Text("Create an API key in SoulSync under Settings › System › API. SoulStream sends the key in the Authorization and X-API-Key headers, never as a URL query.")
        }
    }

    private var headersSection: some View {
        Section {
            DisclosureGroup("Custom Headers") {
                ForEach($headerRows) { $row in
                    CustomHeaderRowView(
                        key: $row.key,
                        value: $row.value,
                        onRemove: { headerRows.removeAll { $0.id == row.id } }
                    )
                }
                Button {
                    headerRows.append(CustomHeaderEntry())
                } label: {
                    Label("Add Header", systemImage: "plus")
                }
            }
        } footer: {
            Text("Optional headers sent with every request. Use them if SoulSync is behind a reverse proxy.")
        }
    }

    private var statusSection: some View {
        Section {
            if let status {
                if let uptime = status.uptime, !uptime.isEmpty {
                    LabeledContent("Uptime") { Text(uptime) }
                }
                if let services = status.services, !services.isEmpty {
                    ForEach(services.keys.sorted(), id: \.self) { name in
                        LabeledContent(name.capitalized) {
                            Text(services[name] == true ? "Online" : "Offline")
                                .foregroundStyle(services[name] == true ? .green : .secondary)
                        }
                    }
                }
            }
            Button("Disconnect", role: .destructive) { showDisconnectAlert = true }
        } header: {
            Text("Status")
        }
        .alert("Disconnect SoulSync?", isPresented: $showDisconnectAlert) {
            Button("Disconnect", role: .destructive) { Task { await disconnect() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("SoulStream forgets the address and the API key. Your SoulSync instance is not changed.")
        }
    }

    private var canConnect: Bool {
        !urlInput.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func testAndSave() async {
        guard let settings else { return }
        isTesting = true
        testResult = nil
        defer { isTesting = false }

        let url = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let headers = headersDict()
        guard let client = SoulSyncClient(urlString: url, apiKey: key, headers: headers) else {
            testResult = .failure(String(localized: "That does not look like a valid address."))
            return
        }

        do {
            let fetchedStatus = try await client.systemStatus()
            try await settings.connect(baseURL: url, apiKey: key, headers: headers)
            status = fetchedStatus
            testResult = .success
        } catch let error as SoulSyncError {
            Logger.integrations.warning("[SOULSYNC-TEST] failed: \(String(describing: error), privacy: .public)")
            testResult = .failure(message(for: error))
        } catch {
            Logger.integrations.warning("[SOULSYNC-TEST] failed: \(error, privacy: .public)")
            testResult = .failure(error.localizedDescription)
        }
    }

    private func refreshStatus() async {
        guard let client = await settings?.makeClient() else { return }
        status = try? await client.systemStatus()
    }

    private func disconnect() async {
        await settings?.disconnect()
        apiKeyInput = ""
        headerRows = []
        status = nil
        testResult = nil
    }

    private func headersDict() -> [String: String] {
        var result: [String: String] = [:]
        for row in headerRows {
            let name = row.key.trimmingCharacters(in: .whitespaces)
            let value = row.value.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty,
                  HeaderValidator.isValidName(name), HeaderValidator.isValidValue(value) else { continue }
            result[name] = value
        }
        return result
    }

    private func message(for error: SoulSyncError) -> String {
        switch error {
        case .unauthorized:
            return String(localized: "The API key was rejected.")
        case .htmlResponse:
            return String(localized: "The server returned a web page, not SoulSync data. A reverse proxy is probably blocking the request.")
        case .offline: return UserFacingError.noNetwork.displayMessage
        case .cancelled:
            return String(localized: "The request was cancelled.")
        case .badURL:
            return String(localized: "That does not look like a valid address.")
        case .api(_, let message):
            return message
        case .transport, .decoding:
            return error.userMessage
        }
    }
}
