import Testing
@testable import Hephaestus

@MainActor
struct PlayerFirstSceneDocumentHandoffTests {
    typealias Policy = PlayerFirstSceneDocumentHandoff
    typealias Document = Policy.Document
    typealias Owner = PlayerFirstSceneTerminalArbiter.Owner
    typealias Terminal = PlayerFirstSceneTerminalArbiter.Terminal

    private func doc(_ ordinal: UInt64, game: String = "game-1",
                     nonce: String = String(repeating: "a", count: 32),
                     credential: UInt64 = 1) -> Document {
        Document(gameID: game, documentNonce: nonce, credentialEpoch: credential, ordinal: ordinal)
    }

    private func owner(_ d: Document, request: UInt64 = 1, lease: UInt64 = 1) -> Owner {
        Owner(gameID: d.gameID, requestEpoch: request, attachmentLease: lease,
              documentNonce: d.documentNonce, credentialEpoch: d.credentialEpoch, ordinal: d.ordinal)
    }

    @Test func speculativeRetirementDoesNotInventAnAttachment() {
        var policy = Policy()
        let a = doc(1), b = doc(2)
        let prepared = policy.prepare(a)
        #expect(prepared)
        let refused = policy.finish(.sceneAccepted, owner: owner(a))
        #expect(!refused)
        let retired = policy.retirePrepared(a)
        #expect(retired)
        #expect(policy.attachedOwner == nil)
        #expect(policy.terminal == .attemptRetired)
        let stale = policy.attach(a, requestEpoch: 1, attachmentLease: 1)
        #expect(!stale)
        let next = policy.prepare(b)
        #expect(next)
        #expect(policy.terminal == nil)
        let attached = policy.attach(b, requestEpoch: 2, attachmentLease: 3)
        #expect(attached)
        #expect(policy.attachedOwner == owner(b, request: 2, lease: 3))
        let accepted = policy.finish(.sceneAccepted, owner: owner(b, request: 2, lease: 3))
        #expect(accepted)
    }

    @Test func rejectsWrongIdentityAndDoubleTransferWithoutMutation() {
        var policy = Policy()
        let d = doc(1)
        let prepared = policy.prepare(d)
        #expect(prepared)
        for other in [doc(2), doc(1, game: "game-2"),
                      doc(1, nonce: String(repeating: "b", count: 32)),
                      doc(1, credential: 2)] {
            let attached = policy.attach(other, requestEpoch: 1, attachmentLease: 1)
            let retired = policy.retirePrepared(other)
            #expect(!attached)
            #expect(!retired)
            #expect(policy.document == d)
            #expect(policy.attachedOwner == nil)
            #expect(policy.terminal == nil)
        }
        let invalidLease = policy.attach(d, requestEpoch: 1, attachmentLease: 0)
        let replacement = policy.prepare(doc(2))
        #expect(!invalidLease)
        #expect(!replacement)
        let attached = policy.attach(d, requestEpoch: 1, attachmentLease: 1)
        #expect(attached)
        let double = policy.attach(d, requestEpoch: 2, attachmentLease: 2)
        let lateRetire = policy.retirePrepared(d)
        #expect(!double)
        #expect(!lateRetire)
        #expect(policy.attachedOwner == owner(d))
        #expect(policy.terminal == nil)
    }

    @Test func firstAttachedTerminalWinsAndRequiresExactRequestAndLease() {
        for terminal: Terminal in [.sceneAccepted, .watchdogTimedOut, .attemptRetired] {
            var policy = Policy()
            let d = doc(1)
            let prepared = policy.prepare(d)
            let attached = policy.attach(d, requestEpoch: 1, attachmentLease: 1)
            #expect(prepared && attached)
            for wrong in [owner(d, request: 2), owner(d, lease: 2), owner(doc(2))] {
                let rejected = policy.finish(terminal, owner: wrong)
                #expect(!rejected)
                #expect(policy.terminal == nil)
            }
            let accepted = policy.finish(terminal, owner: owner(d))
            #expect(accepted)
            for second: Terminal in [.sceneAccepted, .watchdogTimedOut, .attemptRetired] {
                let duplicate = policy.finish(second, owner: owner(d))
                #expect(!duplicate)
                #expect(policy.terminal == terminal)
            }
        }
    }

    @Test func staleInterleavingsAcrossSpeculativeAndAttachedDocuments() {
        var policy = Policy()
        var previous: Document?
        for n in 1...160 {
            let d = doc(UInt64(n), credential: UInt64(n))
            let prepared = policy.prepare(d)
            #expect(prepared)
            if let previous {
                let lateRetire = policy.retirePrepared(previous)
                let lateAttach = policy.attach(previous, requestEpoch: 1, attachmentLease: 1)
                let lateFinish = policy.finish(.watchdogTimedOut, owner: owner(previous))
                #expect(!lateRetire && !lateAttach && !lateFinish)
                #expect(policy.terminal == nil)
            }
            if n.isMultiple(of: 2) {
                let attached = policy.attach(d, requestEpoch: 1, attachmentLease: 1)
                let finished = policy.finish(.sceneAccepted, owner: owner(d))
                #expect(attached && finished)
            } else {
                let retired = policy.retirePrepared(d)
                #expect(retired)
            }
            previous = d
        }
    }

    @Test func malformedAndExhaustedOrdinalsFailClosed() {
        var policy = Policy()
        for invalid in [doc(0), doc(65_536), doc(1, game: ""), doc(1, nonce: "bad")] {
            let rejected = policy.prepare(invalid)
            #expect(!rejected)
            #expect(policy.document == nil)
        }
        let last = doc(65_535)
        let prepared = policy.prepare(last)
        let retired = policy.retirePrepared(last)
        #expect(prepared && retired)
        for invalid in [doc(1), last, doc(65_536)] {
            let rejected = policy.prepare(invalid)
            #expect(!rejected)
            #expect(policy.terminal == .attemptRetired)
        }
    }
}
