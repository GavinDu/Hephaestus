import Foundation
import Testing
@testable import Hephaestus

/// Debug builds can run against the local fake backend (tools/fake-backend).
/// Only a plain HTTPS origin is accepted.
@MainActor
struct BackendConfigOverrideTests {
    @Test func acceptsTheFakeBackendOrigin() {
        #expect(BackendConfig.developmentOverride("https://localhost:8443")?.absoluteString == "https://localhost:8443")
        #expect(BackendConfig.developmentOverride(" https://127.0.0.1:8443/ ")?.absoluteString == "https://127.0.0.1:8443")
        #expect(BackendConfig.developmentOverride("https://dev.example.test")?.absoluteString == "https://dev.example.test")
    }

    @Test func refusesAnythingButAPlainHTTPSOrigin() {
        #expect(BackendConfig.developmentOverride(nil) == nil)
        #expect(BackendConfig.developmentOverride("") == nil)
        #expect(BackendConfig.developmentOverride("http://localhost:8080") == nil)
        #expect(BackendConfig.developmentOverride("https://user:pw@localhost:8443") == nil)
        #expect(BackendConfig.developmentOverride("https://localhost:8443/v1") == nil)
        #expect(BackendConfig.developmentOverride("https://localhost:8443?x=1") == nil)
        #expect(BackendConfig.developmentOverride("https://localhost:8443#x") == nil)
        #expect(BackendConfig.developmentOverride("localhost:8443") == nil)
    }

    @Test func productionStaysTheDefault() {
        #expect(BackendConfig.productionBaseURL.absoluteString == "https://html-5-game-generator.replit.app")
    }
}
