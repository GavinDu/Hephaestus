import XCTest

/// TEMPORARY controls for #849; removed before review.
final class Diag849Tests: XCTestCase {
    private let cycles = 20
    private let fd = open("/tmp/diag849.log", O_WRONLY | O_APPEND | O_CREAT, 0o666)

    private func mark(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        f.timeZone = TimeZone(identifier: "UTC")
        let t = "D849 \(f.string(from: Date())) MARK \(s)\n"
        _ = t.withCString { write(fd, $0, strlen($0)) }
        print("C849 \(s)")
    }

    @MainActor private func turn(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        XCUIDevice.shared.orientation = .landscapeLeft
        var end = Date().addingTimeInterval(8)
        while window.frame.width <= window.frame.height && Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.orientation = .portrait
        end = Date().addingTimeInterval(8)
        while window.frame.width >= window.frame.height && Date() < end { Thread.sleep(forTimeInterval: 0.2) }
    }

    @MainActor private func launchGrid() -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 6)
        return app
    }

    /// Our app, first tap after each turn, on a spot with no control.
    @MainActor func testOurAppAfterTurn() {
        let app = launchGrid()
        for i in 1...cycles {
            turn(app)
            Thread.sleep(forTimeInterval: 3)
            mark("ours-turn \(i)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        mark("ours-turn end")
    }

    /// Our app, the same taps with no turn before them.
    @MainActor func testOurAppNoTurn() {
        let app = launchGrid()
        for i in 1...cycles {
            Thread.sleep(forTimeInterval: 3)
            mark("ours-still \(i)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        mark("ours-still end")
    }

    /// Our app, a slower press like a finger's, first after each turn.
    @MainActor func testOurAppSlowPressAfterTurn() {
        let app = launchGrid()
        for i in 1...cycles {
            turn(app)
            Thread.sleep(forTimeInterval: 3)
            mark("ours-press \(i)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).press(forDuration: 0.3)
            Thread.sleep(forTimeInterval: 0.6)
        }
        mark("ours-press end")
    }

    /// Apple's Settings, first tap after each turn. Alternates two rows and
    /// reads which one ended up selected.
    @MainActor func testSettingsAfterTurn() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()
        Thread.sleep(forTimeInterval: 5)
        let names = ["General", "Accessibility"]
        func row(_ n: String) -> XCUIElement {
            let b = app.buttons.matching(NSPredicate(format: "label == %@", n)).firstMatch
            if b.exists { return b }
            let c = app.cells.containing(.staticText, identifier: n).firstMatch
            return c.exists ? c : app.staticTexts[n].firstMatch
        }
        print("C849 SETTINGS-TREE \(app.debugDescription.prefix(6000))")
        var lost = 0
        for i in 1...cycles {
            let name = names[i % 2]
            turn(app)
            Thread.sleep(forTimeInterval: 2)
            let r = row(name)
            guard r.waitForExistence(timeout: 5), r.isHittable else { mark("settings \(i) unreachable"); continue }
            mark("settings \(i) tap \(name) at \(r.frame)")
            r.tap()
            Thread.sleep(forTimeInterval: 1.5)
            let bars = app.navigationBars.allElementsBoundByIndex.map { "\($0.identifier)" }
            let ok = bars.contains(name)
            if !ok { lost += 1 }
            mark("settings \(i) shown=\(ok) bars=\(bars) selected=\(row(name).isSelected)")
        }
        mark("settings end lost=\(lost)")
    }
}
