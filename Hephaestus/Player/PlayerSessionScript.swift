import Foundation

/// Lets the player page act for the person who is signed in to the app, so
/// a game opens for its owner before it is shared with anyone, and scores
/// count for them.
///
/// The page is ours. It already reads a sign-in from its own session
/// storage and sends it only to the server it came from; nothing put it
/// there when the page opened inside the app. The script runs in the main
/// frame of our own server's pages and nowhere else. The web view keeps no
/// data on disk and is thrown away whenever the sign-in changes.
nonisolated enum PlayerSessionScript {
    /// Where the player page looks (AUTH_TOKEN_KEY in pixi-runtime.js).
    static let tokenKey = "dq.session.bearer"

    /// The origin as a web page reports it: lowercase, and without the port
    /// that the scheme implies.
    static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        guard let port = url.port, port != (scheme == "https" ? 443 : 80) else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }

    /// The script for one page load. Without a sign-in it takes any earlier
    /// one away.
    static func source(baseURL: URL, token: String?) -> String? {
        guard let server = Self.origin(of: baseURL).flatMap(quoted), let key = quoted(tokenKey) else { return nil }
        let keep = token.flatMap(quoted).map { "window.sessionStorage.setItem(\(key), \($0));" }
            ?? "window.sessionStorage.removeItem(\(key));"
        return """
        (function () {
          if (window.location.origin !== \(server)) return;
          try { \(keep) } catch (error) { /* no storage: the page stays signed out */ }
        })();
        """
    }

    #if DEBUG
    /// The local test server knows its made-up accounts by a header instead
    /// of a sign-in. Never part of a build that people get.
    static func testAccountSource(baseURL: URL, userID: String) -> String? {
        guard let server = Self.origin(of: baseURL).flatMap(quoted), let user = quoted(userID) else { return nil }
        return """
        (function () {
          if (window.location.origin !== \(server)) return;
          const send = window.fetch.bind(window);
          window.fetch = function (input, init) {
            const url = new URL(typeof input === 'string' ? input : (input.url || input), window.location.href);
            if (url.origin !== window.location.origin) return send(input, init);
            const headers = new Headers((init && init.headers) || (input && input.headers) || {});
            headers.set('X-User-ID', \(user));
            return send(input, Object.assign({}, init, { headers: headers }));
          };
        })();
        """
    }
    #endif

    /// A JavaScript string holding exactly this text.
    private static func quoted(_ text: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed) else { return nil }
        return String(data: data, encoding: .utf8)?
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
