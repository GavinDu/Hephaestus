import Testing
@testable import Hephaestus

struct CreatorDirectoryNormalDonePolicyTests {
    @Test func ordinaryDoneDoesNotNavigateToProfile() {
        var gate = CreatorNestedGuestSignInGate()
        gate.cancelForNormalDone()
        let shouldNavigate = gate.consumeAfterDirectoryDismiss()
        #expect(!shouldNavigate)
    }

    @Test func normalDoneRetiresPendingGuestNavigation() {
        var gate = CreatorNestedGuestSignInGate()
        let firstRequest = gate.requestAfterInnerCreatorDismiss()
        #expect(firstRequest)
        gate.cancelForNormalDone()
        let cancelledNavigation = gate.consumeAfterDirectoryDismiss()
        #expect(!cancelledNavigation)
        let nextRequest = gate.requestAfterInnerCreatorDismiss()
        #expect(nextRequest)
        let nextNavigation = gate.consumeAfterDirectoryDismiss()
        #expect(nextNavigation)
        let repeatedNavigation = gate.consumeAfterDirectoryDismiss()
        #expect(!repeatedNavigation)
    }
}
