import Testing
@testable import Hephaestus

struct CreatorDirectoryNormalDonePolicyTests {
    @Test func ordinaryDoneDoesNotNavigateToProfile() {
        var gate = CreatorNestedGuestSignInGate()
        gate.cancelForNormalDone()
        #expect(!gate.consumeAfterDirectoryDismiss())
    }

    @Test func normalDoneRetiresPendingGuestNavigation() {
        var gate = CreatorNestedGuestSignInGate()
        #expect(gate.requestAfterInnerCreatorDismiss())
        gate.cancelForNormalDone()
        #expect(!gate.consumeAfterDirectoryDismiss())
        #expect(gate.requestAfterInnerCreatorDismiss())
        #expect(gate.consumeAfterDirectoryDismiss())
        #expect(!gate.consumeAfterDirectoryDismiss())
    }
}
