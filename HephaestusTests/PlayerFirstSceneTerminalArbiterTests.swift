import Testing
@testable import Hephaestus

@MainActor
struct PlayerFirstSceneTerminalArbiterTests {
    typealias Arbiter = PlayerFirstSceneTerminalArbiter
    typealias Owner = Arbiter.Owner

    private func owner(_ ordinal: UInt64, game: String = "game-1",
                       request: UInt64 = 1, lease: UInt64 = 1,
                       nonce: String = String(repeating: "a", count: 32),
                       credential: UInt64 = 0) -> Owner {
        Owner(gameID: game, requestEpoch: request, attachmentLease: lease,
              documentNonce: nonce, credentialEpoch: credential, ordinal: ordinal)
    }

    @Test func firstTerminalWinsInBothSceneAndWatchdogOrders() {
        for first: Arbiter.Terminal in [.sceneAccepted, .watchdogTimedOut, .attemptRetired] {
            var arbiter = Arbiter()
            let current = owner(1)
            let started = arbiter.begin(current)
            #expect(started)
            let accepted = arbiter.finish(first, owner: current)
            #expect(accepted)
            for second: Arbiter.Terminal in [.sceneAccepted, .watchdogTimedOut, .attemptRetired] {
                let duplicate = arbiter.finish(second, owner: current)
                #expect(!duplicate)
                #expect(arbiter.terminal == first)
            }
        }
    }

    @Test func everyOwnerFieldIsRequiredAndRejectionIsNonMutating() {
        var arbiter = Arbiter()
        let current = owner(1)
        let started = arbiter.begin(current)
        #expect(started)
        for wrong in [
            owner(1, game: "game-2"), owner(1, request: 2),
            owner(1, lease: 2), owner(1, nonce: String(repeating: "b", count: 32)),
            owner(1, credential: 1), owner(2)
        ] {
            let accepted = arbiter.finish(.sceneAccepted, owner: wrong)
            #expect(!accepted)
            #expect(arbiter.terminal == nil)
        }
        let correct = arbiter.finish(.watchdogTimedOut, owner: current)
        #expect(correct)
    }

    @Test func unresolvedOwnerCannotBeReplacedOrReset() {
        var arbiter = Arbiter()
        let first = owner(1)
        let second = owner(2, request: 2)
        let initial = arbiter.begin(first)
        #expect(initial)
        let repeated = arbiter.begin(first)
        let replacement = arbiter.begin(second)
        #expect(!repeated)
        #expect(!replacement)
        let early = arbiter.finish(.sceneAccepted, owner: second)
        #expect(!early)
        let retired = arbiter.finish(.attemptRetired, owner: first)
        #expect(retired)
        let next = arbiter.begin(second)
        #expect(next)
        #expect(arbiter.terminal == nil)
        let stale = arbiter.finish(.watchdogTimedOut, owner: first)
        #expect(!stale)
        let completed = arbiter.finish(.sceneAccepted, owner: second)
        #expect(completed)
    }

    @Test func oneHundredSixtyStaleInterleavingsCannotConsumeCurrentTerminal() {
        var arbiter = Arbiter()
        var previous: Owner?
        for index in 1...160 {
            let epoch = UInt64(index)
            let current = owner(epoch, request: epoch, lease: epoch, credential: epoch)
            let began = arbiter.begin(current)
            #expect(began)
            if let previous {
                let stale = arbiter.finish(.watchdogTimedOut, owner: previous)
                let reused = arbiter.begin(previous)
                #expect(!stale)
                #expect(!reused)
                #expect(arbiter.terminal == nil)
            }
            let result = arbiter.finish(.attemptRetired, owner: current)
            #expect(result)
            previous = current
        }
    }

    @Test func malformedOwnersAndOrdinalExhaustionFailClosed() {
        var arbiter = Arbiter()
        for invalid in [
            owner(0), owner(65_536), owner(1, game: ""),
            owner(1, lease: 0), owner(1, nonce: "invalid"),
            owner(1, nonce: String(repeating: "A", count: 32))
        ] {
            let began = arbiter.begin(invalid)
            let finished = arbiter.finish(.sceneAccepted, owner: invalid)
            #expect(!began)
            #expect(!finished)
            #expect(arbiter.terminal == nil)
        }
        let last = owner(65_535)
        let began = arbiter.begin(last)
        #expect(began)
        let finished = arbiter.finish(.sceneAccepted, owner: last)
        #expect(finished)
        for impossible in [owner(65_536), owner(1), last] {
            let reused = arbiter.begin(impossible)
            #expect(!reused)
            #expect(arbiter.terminal == .sceneAccepted)
        }
    }
}
