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
        let preparedValue = trace.recordObservation(.prepared, nativeNonce: first)
        let prepared = try #require(preparedValue)
        #expect(prepared.legacyLine == "player first-scene trace: prepared")
        #expect(prepared.correlatedLine == "player first-scene document: 1 prepared")
        #expect(prepared.correlatedLine?.contains(first) == false)

        // A duplicate prepare cannot mint an ordinal or clear observed stages.
        trace.prepare(nativeNonce: first)
        let rejected2 = trace.recordObservation(.prepared, nativeNonce: first)
        #expect(rejected2 == nil)
        let startedValue = trace.recordObservation(.navigationStarted, nativeNonce: first)
        let started = try #require(startedValue)
        #expect(started.correlatedLine == "player first-scene document: 1 navigationStarted")
        let rejected4 = trace.recordObservation(.navigationStarted, nativeNonce: first)
        #expect(rejected4 == nil)

        trace.prepare(nativeNonce: second)
        let rejected5 = trace.recordObservation(.navigationFinished, nativeNonce: first)
        #expect(rejected5 == nil)
        let rejected6 = trace.recordObservation(.navigationFinished, nativeNonce: nil)
        #expect(rejected6 == nil)
        let nextValue = trace.recordObservation(.prepared, nativeNonce: second)
        let next = try #require(nextValue)
        #expect(next.correlatedLine == "player first-scene document: 2 prepared")
        #expect(next.correlatedLine?.contains(second) == false)
        trace.invalidate()
        let rejected8 = trace.recordObservation(.sheetCallbackInvoked, nativeNonce: second)
        #expect(rejected8 == nil)
    }

    @Test func invalidPreparationDoesNotConsumeAnOrdinalAndRetiresPriorOwner() throws {
        var trace = PlayerFirstSceneTrace()
        let first = String(repeating: "c", count: 32)
        let second = String(repeating: "d", count: 32)
        trace.prepare(nativeNonce: "invalid")
        let rejected9 = trace.recordObservation(.prepared, nativeNonce: "invalid")
        #expect(rejected9 == nil)
        trace.prepare(nativeNonce: first)
        let initialValue = trace.recordObservation(.prepared, nativeNonce: first)
        let initial = try #require(initialValue)
        #expect(initial.correlatedLine == "player first-scene document: 1 prepared")
        trace.prepare(nativeNonce: "invalid")
        let rejected11 = trace.recordObservation(.navigationFinished, nativeNonce: first)
        #expect(rejected11 == nil)
        trace.prepare(nativeNonce: second)
        let nextValue = trace.recordObservation(.prepared, nativeNonce: second)
        let next = try #require(nextValue)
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
            let eventValue = trace.recordObservation(.prepared, nativeNonce: nonce)
            let event = try #require(eventValue)
            #expect(event.legacyLine == "player first-scene trace: prepared")
            if index < 2 {
                #expect(event.correlatedLine == "player first-scene document: \(index + 1) prepared")
            } else {
                #expect(event.correlatedLine == nil)
            }
            let rejected14 = trace.recordObservation(.prepared, nativeNonce: nonce)
            #expect(rejected14 == nil)
            trace.invalidate()
        }
        var disabled = PlayerFirstSceneTrace(maxOrdinal: 0)
        let nonce = String(repeating: "e", count: 32)
        disabled.prepare(nativeNonce: nonce)
        let eventValue = disabled.recordObservation(.prepared, nativeNonce: nonce)
        let event = try #require(eventValue)
        #expect(event.correlatedLine == nil)
        #expect(event.legacyLine == "player first-scene trace: prepared")
    }

    @Test func processScopedLabelsDisambiguateEqualOrdinalsWithoutExportingNativeNonce() {
        var trace = PlayerFirstSceneTrace()
        let nonce = String(repeating: "c", count: 32)
        let scopeA = String(repeating: "a", count: 32)
        let scopeB = String(repeating: "b", count: 32)
        trace.prepare(nativeNonce: nonce)
        let event = trace.recordObservation(.prepared, nativeNonce: nonce)
        #expect(event?.legacyLine == "player first-scene trace: prepared")
        #expect(event?.correlatedLine == "player first-scene document: 1 prepared")
        #expect(event?.scopedLine(processScope: scopeA) == "player first-scene scoped document: \(scopeA) 1 prepared")
        #expect(event?.scopedLine(processScope: scopeB) == "player first-scene scoped document: \(scopeB) 1 prepared")
        #expect(event?.scopedLine(processScope: scopeA)?.contains(nonce) == false)
        let next = trace.recordObservation(.navigationStarted, nativeNonce: nonce)
        #expect(next?.scopedLine(processScope: scopeA) == "player first-scene scoped document: \(scopeA) 1 navigationStarted")
        let duplicate = trace.recordObservation(.navigationStarted, nativeNonce: nonce)
        #expect(duplicate == nil)
        let nextNonce = String(repeating: "d", count: 32)
        trace.prepare(nativeNonce: nextNonce)
        let retired = trace.recordObservation(.navigationFinished, nativeNonce: nonce)
        #expect(retired == nil)
        let nextDocument = trace.recordObservation(.prepared, nativeNonce: nextNonce)
        #expect(nextDocument?.scopedLine(processScope: scopeA) == "player first-scene scoped document: \(scopeA) 2 prepared")
    }

    @Test func malformedProcessScopeAndExhaustedOrdinalCannotEmitScopedTrace() {
        let nonce = String(repeating: "c", count: 32)
        var trace = PlayerFirstSceneTrace(maxOrdinal: 1)
        trace.prepare(nativeNonce: nonce)
        let event = trace.recordObservation(.prepared, nativeNonce: nonce)
        for malformed in ["", String(repeating: "a", count: 31),
                          String(repeating: "a", count: 33),
                          String(repeating: "A", count: 32),
                          String(repeating: "g", count: 32),
                          String(repeating: "a", count: 31) + "\n",
                          String(repeating: "a", count: 30) + "é",
                          "https://private.invalid"] {
            #expect(event?.scopedLine(processScope: malformed) == nil)
        }
        let second = String(repeating: "d", count: 32)
        trace.prepare(nativeNonce: second)
        let exhausted = trace.recordObservation(.prepared, nativeNonce: second)
        #expect(exhausted?.legacyLine == "player first-scene trace: prepared")
        #expect(exhausted?.scopedLine(processScope: String(repeating: "a", count: 32)) == nil)
    }
}
