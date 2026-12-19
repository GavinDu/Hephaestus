import Foundation

/// Pure ownership policy for one prepared native document, before or after
/// attachment. No authority is issued here: the shipping pool must authenticate
/// the document and invoke transitions synchronously. No logging or UI effects.
struct PlayerFirstSceneDocumentHandoff {
    typealias Arbiter = PlayerFirstSceneTerminalArbiter

    struct Document: Equatable {
        let gameID: String
        let documentNonce: String
        let credentialEpoch: UInt64
        let ordinal: UInt64

        fileprivate var isValid: Bool {
            PlayerPublishedGameIDPolicy.valid(gameID) &&
                PlayerNativeDocumentEpochGate.isWellFormed(documentNonce) &&
                (1...65_535).contains(ordinal)
        }
    }

    private var lastOrdinal: UInt64 = 0
    private var arbiter = Arbiter()
    private(set) var document: Document?
    private(set) var attachedOwner: Arbiter.Owner?
    private(set) var terminal: Arbiter.Terminal?

    mutating func prepare(_ candidate: Document) -> Bool {
        guard candidate.isValid, candidate.ordinal > lastOrdinal,
              document == nil || terminal != nil else { return false }
        document = candidate
        lastOrdinal = candidate.ordinal
        attachedOwner = nil
        terminal = nil
        return true
    }

    /// A prepared document has no attachment lease. Do not fabricate one.
    mutating func retirePrepared(_ candidate: Document) -> Bool {
        guard document == candidate, attachedOwner == nil, terminal == nil else { return false }
        terminal = .attemptRetired
        return true
    }

    /// Exactly one transfer, preserving the complete prepared identity.
    mutating func attach(_ candidate: Document, requestEpoch: UInt64,
                         attachmentLease: UInt64) -> Bool {
        guard document == candidate, attachedOwner == nil, terminal == nil,
              attachmentLease > 0 else { return false }
        let owner = Arbiter.Owner(gameID: candidate.gameID, requestEpoch: requestEpoch,
                                 attachmentLease: attachmentLease,
                                 documentNonce: candidate.documentNonce,
                                 credentialEpoch: candidate.credentialEpoch,
                                 ordinal: candidate.ordinal)
        guard arbiter.begin(owner) else { return false }
        attachedOwner = owner
        return true
    }

    mutating func finish(_ outcome: Arbiter.Terminal, owner: Arbiter.Owner) -> Bool {
        guard attachedOwner == owner, terminal == nil,
              arbiter.finish(outcome, owner: owner) else { return false }
        terminal = outcome
        return true
    }
}
