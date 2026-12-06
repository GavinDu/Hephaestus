import Testing
import UIKit
@testable import Hephaestus

@MainActor
struct GridCommentsNativeButtonTests {
    #if DEBUG
    @Test func cancellationWitnessSeparatesCancelledEndedAndOtherWithoutUnboundedCounts() {
        let mixed = GridCommentsCancellationWitness.summarize([.cancelled, .ended, .stationary, .began])
        #expect(mixed.cancelled == 1)
        #expect(mixed.ended == 1)
        #expect(mixed.other == 2)
        #expect(!mixed.truncated)
        let empty = GridCommentsCancellationWitness.summarize([])
        #expect(empty == .init())
        let bounded = GridCommentsCancellationWitness.summarize(Array(repeating: .cancelled, count: 17))
        #expect(bounded.cancelled == 16)
        #expect(bounded.truncated)
    }
    #endif

    @Test func primaryActionUsesExactlyOneCurrentCallback() {
        var first = 0
        var second = 0
        let coordinator = GridCommentsNativeButton.Coordinator { first += 1 }
        let button = GridCommentsNativeButton.makeControl(coordinator: coordinator)
        button.sendActions(for: .primaryActionTriggered)
        #expect(first == 1)
        #expect(second == 0)
        coordinator.action = { second += 1 }
        button.sendActions(for: .primaryActionTriggered)
        #expect(first == 1)
        #expect(second == 1)
        GridCommentsNativeButton.dismantleUIView(button, coordinator: coordinator)
        button.sendActions(for: .primaryActionTriggered)
        #expect(second == 1)
    }

    @Test func controlExposesOneNativeAccessibleButton() {
        let coordinator = GridCommentsNativeButton.Coordinator {}
        let button = GridCommentsNativeButton.makeControl(coordinator: coordinator)
        #expect(button.isAccessibilityElement)
        #expect(button.accessibilityIdentifier == "grid.game.social.comments")
        #expect(button.accessibilityLabel == "View comments")
        #expect(button.accessibilityTraits.contains(.button))
        #expect(button.configuration?.image != nil)
        #expect(GameFeedCardSocialActionLayout.minimumHitSize >= 44)
        GridCommentsNativeButton.dismantleUIView(button, coordinator: coordinator)
    }
}
