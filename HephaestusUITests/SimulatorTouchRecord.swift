import XCTest

/// Reads the app's own record of how each touch ended (`UITestTouchRecord`),
/// so a tap that the simulator took back is not mistaken for an app failure.
///
/// XCTest plays each tap through a new virtual touchscreen, and the simulator
/// sometimes registers it too late: the app gets a touch-down and a cancel,
/// never a touch-up, and no control can act on that (#849). Only that proven
/// case is played again. A tap the app received in full is never repeated,
/// so a control that ignores a real tap still fails its test.
struct SimulatorTouchRecord {
    private static let withdrawn = "withdrawn"
    private let path = "/tmp/hephaestus-uitest-touches-\(UUID().uuidString).log"

    func attach(to app: XCUIApplication) {
        app.launchEnvironment["HEPHAESTUS_UITEST_TOUCH_RECORD"] = path
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }

    private func outcomes() -> [Substring] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n")
    }

    /// One tap, as a person makes it. Plays it again only when the record
    /// shows that the simulator withdrew it, at most twice.
    @MainActor
    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 1...3 {
            let seen = outcomes().count
            element.tap()
            let deadline = Date().addingTimeInterval(3)
            while outcomes().count == seen && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            let new = outcomes().dropFirst(seen)
            print("UI_TAP_RECORD attempt=\(attempt) outcomes=\(new.joined(separator: ","))")
            // Delivered, or no record at all: the caller's own check decides.
            guard !new.isEmpty, new.allSatisfy({ $0 == Self.withdrawn }) else { return }
        }
        XCTFail("The simulator withdrew this tap three times, so the app never received it.",
                file: file, line: line)
    }
}
