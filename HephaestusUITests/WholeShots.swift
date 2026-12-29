import XCTest

/// Scratch, never merged: real app pictures of games made from sample photos.
final class WholeShots: XCTestCase {
    @MainActor func testPerson() throws { try shoot("person") }
    @MainActor func testChest() throws { try shoot("chest") }
    @MainActor func testDog() throws { try shoot("dog") }
    @MainActor func testDogs() throws { try shoot("dogs") }
    @MainActor func testFamily() throws { try shoot("family") }
    @MainActor func testMoto() throws { try shoot("moto") }
    @MainActor func testFood() throws { try shoot("food") }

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
        for _ in 0..<4 {
            let retry = app.buttons["player.retry"].firstMatch, again = app.buttons["Retry"].firstMatch
            guard retry.exists || again.exists else { break }
            (retry.exists ? retry : again).tap()
            Thread.sleep(forTimeInterval: 12)
        }
        keepCreateShot("photo-\(set)-2-start", app)
        let web = app.webViews.firstMatch
        _ = web
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-3-game", app)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(set)-4-game", app)
    }
}
