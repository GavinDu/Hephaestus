import Testing
@testable import Hephaestus

@MainActor
struct PlayerFirstSceneTerminalRecordAdapterTests {
    typealias Adapter = PlayerFirstSceneTerminalRecordAdapter
    typealias Handoff = PlayerFirstSceneDocumentHandoff
    typealias Arbiter = PlayerFirstSceneTerminalArbiter
    private let scope = String(repeating: "f", count: 32)

    private func doc(_ ordinal: UInt64) -> Handoff.Document {
        Handoff.Document(gameID: "private-game", documentNonce: String(repeating: "a", count: 32),
                         credentialEpoch: 54321, ordinal: ordinal)
    }

    private func owner(_ document: Handoff.Document, lease: UInt64 = 87654) -> Arbiter.Owner {
        Arbiter.Owner(gameID: document.gameID, requestEpoch: 12345, attachmentLease: lease,
                      documentNonce: document.documentNonce, credentialEpoch: document.credentialEpoch,
                      ordinal: document.ordinal)
    }

    @Test func eachAcceptedTerminalSerializesOnlyScopedOrdinalAndFixedStage() {
        let outcomes: [(Arbiter.Terminal, String)] = [
            (.sceneAccepted, "sceneAccepted"), (.watchdogTimedOut, "watchdogTimedOut"),
            (.attemptRetired, "attemptRetired")
        ]
        for (terminal, stage) in outcomes {
            var handoff = Handoff()
            let d = doc(7)
            let prepared = handoff.prepare(d)
            let attached = handoff.attach(d, requestEpoch: 12345, attachmentLease: 87654)
            #expect(prepared && attached)
            let record = Adapter.finish(terminal, owner: owner(d), handoff: &handoff)
            #expect(record?.wireMessage(processScope: scope) == "player first-scene scoped document: \(scope) 7 \(stage)")
            let duplicate = Adapter.finish(terminal, owner: owner(d), handoff: &handoff)
            #expect(duplicate == nil)
        }
    }

    @Test func staleOrWrongOwnerCannotProduceRecordOrConsumeCurrentSlot() {
        var handoff = Handoff()
        let first = doc(1), next = doc(2)
        let prepared = handoff.prepare(first)
        #expect(prepared)
        let retired = Adapter.retirePrepared(first, handoff: &handoff)
        #expect(retired?.stage == .attemptRetired)
        let advanced = handoff.prepare(next)
        let attached = handoff.attach(next, requestEpoch: 12345, attachmentLease: 87654)
        #expect(advanced && attached)
        let stale = Adapter.finish(.watchdogTimedOut, owner: owner(first), handoff: &handoff)
        let wrong = Adapter.finish(.watchdogTimedOut, owner: owner(next, lease: 87655), handoff: &handoff)
        let staleRetire = Adapter.retirePrepared(first, handoff: &handoff)
        #expect(stale == nil && wrong == nil && staleRetire == nil)
        #expect(handoff.terminal == nil)
        let accepted = Adapter.finish(.sceneAccepted, owner: owner(next), handoff: &handoff)
        #expect(accepted?.ordinal == 2 && accepted?.stage == .sceneAccepted)
    }

    @Test func speculativeRetirementEmitsOnceWithoutAnInventedLease() {
        var handoff = Handoff()
        let d = doc(65535)
        let prepared = handoff.prepare(d)
        #expect(prepared)
        let record = Adapter.retirePrepared(d, handoff: &handoff)
        #expect(record?.wireMessage(processScope: scope) == "player first-scene scoped document: \(scope) 65535 attemptRetired")
        #expect(handoff.attachedOwner == nil)
        let repeated = Adapter.retirePrepared(d, handoff: &handoff)
        #expect(repeated == nil)
    }

    @Test func malformedScopesNeverSerialize() throws {
        var handoff = Handoff()
        let d = doc(1)
        let prepared = handoff.prepare(d)
        #expect(prepared)
        let record = try #require(Adapter.retirePrepared(d, handoff: &handoff))
        for malformed in ["", String(repeating: "a", count: 31),
                          String(repeating: "a", count: 33), String(repeating: "A", count: 32),
                          String(repeating: "é", count: 16), String(repeating: "g", count: 32),
                          String(repeating: "a", count: 31) + "\n",
                          String(repeating: "a", count: 31) + " "] {
            #expect(record.wireMessage(processScope: malformed) == nil)
        }
        #expect(record.wireMessage(processScope: String(repeating: "0", count: 32)) != nil)
    }
}
