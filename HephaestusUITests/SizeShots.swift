import XCTest

/// Scratch, never merged: real app pictures of games made from sample photos.
final class SizeShots: XCTestCase {
    @MainActor func testDogsea() throws { try shoot("dogsea") }
    @MainActor func testTower() throws { try shoot("tower") }
    @MainActor func testMoto() throws { try shoot("moto") }
    @MainActor func testReady() throws { try shoot(nil) }

    @MainActor func testZDiscover() throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        _ = app.openDiscover()
        Thread.sleep(forTimeInterval: 6)
        keepCreateShot("photo-discover-1", app)
        let ribbon = app.buttons["home.cover.u46ex5"].firstMatch
        for _ in 0..<14 where !(ribbon.exists && ribbon.isHittable) { app.swipeUp(velocity: .slow) }
        guard ribbon.exists else { return }
        ribbon.tap()
        Thread.sleep(forTimeInterval: 14)
        play(app)
        keepCreateShot("photo-ribbon-1", app)
    }

    @MainActor private func play(_ app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: app.windows.firstMatch.frame.width > 700 ? 0.612 : 0.7)).tap()
        Thread.sleep(forTimeInterval: 2)
    }

    @MainActor private func shoot(_ set: String?) throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        app.launchArguments += ["--ui-test-create-entry"]
        if let set {
            app.launchArguments += ["--ui-test-create-sample-pictures"]
            app.launchEnvironment["HEPHAESTUS_PHOTO_SET"] = ProcessInfo.processInfo.environment["PHOTO_DIR"]! + "/" + set + ".json"
        }
        app.openCreatePage()
        Thread.sleep(forTimeInterval: 2)
        app.buttons["create.make"].firstMatch.tap()
        let agree = app.buttons["create.sourceConsent"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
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
        let n = set ?? "ready"
        keepCreateShot("photo-\(n)-1", app)
        play(app)
        keepCreateShot("photo-\(n)-2", app)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("photo-\(n)-3", app)
    }
}
