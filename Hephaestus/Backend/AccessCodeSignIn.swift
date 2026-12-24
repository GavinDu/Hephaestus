#if DEBUG
import Foundation
import Security

// Sign-in for test (Debug) builds. A free Apple team can't sign an app that
// uses Sign in with Apple, so a Debug build trades the server's access code
// for a session instead (POST /v1/auth/web, docs/AUTH.md in the generator).
// The code is shared like a password, so none of this is in Release builds.

/// The random key that says which account this device is. The server derives
/// the account from it, so whoever keeps the key keeps their games.
nonisolated enum AccessCodeDeviceKey {
    enum Lookup: Equatable {
        case found(String)
        case missing
        /// The Keychain didn't answer. Not the same as missing: a new key
        /// here would leave the person's games behind.
        case unavailable
    }

    private static let service = Bundle.main.bundleIdentifier ?? "Hephaestus"
    private static let account = "access-code-device-key"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// The server accepts 32 to 128 URL-safe characters.
    static func isValid(_ key: String) -> Bool {
        (32...128).contains(key.utf8.count) && key.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) ||
            (97...122).contains(byte) || byte == 45 || byte == 95
        }
    }

    static func make() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func load() -> Lookup {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(request as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data, let key = String(data: data, encoding: .utf8),
                  isValid(key) else { return .missing }
            return .found(key)
        case errSecItemNotFound:
            return .missing
        default:
            return .unavailable
        }
    }

    static func save(_ key: String) -> Bool {
        forget()
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func forget() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Why the server refused a code, from its fixed error codes. Its own
/// message text is never shown.
enum AccessCodeRejection: BackendRejection, Equatable {
    case switchedOff, wrongCode, tooManyAttempts, accountDeleted, badDeviceKey

    private struct Reply: Decodable { var error: String }

    static func from(status: Int, body: Data) -> AccessCodeRejection? {
        switch (try? JSONDecoder().decode(Reply.self, from: body))?.error {
        case "web_sign_in_off": return .switchedOff
        case "wrong_access_code": return .wrongCode
        case "too_many_attempts": return .tooManyAttempts
        case "account_deleted": return .accountDeleted
        case "invalid_device_key": return .badDeviceKey
        // A server from before code sign-in has no such route at all.
        default: return status == 404 ? .switchedOff : nil
        }
    }

    var message: String {
        switch self {
        case .switchedOff:
            "Code sign-in isn't on for this server yet. Set DQ_WEB_ACCESS_CODE (6 or more characters) in Replit, republish, then try again."
        case .wrongCode:
            "That access code isn't right. Check it and try again."
        case .tooManyAttempts:
            "Too many wrong codes. Wait 10 minutes, then try again."
        case .accountDeleted:
            "The account on this device was deleted. Sign in once more to start a new one."
        case .badDeviceKey:
            "This device needed a new sign-in key. Sign in once more."
        }
    }
}

/// One sign-in: this device's key, the exchange, then the saved session.
/// The access code itself is never stored or logged.
struct AccessCodeSignIn {
    enum Outcome: Equatable {
        case signedIn
        case failed(String)
    }

    static let keychainMessage = "Couldn't save the sign-in securely on this device. Unlock it and try again."

    var loadKey: @MainActor () -> AccessCodeDeviceKey.Lookup = AccessCodeDeviceKey.load
    var makeKey: @MainActor () -> String? = AccessCodeDeviceKey.make
    var saveKey: @MainActor (String) -> Bool = AccessCodeDeviceKey.save
    var forgetKey: @MainActor () -> Void = AccessCodeDeviceKey.forget
    /// Access code and device key in, session token out.
    var exchange: @MainActor (String, String) async throws -> String = { code, key in
        try await BackendAPI.shared.signInWithAccessCode(code, deviceKey: key).access_token
    }
    var saveSession: @MainActor (String) -> Bool = { BackendConfig.saveSessionToken($0) }

    func signIn(code raw: String) async -> Outcome {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return .failed("Enter the access code first.") }

        let key: String
        switch loadKey() {
        case .found(let kept):
            key = kept
        case .missing:
            // Keep the key before it is used, so an account never exists
            // that this device can't get back to.
            guard let new = makeKey(), saveKey(new) else { return .failed(Self.keychainMessage) }
            key = new
        case .unavailable:
            return .failed(Self.keychainMessage)
        }

        do {
            let token = try await exchange(code, key)
            return saveSession(token) ? .signedIn : .failed(Self.keychainMessage)
        } catch {
            if let refused = error as? AccessCodeRejection,
               refused == .accountDeleted || refused == .badDeviceKey {
                // Neither key can ever sign in again; the next try starts fresh.
                forgetKey()
            }
            return .failed(Self.message(for: error))
        }
    }

    static func message(for error: Error) -> String {
        if let refused = error as? AccessCodeRejection { return refused.message }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You're offline. Reconnect and try again."
            case .timedOut, .cannotConnectToHost, .cannotFindHost:
                return "The server isn't answering. Try again in a minute."
            default: break
            }
        }
        return "Sign-in didn't work. Try again in a minute."
    }

    /// A deleted account can't be signed in to again, so its key goes too.
    /// Leaves an account of any other kind alone.
    static func accountWasDeleted(_ userID: String, forgetKey: @MainActor () -> Void = AccessCodeDeviceKey.forget) {
        if userID.hasPrefix("web:") { forgetKey() }
    }

    /// Lets a UI test start signed out. Only against a fake backend.
    static func clearForUITestIfRequested() {
        guard BackendConfig.usesFakeBackend,
              ProcessInfo.processInfo.arguments.contains("--ui-test-clear-session") else { return }
        BackendConfig.clearSessionToken()
        AccessCodeDeviceKey.forget()
    }
}
#endif
