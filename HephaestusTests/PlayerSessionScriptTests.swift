import Foundation
import JavaScriptCore
import Testing
@testable import Hephaestus

/// A game that only its maker can see opens in the app's player because the
/// page is told who is signed in. The script is run here as the page would.
struct PlayerSessionScriptTests {
    private let server = URL(string: "https://games.example/v1")!

    /// What the page's session storage holds after the script ran.
    private func stored(_ script: String?, origin: String, before: String? = nil) throws -> String? {
        let page = try #require(JSContext())
        page.setObject(origin, forKeyedSubscript: "pageOrigin" as NSString)
        page.evaluateScript("""
        var kept = {};
        var window = {
          location: { origin: pageOrigin },
          sessionStorage: {
            setItem: function (key, value) { kept[key] = value; },
            removeItem: function (key) { delete kept[key]; }
          }
        };
        """)
        if let before {
            page.setObject(before, forKeyedSubscript: "earlier" as NSString)
            page.evaluateScript("kept['dq.session.bearer'] = earlier;")
        }
        page.evaluateScript(try #require(script))
        #expect(page.exception == nil)
        let value = page.evaluateScript("kept['dq.session.bearer']")
        return value?.isString == true ? value?.toString() : nil
    }

    @Test func aSignedInPersonIsSignedInOnOurPage() throws {
        let script = PlayerSessionScript.source(baseURL: server, token: "eyJz.c2ln")
        #expect(try stored(script, origin: "https://games.example") == "eyJz.c2ln")
    }

    @Test func noOtherPageGetsTheSignIn() throws {
        let script = PlayerSessionScript.source(baseURL: server, token: "eyJz.c2ln")
        for origin in ["https://games.example.evil.test", "http://games.example", "https://games.example:8443", "null"] {
            #expect(try stored(script, origin: origin) == nil, "\(origin)")
        }
    }

    @Test func signedOutTakesAnEarlierSignInAway() throws {
        let script = PlayerSessionScript.source(baseURL: server, token: nil)
        #expect(try stored(script, origin: "https://games.example", before: "old.token") == nil)
    }

    @Test func aSignInIsNeverRunAsCode() throws {
        let odd = "a\"); window.sessionStorage.setItem('other', \"b\\\u{2028}</script>"
        let script = PlayerSessionScript.source(baseURL: server, token: odd)
        #expect(try stored(script, origin: "https://games.example") == odd)
    }

    @Test func theOriginIsTheOneAPageReports() throws {
        #expect(PlayerSessionScript.origin(of: try #require(URL(string: "HTTPS://Games.Example:443/x"))) == "https://games.example")
        #expect(PlayerSessionScript.origin(of: try #require(URL(string: "https://localhost:8443"))) == "https://localhost:8443")
        #expect(PlayerSessionScript.origin(of: try #require(URL(string: "file:///tmp/page.html"))) == nil)
    }
}
