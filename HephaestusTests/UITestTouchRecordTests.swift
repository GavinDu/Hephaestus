import Testing
import UIKit
@testable import Hephaestus

#if DEBUG
/// A UI test may replay a tap only when the record says `withdrawn`, so a tap
/// that reached the app must never be recorded that way (#849).
@MainActor
struct UITestTouchRecordTests {
    @Test func onlyACancelledTouchCountsAsWithdrawn() {
        #expect(UITestTouchRecord.outcome(of: .cancelled) == .withdrawn)
        #expect(UITestTouchRecord.outcome(of: .ended) == .delivered)
        for unfinished in [UITouch.Phase.began, .moved, .stationary] {
            #expect(UITestTouchRecord.outcome(of: unfinished) == nil)
        }
    }

    @Test func recordWordsMatchWhatTheUITestReads() {
        #expect(UITestTouchRecord.environmentKey == "HEPHAESTUS_UITEST_TOUCH_RECORD")
        #expect(UITestTouchRecord.Outcome.withdrawn.rawValue == "withdrawn")
    }
}
#endif
