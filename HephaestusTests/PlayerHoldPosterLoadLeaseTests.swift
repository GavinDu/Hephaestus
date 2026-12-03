import Foundation
import Testing
@testable import Hephaestus

@MainActor
struct PlayerHoldPosterLoadLeaseTests {
    @Test func replacementRevokesPreviousCompletionEvenWithoutCancellation() {
        var lease = PlayerHoldPosterLoadLease()
        let old = lease.begin()
        let current = lease.begin()
        #expect(old != current)
        #expect(!lease.accepts(old, cancelled: false))
        #expect(lease.accepts(current, cancelled: false))
        #expect(!lease.accepts(current, cancelled: true))
    }

    @Test func disappearanceRejectsLateCompletionAndReentryDoesNotRestoreIt() {
        var lease = PlayerHoldPosterLoadLease()
        let original = lease.begin()
        lease.revoke()
        lease.revoke()
        #expect(!lease.accepts(original, cancelled: false))
        let next = lease.begin()
        #expect(!lease.accepts(original, cancelled: false))
        #expect(lease.accepts(next, cancelled: false))
    }

    @Test func identitySeparatesGamesAttemptsAndURLs() throws {
        let url = try #require(URL(string: "https://example.invalid/a.png"))
        let other = try #require(URL(string: "https://example.invalid/b.png"))
        let first = PlayerHoldPosterViewIdentity(gameID: "a", attempt: 1, url: url)
        #expect(first != PlayerHoldPosterViewIdentity(gameID: "b", attempt: 1, url: url))
        #expect(first != PlayerHoldPosterViewIdentity(gameID: "a", attempt: 2, url: url))
        #expect(first != PlayerHoldPosterViewIdentity(gameID: "a", attempt: 1, url: other))
        #expect(first == PlayerHoldPosterViewIdentity(gameID: "a", attempt: 1, url: url))
    }
}
