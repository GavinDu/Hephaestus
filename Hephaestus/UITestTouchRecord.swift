#if DEBUG
import UIKit

/// For UI tests only: writes down how the system ended each touch the app
/// received, before any view or gesture sees it.
///
/// XCTest plays every tap through a new virtual touchscreen. When the
/// simulator registers that touchscreen late, it takes the tap back: the app
/// gets a touch-down, then a cancel, and never a touch-up (#849). A finger on
/// a real screen has no such step. The record lets a test tell "the simulator
/// took the tap back" from "the app got the tap and did nothing".
///
/// It only observes, exists only in Debug builds, and stays off unless a UI
/// test passes a file path. No positions or content are written.
@MainActor
enum UITestTouchRecord {
    static let environmentKey = "HEPHAESTUS_UITEST_TOUCH_RECORD"

    enum Outcome: String {
        /// The app received the whole tap.
        case delivered
        /// The system cancelled the touch before it was lifted.
        case withdrawn
    }

    static func outcome(of phase: UITouch.Phase) -> Outcome? {
        switch phase {
        case .ended: return .delivered
        case .cancelled: return .withdrawn
        default: return nil
        }
    }

    private static var file: Int32 = -1

    static func startIfRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        guard file < 0, let path = environment[environmentKey], !path.isEmpty else { return }
        file = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard file >= 0,
              let original = class_getInstanceMethod(
                UIApplication.self, #selector(UIApplication.sendEvent(_:))),
              let recording = class_getInstanceMethod(
                UIApplication.self, #selector(UIApplication.uiTestRecordingSendEvent(_:)))
        else { return }
        method_exchangeImplementations(original, recording)
    }

    fileprivate static func note(_ event: UIEvent) {
        guard event.type == .touches else { return }
        for touch in event.allTouches ?? [] {
            guard let outcome = outcome(of: touch.phase) else { continue }
            let line = outcome.rawValue + "\n"
            _ = line.withCString { write(file, $0, strlen($0)) }
        }
    }
}

extension UIApplication {
    /// Swapped with `sendEvent(_:)` while recording, so the inner call below
    /// runs the original.
    @objc fileprivate func uiTestRecordingSendEvent(_ event: UIEvent) {
        UITestTouchRecord.note(event)
        uiTestRecordingSendEvent(event)
    }
}
#endif
