import XCTest

/// Scratch, never merged: real app pictures of plots made from sample photos.
final class PlotShots: XCTestCase {
    @MainActor func testFarm() throws { try shoot("farm", play: true) }
    @MainActor func testPets() throws { try shoot("pets", play: false) }
    @MainActor func testChase() throws { try shoot("chase", play: true) }
    @MainActor func testBreakfast() throws { try shoot("breakfast", play: false) }
    @MainActor func testMixed() throws { try shoot("mixed", play: false) }

    @MainActor private func shoot(_ set: String, play: Bool) throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        app.launchArguments += ["--ui-test-create-entry", "--ui-test-create-sample-pictures"]
        app.launchEnvironment["HEPHAESTUS_PHOTO_SET"] = ProcessInfo.processInfo.environment["PHOTO_DIR"]! + "/" + set + ".json"
        app.launch()
        let tab = app.tabBars.buttons["Create"].firstMatch
        if tab.waitForExistence(timeout: 20) { tab.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["create.preview"].firstMatch.waitForExistence(timeout: 40) || app.buttons["create.make"].waitForExistence(timeout: 5))
        for _ in 0..<5 where !app.descendants(matching: .any)["create.preview"].firstMatch.waitForExistence(timeout: 15) {
            if app.buttons["Try again"].firstMatch.exists { app.buttons["Try again"].firstMatch.tap() }
        }
        Thread.sleep(forTimeInterval: 3)
        keepCreateShot("plot-\(set)-1-page", app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("plot-\(set)-2-ideas", app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1.5)
        keepCreateShot("plot-\(set)-3-game", app)
        guard play else { return }
        app.buttons["create.make"].firstMatch.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90))
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        Thread.sleep(forTimeInterval: 3)
        keepCreateShot("plot-\(set)-4-start", app)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.667)).tap()
        Thread.sleep(forTimeInterval: 4)
        keepCreateShot("plot-\(set)-5-play", app)
    }
}
