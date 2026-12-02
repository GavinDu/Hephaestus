import Testing
@testable import Hephaestus

@MainActor
struct PlayerFirstSceneTraceTests {
    @Test func onlyCurrentDocumentMayEmitEachFixedCategoryOnceAcross160Epochs() {
        var trace = PlayerFirstSceneTrace()
        var previous: String? = nil
        for cycle in 0..<160 {
            let nonce = String(repeating: "a", count: 28) + String(cycle + 4096, radix: 16)
            trace.prepare(nativeNonce: nonce)
            for stage in PlayerFirstSceneTrace.Stage.allCases {
                let stale = trace.record(stage, nativeNonce: previous)
                let missing = trace.record(stage, nativeNonce: nil)
                #expect(stale == nil)
                #expect(missing == nil)
                let value = trace.record(stage, nativeNonce: nonce)
                #expect(value == "player first-scene trace: " + stage.rawValue)
                #expect(value?.contains(nonce) == false)
                let duplicate = trace.record(stage, nativeNonce: nonce)
                #expect(duplicate == nil)
            }
            previous = nonce
            trace.invalidate()
            let retired = trace.record(.sheetCallbackInvoked, nativeNonce: nonce)
            #expect(retired == nil)
        }
    }

    @Test func malformedPreparedIdentityCannotRecord() {
        var trace = PlayerFirstSceneTrace()
        trace.prepare(nativeNonce: "not-a-native-nonce")
        let malformed = trace.record(.prepared, nativeNonce: "not-a-native-nonce")
        let missing = trace.record(.navigationStarted, nativeNonce: nil)
        #expect(malformed == nil)
        #expect(missing == nil)
    }

    @Test func correlationUsesOneOrdinalForAllStagesAndRejectsStaleOwners() throws {
        var trace = PlayerFirstSceneTrace()
        let first = String(repeating: "a", count: 32)
        let second = String(repeating: "b", count: 32)
        trace.prepare(nativeNonce: first)
        let prepared = try #require(trace.recordObservation(.prepared, nativeNonce: first))
        #expect(prepared.legacyLine == "player first-scene trace: prepared")
        #expect(prepared.correlatedLine == "player first-scene document: 1 prepared")
        #expect(prepared.correlatedLine?.contains(first) == false)

        // A duplicate prepare cannot mint an ordinal or clear observed stages.
        trace.prepare(nativeNonce: first)
        #expect(trace.recordObservation(.prepared, nativeNonce: first) == nil)
        let started = try #require(trace.recordObservation(.navigationStarted, nativeNonce: first))
        #expect(started.correlatedLine == "player first-scene document: 1 navigationStarted")
        #expect(trace.recordObservation(.navigationStarted, nativeNonce: first) == nil)

        trace.prepare(nativeNonce: second)
        #expect(trace.recordObservation(.navigationFinished, nativeNonce: first) == nil)
        #expect(trace.recordObservation(.navigationFinished, nativeNonce: nil) == nil)
        let next = try #require(trace.recordObservation(.prepared, nativeNonce: second))
        #expect(next.correlatedLine == "player first-scene document: 2 prepared")
        #expect(next.correlatedLine?.contains(second) == false)
        trace.invalidate()
        #expect(trace.recordObservation(.sheetCallbackInvoked, nativeNonce: second) == nil)
    }

    @Test func invalidPreparationDoesNotConsumeAnOrdinalAndRetiresPriorOwner() throws {
        var trace = PlayerFirstSceneTrace()
        let first = String(repeating: "c", count: 32)
        let second = String(repeating: "d", count: 32)
        trace.prepare(nativeNonce: "invalid")
        #expect(trace.recordObservation(.prepared, nativeNonce: "invalid") == nil)
        trace.prepare(nativeNonce: first)
        let initial = try #require(trace.recordObservation(.prepared, nativeNonce: first))
        #expect(initial.correlatedLine == "player first-scene document: 1 prepared")
        trace.prepare(nativeNonce: "invalid")
        #expect(trace.recordObservation(.navigationFinished, nativeNonce: first) == nil)
        trace.prepare(nativeNonce: second)
        let next = try #require(trace.recordObservation(.prepared, nativeNonce: second))
        #expect(next.correlatedLine == "player first-scene document: 2 prepared")
    }

    @Test func exactOrdinalCeilingDoesNotWrapOrBreakLegacyDiagnostics() throws {
        var trace = PlayerFirstSceneTrace(maxOrdinal: 2)
        for (index, nonce) in [
            String(repeating: "a", count: 32),
            String(repeating: "b", count: 32),
            String(repeating: "c", count: 32),
            String(repeating: "d", count: 32),
        ].enumerated() {
            trace.prepare(nativeNonce: nonce)
            let event = try #require(trace.recordObservation(.prepared, nativeNonce: nonce))
            #expect(event.legacyLine == "player first-scene trace: prepared")
            if index < 2 {
                #expect(event.correlatedLine == "player first-scene document: \(index + 1) prepared")
            } else {
                #expect(event.correlatedLine == nil)
            }
            #expect(trace.recordObservation(.prepared, nativeNonce: nonce) == nil)
            trace.invalidate()
        }
        var disabled = PlayerFirstSceneTrace(maxOrdinal: 0)
        let nonce = String(repeating: "e", count: 32)
        disabled.prepare(nativeNonce: nonce)
        let event = try #require(disabled.recordObservation(.prepared, nativeNonce: nonce))
        #expect(event.correlatedLine == nil)
        #expect(event.legacyLine == "player first-scene trace: prepared")
    }
}
