import Foundation

/// Pure, process-local terminal arbitration for one native document attempt.
/// This is not a trace emitter, WebKit authorization gate, or readiness owner.
/// The shipping host must supply authenticated ownership and invoke it
/// synchronously at the actual acceptance/timeout/retirement boundary (#886).
struct PlayerFirstSceneTerminalArbiter {
    struct Owner: Equatable {
        let gameID: String
        let requestEpoch: UInt64
        let attachmentLease: UInt64
        let documentNonce: String
        let credentialEpoch: UInt64
        let ordinal: UInt64

        fileprivate var isValid: Bool {
            PlayerPublishedGameIDPolicy.valid(gameID) &&
                attachmentLease > 0 &&
                PlayerNativeDocumentEpochGate.isWellFormed(documentNonce) &&
                (1...65_535).contains(ordinal)
        }
    }

    enum Terminal: Equatable {
        case sceneAccepted
        case watchdogTimedOut
        case attemptRetired
    }

    private var owner: Owner?
    private var lastOrdinal: UInt64 = 0
    private(set) var terminal: Terminal?

    /// No implicit retirement or ordinal reuse. Invalid requests have no effect.
    /// Epoch zero is permitted: epoch allocation/validation belongs to the host.
    mutating func begin(_ candidate: Owner) -> Bool {
        guard candidate.isValid, candidate.ordinal > lastOrdinal,
              owner == nil || terminal != nil else { return false }
        owner = candidate
        lastOrdinal = candidate.ordinal
        terminal = nil
        return true
    }

    /// A stale callback cannot consume a successor's one terminal slot.
    /// The caller must use this result before any terminal side effect.
    mutating func finish(_ outcome: Terminal, owner candidate: Owner) -> Bool {
        guard let owner, candidate.isValid, owner == candidate,
              terminal == nil else { return false }
        terminal = outcome
        return true
    }
}
