import Foundation
import Testing
@testable import Hephaestus

/// Which incoming universal links open a game (#384). Pure URL cases only.
struct GameLinkPolicyTests {
    private let host = "html-5-game-generator.replit.app"

    private func id(_ raw: String) -> String? {
        guard let url = URL(string: raw) else { return nil }
        return GameLinkPolicy.gameID(from: url, host: host)
    }

    @Test func opensTheBackendsOwnShareLink() {
        #expect(id("https://html-5-game-generator.replit.app/player?game=e71714ffc1065458df") == "e71714ffc1065458df")
        #expect(id("https://HTML-5-game-generator.replit.app/player/?game=regen-2uowg9") == "regen-2uowg9")
        #expect(id("https://html-5-game-generator.replit.app:443/player?game=a_b&presentation=play") == "a_b")
    }

    @Test func matchesTheLinkTheAppShares() {
        // The share sheets build links from BackendConfig.baseURL.
        var parts = URLComponents(url: BackendConfig.baseURL.appendingPathComponent("player"),
                                  resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "game", value: "abc123")]
        #expect(GameLinkPolicy.gameID(from: parts.url!) == "abc123")
    }

    @Test func refusesOtherHostsSchemesAndPaths() {
        #expect(id("http://html-5-game-generator.replit.app/player?game=abc") == nil)
        #expect(id("https://evil.example/player?game=abc") == nil)
        #expect(id("https://html-5-game-generator.replit.app.evil.example/player?game=abc") == nil)
        #expect(id("https://html-5-game-generator.replit.app/app?game=abc") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player/extra?game=abc") == nil)
        #expect(id("https://user:pw@html-5-game-generator.replit.app/player?game=abc") == nil)
        #expect(id("https://html-5-game-generator.replit.app:8443/player?game=abc") == nil)
        #expect(id("hephaestus://player?game=abc") == nil)
    }

    @Test func refusesMalformedGameIDs() {
        #expect(id("https://html-5-game-generator.replit.app/player") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player?game=") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player?game=a&game=b") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player?game=../v1/admin") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player?game=%3Cscript%3E") == nil)
        #expect(id("https://html-5-game-generator.replit.app/player?game=" + String(repeating: "a", count: 65)) == nil)
        #expect(GameLinkPolicy.isGameID(String(repeating: "a", count: 64)))
    }
}
