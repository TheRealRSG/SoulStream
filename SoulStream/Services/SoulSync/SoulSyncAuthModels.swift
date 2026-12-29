import Foundation

/// Username/password body for `POST /api/auth/login`. Username is the profile name.
nonisolated struct SoulSyncLoginRequest: Encodable, Sendable, Equatable {
    let username: String
    let password: String
}

nonisolated struct SoulSyncLaunchPINRequest: Encodable, Sendable, Equatable {
    let pin: String
}

nonisolated struct SoulSyncProfileSelectRequest: Encodable, Sendable, Equatable {
    let profileId: Int
    let pin: String?
    let password: String?

    enum CodingKeys: String, CodingKey {
        case profileId = "profile_id"
        case pin, password
    }
}

nonisolated struct SoulSyncReauthRequest: Encodable, Sendable, Equatable {
    let password: String?
    let pin: String?
}

nonisolated struct SoulSyncAPIKeyCreateRequest: Encodable, Sendable, Equatable {
    let label: String
    let scope: String
}

nonisolated struct SoulSyncLoginProfile: Decodable, Sendable, Equatable {
    let id: Int
    let name: String
    let isAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case id, name
        case isAdmin = "is_admin"
    }

    init(id: Int, name: String, isAdmin: Bool) {
        self.id = id
        self.name = name
        self.isAdmin = isAdmin
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = SoulSyncJSON.int(container, forKey: .id) ?? 0
        name = SoulSyncJSON.string(container, forKey: .name) ?? ""
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .isAdmin) {
            isAdmin = flag
        } else if let number = SoulSyncJSON.int(container, forKey: .isAdmin) {
            isAdmin = number != 0
        } else {
            isAdmin = id == 1
        }
    }
}

nonisolated struct SoulSyncLoginResponse: Decodable, Sendable, Equatable {
    let success: Bool
    let error: String?
    let profile: SoulSyncLoginProfile?

    enum CodingKeys: String, CodingKey {
        case success, error, message, profile
    }

    init(success: Bool, error: String?, profile: SoulSyncLoginProfile?) {
        self.success = success
        self.error = error
        self.profile = profile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? false
        if let text = try? container.decodeIfPresent(String.self, forKey: .error) {
            error = text
        } else {
            error = try container.decodeIfPresent(String.self, forKey: .message)
        }
        profile = try container.decodeIfPresent(SoulSyncLoginProfile.self, forKey: .profile)
    }
}

nonisolated struct SoulSyncCurrentProfileResponse: Decodable, Sendable, Equatable {
    let success: Bool
    let error: String?
    let loginRequired: Bool
    let launchPINRequired: Bool
    let loginMode: Bool
    let profile: SoulSyncLoginProfile?

    enum CodingKeys: String, CodingKey {
        case success, error, profile
        case loginRequired = "login_required"
        case launchPINRequired = "launch_pin_required"
        case loginMode = "login_mode"
    }

    init(
        success: Bool,
        error: String? = nil,
        loginRequired: Bool = false,
        launchPINRequired: Bool = false,
        loginMode: Bool = false,
        profile: SoulSyncLoginProfile? = nil
    ) {
        self.success = success
        self.error = error
        self.loginRequired = loginRequired
        self.launchPINRequired = launchPINRequired
        self.loginMode = loginMode
        self.profile = profile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? false
        error = try container.decodeIfPresent(String.self, forKey: .error)
        loginRequired = try container.decodeIfPresent(Bool.self, forKey: .loginRequired) ?? false
        launchPINRequired = try container.decodeIfPresent(Bool.self, forKey: .launchPINRequired) ?? false
        loginMode = try container.decodeIfPresent(Bool.self, forKey: .loginMode) ?? false
        profile = try container.decodeIfPresent(SoulSyncLoginProfile.self, forKey: .profile)
    }
}

nonisolated struct SoulSyncProfileListResponse: Decodable, Sendable {
    let success: Bool
    let profiles: [SoulSyncLoginProfile]
}

nonisolated struct SoulSyncPINVerifyResponse: Decodable, Sendable, Equatable {
    let success: Bool
    let error: String?
    let profileRequired: Bool

    enum CodingKeys: String, CodingKey {
        case success, error
        case profileRequired = "profile_required"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? false
        error = try container.decodeIfPresent(String.self, forKey: .error)
        profileRequired = try container.decodeIfPresent(Bool.self, forKey: .profileRequired) ?? false
    }
}

nonisolated struct SoulSyncReauthStatus: Decodable, Sendable, Equatable {
    let success: Bool
    let needed: Bool
    let fresh: Bool
    let methods: [String]
}

nonisolated struct SoulSyncCreatedAPIKey: Decodable, Sendable, Equatable {
    let key: String
    let id: String
    let label: String
    let keyPrefix: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case key, id, label, scope
        case keyPrefix = "key_prefix"
    }

    init(key: String, id: String, label: String, keyPrefix: String? = nil, scope: String? = nil) {
        self.key = key
        self.id = id
        self.label = label
        self.keyPrefix = keyPrefix
        self.scope = scope
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else if let number = try? container.decode(Int.self, forKey: .id) {
            id = String(number)
        } else {
            id = ""
        }
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        keyPrefix = try container.decodeIfPresent(String.self, forKey: .keyPrefix)
        scope = try container.decodeIfPresent(String.self, forKey: .scope)
    }

    /// Settings › System › API mints `sk_` keys and returns them once, inside the v1 envelope.
    static func decode(from data: Data) throws -> SoulSyncCreatedAPIKey {
        if let envelope = try? JSONDecoder().decode(SoulSyncEnvelope<SoulSyncCreatedAPIKey>.self, from: data),
           let payload = envelope.data,
           !payload.key.isEmpty {
            return payload
        }
        if let direct = try? JSONDecoder().decode(SoulSyncCreatedAPIKey.self, from: data),
           !direct.key.isEmpty {
            return direct
        }
        throw SoulSyncError.decoding("SoulSync did not return the new API key.")
    }
}

nonisolated struct SoulSyncListedAPIKey: Decodable, Sendable, Equatable {
    let id: String
    let label: String
    let keyPrefix: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case id, label, scope
        case keyPrefix = "key_prefix"
    }
}

nonisolated struct SoulSyncAPIKeyListData: Decodable, Sendable {
    let keys: [SoulSyncListedAPIKey]
}

/// Login secrets kept in the Keychain. Never written to UserDefaults or logs.
nonisolated struct SoulSyncLoginCredentials: Codable, Sendable, Equatable {
    var username: String
    var password: String
    var launchPIN: String

    enum CodingKeys: String, CodingKey {
        case username, password, launchPIN
        case launchPin = "launch_pin"
        case pin
    }

    init(username: String, password: String, launchPIN: String) {
        self.username = username
        self.password = password
        self.launchPIN = launchPIN
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try container.decodeIfPresent(String.self, forKey: .password) ?? ""
        launchPIN = try container.decodeIfPresent(String.self, forKey: .launchPIN)
            ?? container.decodeIfPresent(String.self, forKey: .launchPin)
            ?? container.decodeIfPresent(String.self, forKey: .pin)
            ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(username, forKey: .username)
        try container.encode(password, forKey: .password)
        try container.encode(launchPIN, forKey: .launchPIN)
    }
}

nonisolated struct SoulSyncSignedInProfile: Codable, Sendable, Equatable {
    var id: Int
    var name: String
    var isAdmin: Bool
}

nonisolated enum SoulSyncAuthProbe: Sendable, Equatable {
    case open
    case loginRequired
    case launchPINRequired
    case signedIn(SoulSyncSignedInProfile)
}
