import XCTest

/// Scratch, never merged: real app pictures of games made from sample photos.
final class PhotoGamesShots: XCTestCase {
    @MainActor func testCat() throws { try shoot("cat") }
    @MainActor func testCoffee() throws { try shoot("coffee") }
    @MainActor func testOldhouse() throws { try shoot("oldhouse") }
    @MainActor func testDogtower() throws { try shoot("dogtower") }
    @MainActor func testButterfly() throws { try shoot("butterfly") }
    @MainActor func testFruits() throws { try shoot("fruits") }
    @MainActor func testFlower() throws { try shoot("flower") }
    @MainActor func testMotorcycle() throws { try shoot("motorcycle") }

    @MainActor private func shoot(_ set: String) throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        app.launchArguments += ["--ui-test-create-entry", "--ui-test-create-sample-pictures"]
        app.launchEnvironment["HEPHAESTUS_PHOTO_SET"] = ProcessInfo.processInfo.environment["PHOTO_DIR"]! + "/" + set + ".json"
        app.openCreatePage()
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-1-page", app)
        app.buttons["create.make"].firstMatch.tap()
        let agree = app.buttons["create.sourceConsent"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5))
        agree.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90))
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-2-start", app)
        let web = app.webViews.firstMatch
        let start = web.buttons["▶ Start"].firstMatch
        if start.exists { start.tap() } else { web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-3-game", app)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-4-game", app)
    }
}
