import Foundation
import CryptoKit
import Security

extension Notification.Name {
    /// No token or account details are included in this notification.
    static let hephaestusBackendSessionDidChange =
        Notification.Name("HephaestusBackendSessionDidChange")
}

/// Backend configuration for the Hephaestus iOS app.
///
/// Base URL for the Game IR package and game-generation APIs.
enum BackendConfig {
    /// Production backend (Replit deployment).
    static let productionBaseURL = URL(
        string: "https://html-5-game-generator.replit.app"
    )!

    /// The backend the app talks to. Debug builds can be pointed at the
    /// local fake backend (tools/fake-backend/run.sh) with the launch
    /// environment variable `HEPHAESTUS_BACKEND_URL`. Release builds
    /// always use production.
    static let baseURL: URL = {
        #if DEBUG
        if let override = developmentOverride(
            ProcessInfo.processInfo.environment["HEPHAESTUS_BACKEND_URL"]
        ) {
            return override
        }
        #endif
        return productionBaseURL
    }()

    /// Accept only a plain HTTPS origin (no path, query, fragment or
    /// credentials), because the player, posters and package checks all
    /// require HTTPS and compare origins.
    static func developmentOverride(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parts = URLComponents(string: raw),
              parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { return nil }
        var origin = URLComponents()
        origin.scheme = "https"
        origin.host = host
        origin.port = parts.port
        return origin.url
    }

    /// True when a Debug build runs against a backend other than production.
    static var usesFakeBackend: Bool { baseURL != productionBaseURL }

    /// Display-only development identity. Production requests derive identity
    /// from a verified bearer token, never from a caller-controlled user ID.
    static let userID = "demo-parent"

    /// Explicit opt-in for local development only. Keep false in shipped builds.
    static let usesDevelopmentIdentity = false

    /// A made-up account to be signed in as while a Debug build runs against
    /// the local fake backend, from the launch environment variable
    /// `HEPHAESTUS_FAKE_USER` (for example "fake-mika" from its seed data).
    /// The fake backend trusts the X-User-ID header; the real one never
    /// does, and this is always nil when the app talks to it.
    static let fakeBackendUserID: String? = {
        #if DEBUG
        return fakeUserID(ProcessInfo.processInfo.environment["HEPHAESTUS_FAKE_USER"],
                          usesFakeBackend: usesFakeBackend)
        #else
        return nil
        #endif
    }()

    static func fakeUserID(_ raw: String?, usesFakeBackend: Bool) -> String? {
        guard usesFakeBackend, let raw, raw.hasPrefix("fake-"),
              raw.count <= 64, raw.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return nil }
        return raw
    }

    /// Best-effort local subject decoding for UI affordances only. The server
    /// remains the authority and verifies the token signature and expiry.
    static var currentUserID: String {
        if let fakeBackendUserID { return fakeBackendUserID }
        guard let token = loadSessionToken(),
              let encodedPayload = token.split(separator: ".", omittingEmptySubsequences: false).first else {
            return usesDevelopmentIdentity ? userID : ""
        }
        var payload = String(encodedPayload)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload.append("=") }
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subject = object["sub"] as? String,
              !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return usesDevelopmentIdentity ? userID : ""
        }
        return subject
    }

    private static let tokenService = Bundle.main.bundleIdentifier ?? "Hephaestus"
    private static let tokenAccount = "backend-bearer-token"

    /// Session tokens are stored in Keychain rather than UserDefaults.
    static func loadSessionToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else { return nil }
        return token
    }

    @discardableResult
    static func saveSessionToken(_ token: String) -> Bool {
        guard let data = token.data(using: .utf8) else { return false }
        let previousToken = loadSessionToken()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        let saved: Bool
        if status == errSecSuccess {
            saved = true
        } else if status == errSecItemNotFound {
            var insert = query
            attributes.forEach { insert[$0.key] = $0.value }
            saved = SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
        } else {
            return false
        }
        // Successful credential replacement invalidates every cached player
        // page. Never include token bytes, account ID, or token digest in
        // the notification, log or telemetry.
        if saved && previousToken != token {
            NotificationCenter.default.post(name: .hephaestusBackendSessionDidChange, object: nil)
        }
        return saved
    }

    static func clearSessionToken() {
        let hadSession = loadSessionToken() != nil
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount
        ]
        let result = SecItemDelete(query as CFDictionary)
        if hadSession && (result == errSecSuccess || result == errSecItemNotFound) {
            NotificationCenter.default.post(name: .hephaestusBackendSessionDidChange, object: nil)
        }
    }

    /// The same privacy-local digest used by the native WebView pool.
    /// Never log, persist or send this fingerprint as telemetry.
    static func sessionFingerprint(token: String?) -> String {
        let scope = token.map { "bearer:" + $0 } ?? "anonymous"
        return Data(SHA256.hash(data: Data(scope.utf8))).base64EncodedString()
    }

    static func currentSessionFingerprint() -> String {
        sessionFingerprint(token: loadSessionToken())
    }

    /// Compare the request actually constructed, not a second token used
    /// to build a different header. Reject malformed Authorization values.
    static func metricCredentialMatches(
        expected: String, request: URLRequest, current: String
    ) -> Bool {
        // Reject a second identity channel in this native metric path.
        // Development identity is intentionally not supported for bound metrics.
        guard request.value(forHTTPHeaderField: "X-User-ID") == nil else { return false }
        let token: String?
        if let header = request.value(forHTTPHeaderField: "Authorization") {
            guard header.hasPrefix("Bearer ") else { return false }
            let value = String(header.dropFirst(7))
            // RFC 6750 bearer token alphabet. Reject combined headers,
            // whitespace and control characters before digest comparison.
            let body = value.utf8.prefix(while: { $0 != 61 })
            guard !body.isEmpty, body.allSatisfy({ byte in
                (65...90).contains(byte) || (97...122).contains(byte) ||
                (48...57).contains(byte) || [45, 46, 95, 126, 43, 47].contains(byte)
            }), value.utf8.dropFirst(body.count).allSatisfy({ $0 == 61 }) else { return false }
            token = value
        } else {
            token = nil
        }
        return expected == current && expected == sessionFingerprint(token: token)
    }

    /// Attach a verified bearer session; the legacy identity header is
    /// sent only after explicit source-level opt-in for local development.
    static func applyAuthentication(to request: inout URLRequest) {
        if let fakeBackendUserID {
            request.setValue(fakeBackendUserID, forHTTPHeaderField: "X-User-ID")
        } else if let token = loadSessionToken() {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        } else if usesDevelopmentIdentity {
            request.setValue(userID, forHTTPHeaderField: "X-User-ID")
        }
    }

    /// GameSpec questionnaire + engine decision maker.
    static var specQuestionnaireURL: URL {
        baseURL.appendingPathComponent("v1/spec/questionnaire")
    }
}
