import Foundation

/// A successful exact-owner transition may produce one identity-minimal
/// observation. This is not a logger or a capture-provenance authority.
enum PlayerFirstSceneTerminalRecordAdapter {
    typealias Handoff = PlayerFirstSceneDocumentHandoff
    typealias Arbiter = PlayerFirstSceneTerminalArbiter

    struct Observation: Equatable {
        enum Stage: String {
            case sceneAccepted, watchdogTimedOut, attemptRetired
        }

        let ordinal: UInt64
        let stage: Stage

        fileprivate init(ordinal: UInt64, stage: Stage) {
            self.ordinal = ordinal
            self.stage = stage
        }

        /// Only a process-local random scope, ordinal and fixed stage are
        /// emitted. Origin and complete capture must be established separately.
        func wireMessage(processScope: String) -> String? {
            guard processScope.utf8.count == 32,
                  processScope.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  (1...65_535).contains(ordinal) else { return nil }
            return "player first-scene scoped document: \(processScope) \(ordinal) \(stage.rawValue)"
        }
    }

    static func finish(_ outcome: Arbiter.Terminal, owner: Arbiter.Owner,
                       handoff: inout Handoff) -> Observation? {
        guard handoff.finish(outcome, owner: owner) else { return nil }
        let stage: Observation.Stage
        switch outcome {
        case .sceneAccepted: stage = .sceneAccepted
        case .watchdogTimedOut: stage = .watchdogTimedOut
        case .attemptRetired: stage = .attemptRetired
        }
        return Observation(ordinal: owner.ordinal, stage: stage)
    }

    static func retirePrepared(_ document: Handoff.Document,
                               handoff: inout Handoff) -> Observation? {
        guard handoff.retirePrepared(document) else { return nil }
        return Observation(ordinal: document.ordinal, stage: .attemptRetired)
    }
}
