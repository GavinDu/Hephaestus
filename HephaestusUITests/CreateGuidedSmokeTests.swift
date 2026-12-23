import XCTest

/// Quick start on the local fake backend: a new creator makes a playable
/// game in three taps, with nothing typed and no picture. Screenshots are
/// kept for review.
final class CreateGuidedSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        if let run = testRun, run.totalFailureCount > 0, let app {
            keep(app, "create-guided-on-failure")
        }
        app = nil
        try super.tearDownWithError()
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func openCreate(_ app: XCUIApplication) {
        app.launch()
        if UIDevice.current.userInterfaceIdiom == .phone {
            let tab = app.tabBars.buttons["Create"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 20))
            tab.tap()
        }
    }

    @MainActor
    func testThreeTapsMakeAPlayableGame() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-create-entry")
        openCreate(app)

        // The first request on a freshly booted simulator can fail, and
        // Create then stays on the form for your own game; open it again.
        let tapIt = app.buttons["create.play.pop"].firstMatch
        for attempt in 1...2 where !tapIt.waitForExistence(timeout: 25) {
            print("CREATE: quick start not offered yet, reopening (attempt \(attempt))")
            app.terminate()
            openCreate(app)
        }
        XCTAssertTrue(tapIt.waitForExistence(timeout: 25),
                      "A backend with the short questions should open Create on Quick start.")
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.exists && make.isEnabled && make.isHittable,
                      "Every question starts answered, so Make is ready at once.")
        // The pictures come from the backend.
        Thread.sleep(forTimeInterval: 3)
        keep(app, "create-guided-start")

        // One: how it plays.
        XCTAssertGreaterThanOrEqual(tapIt.frame.height, 43.5)
        tapIt.tap()
        XCTAssertTrue(tapIt.isSelected)
        // Two: where it happens.
        let world = app.buttons["create.world.ocean"].firstMatch
        XCTAssertTrue(world.waitForExistence(timeout: 5) && world.isHittable,
                      "The worlds should be in reach without scrolling.")
        world.tap()
        XCTAssertTrue(world.isSelected)
        // The look follows the way to play: neon suits tapping, pixel doesn't.
        XCTAssertTrue(app.buttons["create.look.neon"].firstMatch.exists)
        XCTAssertFalse(app.buttons["create.look.pixel"].firstMatch.exists)
        XCTAssertFalse(app.switches["create.sourceConsent"].firstMatch.exists,
                       "Nothing is uploaded, so no permission is asked.")
        keep(app, "create-guided-picked")
        // Three: make it.
        make.tap()

        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90),
                      "The picks should become a game that opens to play.")
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        XCTAssertFalse(app.buttons["player.retry"].exists, "The new game should load without an error.")
        Thread.sleep(forTimeInterval: 2)
        // Start it, so the picture shows the game being played.
        app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 3)
        keep(app, "create-guided-game")
        app.buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["create.done.title"].waitForExistence(timeout: 15))
    }

    /// Changing the look redraws the worlds in it, and a creator can still
    /// bring their own idea.
    @MainActor
    func testLooksRedrawTheWorldsAndYourOwnIsOneTapAway() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-create-entry")
        openCreate(app)
        let care = app.buttons["create.play.whack"].firstMatch
        for _ in 1...2 where !care.waitForExistence(timeout: 25) {
            app.terminate()
            openCreate(app)
        }
        XCTAssertTrue(care.waitForExistence(timeout: 25))
        care.tap()
        let neon = app.buttons["create.look.neon"].firstMatch
        XCTAssertTrue(neon.waitForExistence(timeout: 5))
        for _ in 0..<4 where !neon.isHittable { app.scrollViews.firstMatch.swipeUp() }
        neon.tap()
        XCTAssertTrue(neon.isSelected)
        Thread.sleep(forTimeInterval: 3)
        keep(app, "create-guided-neon")

        for _ in 0..<4 { app.scrollViews.firstMatch.swipeDown() }
        app.openOwnContentOnCreate()
        XCTAssertTrue(app.textFields["create.idea"].firstMatch.waitForExistence(timeout: 5))
        keep(app, "create-guided-own")
        app.buttons["create.mode.guided"].firstMatch.tap()
        XCTAssertTrue(care.waitForExistence(timeout: 5) && care.isSelected, "Picks are kept when switching.")
    }
}
