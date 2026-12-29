import SwiftUI
import OSLog

struct SoulSyncSettingsView: View {
    @Environment(\.appContainer) private var container

    @State private var urlInput = ""
    @State private var apiKeyInput = ""
    @State private var usernameInput = ""
    @State private var passwordInput = ""
    @State private var pinInput = ""
    @State private var headerRows: [CustomHeaderEntry] = []
    @State private var isTesting = false
    @State private var isSigningIn = false
    @State private var testResult: TestResult?
    @State private var signInResult: TestResult?
    @State private var status: SoulSyncSystemStatus?
    @State private var showDisconnectAlert = false
    @State private var showSignOutAlert = false
    @State private var didLoad = false

    private enum TestResult: Equatable {
        case success
        case failure(String)
    }

    private var settings: SoulSyncSettings? { container?.soulSyncSettings }
    private var isConnected: Bool { settings?.isConnected == true }
    private var isSignedIn: Bool { settings?.isSignedIn == true }

    var body: some View {
        Form {
            if let needsReauth = settings?.needsReauth {
                Section {
                    SoulSyncReauthBanner(reason: needsReauth.reason.shortMessage) {
                        if !needsReauth.username.isEmpty {
                            usernameInput = needsReauth.username
                        }
                    }
                }
            }
            aboutSection
            signInSection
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
            if let login = await settings?.currentLogin() {
                usernameInput = login.username
            }
            if let prefill = settings?.needsReauth?.username, !prefill.isEmpty {
                usernameInput = prefill
            }
            if isConnected { await refreshStatus() }
        }
    }

    private var aboutSection: some View {
        Section {
            Text("SoulSync searches external catalogs and downloads requested music into your library. Connect it to request tracks from SoulStream.")
                .font(.soulStreamCaption)
                .foregroundStyle(.secondary)
            Link("Learn about SoulSync →", destination: URL(string: "https://github.com/Nezreka/SoulSync")!)
                .font(.soulStreamCaption)
        }
    }

    private var signInSection: some View {
        Section {
            if isSignedIn, let settings {
                LabeledContent("Signed in") {
                    Text(settings.signedInName.isEmpty ? "SoulSync" : settings.signedInName)
                }
                if settings.signedInIsAdmin {
                    LabeledContent("Role") { Text("Admin") }
                }
                Button("Sign Out", role: .destructive) { showSignOutAlert = true }
                    .accessibilityIdentifier("soulsync.settings.sign-out")
            } else {
                TextField("Username", text: $usernameInput)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("soulsync.settings.username")
                SecureField("Password", text: $passwordInput)
                    .textContentType(.password)
                    .accessibilityIdentifier("soulsync.settings.password")
                SecureField("Launch PIN (if required)", text: $pinInput)
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("soulsync.settings.pin")

                Button {
                    Task { await signIn() }
                } label: {
                    HStack {
                        Text("Sign in to SoulSync")
                        if isSigningIn {
                            Spacer()
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(!canSignIn || isSigningIn)
                .accessibilityIdentifier("soulsync.settings.sign-in")
            }

            if let signInResult {
                switch signInResult {
                case .success:
                    Label("Signed in.", systemImage: "checkmark.circle")
                        .font(.soulStreamCaption)
                        .foregroundStyle(.green)
                case .failure(let message):
                    SoulSyncExpandableMessage(text: message)
                }
            }
        } header: {
            Text("Account")
        } footer: {
            Text("Sign in with the same username and password as the SoulSync web UI. If the server uses a launch PIN instead of Require login, enter that PIN. SoulStream stores the login in the Keychain and uses the session for admin actions the API key cannot do.")
        }
        .alert("Sign out of SoulSync?", isPresented: $showSignOutAlert) {
            if settings?.apiKeyAutoCreated == true {
                Button("Sign Out and Remove Key", role: .destructive) {
                    Task { await signOut(removeAutoCreatedKey: true) }
                }
                Button("Sign Out, Keep Key") {
                    Task { await signOut(removeAutoCreatedKey: false) }
                }
            } else {
                Button("Sign Out", role: .destructive) {
                    Task { await signOut(removeAutoCreatedKey: false) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if settings?.apiKeyAutoCreated == true {
                Text("This clears the saved password and session. The API key SoulStream created can stay on this device or be removed from the device only. The key is not revoked on the server.")
            } else {
                Text("This clears the saved password and session. A manually entered API key stays on this device.")
            }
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
                        .font(.soulStreamCaption)
                        .foregroundStyle(.green)
                case .failure(let message):
                    SoulSyncExpandableMessage(text: message)
                }
            }
        } header: {
            Text("Instance")
        } footer: {
            Text("Create an API key in SoulSync under Settings › System › API, or sign in above and SoulStream will mint one. The key is sent in the Authorization and X-API-Key headers, never as a URL query.")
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
            Text("SoulStream forgets the address, the API key, and the saved login. Your SoulSync instance is not changed.")
        }
    }

    private var canConnect: Bool {
        !urlInput.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var canSignIn: Bool {
        let hasURL = !urlInput.trimmingCharacters(in: .whitespaces).isEmpty
        let hasPasswordLogin = !usernameInput.trimmingCharacters(in: .whitespaces).isEmpty
            && !passwordInput.isEmpty
        let hasPIN = !pinInput.isEmpty
        return hasURL && (hasPasswordLogin || hasPIN)
    }

    private func signIn() async {
        guard let settings else { return }
        isSigningIn = true
        signInResult = nil
        defer { isSigningIn = false }

        do {
            try await settings.signIn(
                baseURL: urlInput,
                username: usernameInput,
                password: passwordInput,
                launchPIN: pinInput,
                headers: headersDict()
            )
            passwordInput = ""
            pinInput = ""
            if let creds = await settings.currentCredentials() {
                apiKeyInput = creds.apiKey
            }
            signInResult = .success
            await refreshStatus()
        } catch let error as SoulSyncError {
            Logger.integrations.warning("[SOULSYNC-LOGIN] failed: \(error.userMessage, privacy: .public)")
            signInResult = .failure(message(for: error))
        } catch {
            signInResult = .failure(error.localizedDescription)
        }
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
            Logger.integrations.warning("[SOULSYNC-TEST] failed: \(error.userMessage, privacy: .public)")
            testResult = .failure(message(for: error))
        } catch {
            Logger.integrations.warning("[SOULSYNC-TEST] failed: \(error.localizedDescription, privacy: .public)")
            testResult = .failure(error.localizedDescription)
        }
    }

    private func refreshStatus() async {
        guard let client = await settings?.makeClient() else { return }
        status = try? await client.systemStatus()
    }

    private func signOut(removeAutoCreatedKey: Bool) async {
        await settings?.signOut(removeAutoCreatedKey: removeAutoCreatedKey)
        passwordInput = ""
        pinInput = ""
        if removeAutoCreatedKey {
            apiKeyInput = await settings?.currentCredentials()?.apiKey ?? ""
        }
        signInResult = nil
        if settings?.isConnected != true {
            status = nil
        }
    }

    private func disconnect() async {
        await settings?.disconnect()
        apiKeyInput = ""
        usernameInput = ""
        passwordInput = ""
        pinInput = ""
        headerRows = []
        status = nil
        testResult = nil
        signInResult = nil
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
            return String(localized: "The username, password, PIN, or API key was rejected.")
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
