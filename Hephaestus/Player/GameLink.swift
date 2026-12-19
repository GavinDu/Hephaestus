//
//  GameLink.swift
//  Hephaestus
//
//  Universal links (#384): a shared game link opens that game in the app.
//

import Foundation

/// Which incoming links open a game. Only the backend's own share link,
/// `https://<backend host>/player?game=<id>`, as `shareURL(for:)` builds
/// it, is accepted: no other host, scheme or path, no credentials, and a
/// game ID of the backend's own shape. The game itself is still authorized
/// by the player's normal package preflight, so a private, removed or
/// incompatible game gets the player's usual failure screen.
enum GameLinkPolicy {
    /// Backend game IDs: letters, digits, `-` and `_`, as the generator
    /// mints them (18 hex characters today; inventory IDs such as
    /// `regen-2uowg9` too).
    static let maxGameIDLength = 64

    static func gameID(from url: URL, host: String? = BackendConfig.baseURL.host) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https",
              let expected = host?.lowercased(),
              parts.host?.lowercased() == expected,
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443,
              parts.path == "/player" || parts.path == "/player/"
        else { return nil }
        let games = (parts.queryItems ?? []).filter { $0.name == "game" }
        guard games.count == 1, let id = games[0].value, isGameID(id) else { return nil }
        return id
    }

    static func isGameID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= maxGameIDLength else { return false }
        return id.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) ||
                ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }
}
