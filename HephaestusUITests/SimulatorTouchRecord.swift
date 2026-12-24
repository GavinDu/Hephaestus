import XCTest

/// Reads the app's own record of how each touch ended (`UITestTouchRecord`),
/// so a tap that the simulator took back is not mistaken for an app failure.
///
/// XCTest plays each tap through a new virtual touchscreen, and the simulator
/// sometimes registers it too late: the app gets a touch-down and a cancel,
/// never a touch-up, and no control can act on that (#849). It happens most
/// on the first tap after a launch or a rotation. Only that proven case is
/// played again. A tap the app received in full is never repeated, so a
/// control that ignores a real tap still fails its test.
enum SimulatorTouchRecord {
    static let environmentKey = "HEPHAESTUS_UITEST_TOUCH_RECORD"
    /// One file per test run, emptied for each app a test creates. The app
    /// and the test runner share the Mac's /tmp in the simulator.
    private static let path = "/tmp/hephaestus-uitest-touches-\(getpid()).log"

    static func attach(to app: XCUIApplication) {
        try? "".write(toFile: path, atomically: false, encoding: .utf8)
        app.launchEnvironment[environmentKey] = path
    }

    static func outcomes() -> [Substring] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n")
    }
}

extension XCUIApplication {
    /// One tap, as a person makes it. Plays it again only when the record
    /// shows that the simulator withdrew it, at most twice.
    /// `atCenter` puts the finger on the middle of what is on screen, for a
    /// view that XCTest can see but calls out of reach.
    func tapReceived(_ element: XCUIElement, atCenter: Bool = false,
                     file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 1...3 {
            let seen = SimulatorTouchRecord.outcomes().count
            if atCenter { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            else { element.tap() }
            let deadline = Date().addingTimeInterval(3)
            while SimulatorTouchRecord.outcomes().count == seen && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            let new = SimulatorTouchRecord.outcomes().dropFirst(seen)
            print("UI_TAP_RECORD attempt=\(attempt) outcomes=\(new.joined(separator: ","))")
            // Delivered, or no record at all: the caller's own check decides.
            guard !new.isEmpty, new.allSatisfy({ $0 == "withdrawn" }) else { return }
        }
        XCTFail("The simulator withdrew this tap three times, so the app never received it.",
                file: file, line: line)
    }
}
