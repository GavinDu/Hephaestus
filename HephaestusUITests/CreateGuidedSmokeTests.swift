import XCTest

/// The guided flow on the local fake backend: a new creator makes a
/// playable game with one tap, or page by page, with nothing typed and no
/// picture. Screenshots are kept for review.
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

    /// Create on its first guided page.
    @MainActor
    private func openGuided() -> XCUIApplication {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-create-entry")
        openCreate(app)
        // The first request on a freshly booted simulator can fail, and
        // Create then stays on the form for your own game; open it again.
        let first = app.buttons["create.play.pop"].firstMatch
        for attempt in 1...2 where !first.waitForExistence(timeout: 25) {
            print("CREATE: quick start not offered yet, reopening (attempt \(attempt))")
            app.terminate()
            openCreate(app)
        }
        XCTAssertTrue(first.waitForExistence(timeout: 25),
                      "A backend with the guided questions should open Create on Quick start.")
        return app
    }

    /// Picks an answer the way a finger does: brings it into view, clear of
    /// the bar at the bottom, and taps its middle.
    ///
    /// Where it is on screen decides whether it is in reach, not
    /// `isHittable`. The page scrolls behind that bar, and XCTest calls an
    /// answer under it hittable, so its tap lands on Make instead. It also
    /// calls a cast card in plain sight in its row not hittable.
    @MainActor
    private func pick(_ id: String, row: String? = nil, in app: XCUIApplication) {
        let answer = app.buttons[id].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "\(id) should be offered.")
        let page = app.scrollViews["create.pick.root"].firstMatch
        let bar = app.buttons["create.make"].firstMatch.frame.minY
        for _ in 0..<8 where answer.frame.maxY > bar - 8 {
            drag(page, from: CGVector(dx: 0.5, dy: 0.6), to: CGVector(dx: 0.5, dy: 0.4))
        }
        XCTAssertLessThanOrEqual(answer.frame.maxY, bar, "\(id) should clear the bar at the bottom.")
        var sides = page.frame
        if let row {
            let place = app.scrollViews[row].firstMatch
            sides = place.frame
            // Half a row at a time: a flick runs past the answer.
            for _ in 0..<16 where !within(sides, answer.frame) {
                let ahead = answer.frame.midX > sides.midX
                drag(place, from: CGVector(dx: ahead ? 0.75 : 0.25, dy: 0.5),
                     to: CGVector(dx: ahead ? 0.25 : 0.75, dy: 0.5))
            }
        }
        XCTAssertTrue(within(sides, answer.frame), "\(id) should be in view: \(answer.frame) in \(sides)")
        XCTAssertGreaterThanOrEqual(answer.frame.height, 43.5)
        print("CREATE: picking \(id) at \(answer.frame), hittable \(answer.isHittable)")
        app.tapReceived(answer, atCenter: true)
        XCTAssertTrue(answer.isSelected, "\(id) should be picked.")
    }

    private func within(_ sides: CGRect, _ answer: CGRect) -> Bool {
        answer.minX >= sides.minX - 1 && answer.maxX <= sides.maxX + 1
    }

    @MainActor
    private func drag(_ view: XCUIElement, from: CGVector, to: CGVector) {
        view.coordinate(withNormalizedOffset: from).press(
            forDuration: 0.05, thenDragTo: view.coordinate(withNormalizedOffset: to),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    @MainActor
    private func next(_ app: XCUIApplication, to step: String) {
        app.buttons["create.next"].firstMatch.tap()
        let page = app.buttons["create.step.\(step)"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 5) && page.isSelected, "Next should open \(step).")
    }

    /// Makes the game and waits until it is on screen, being played.
    @MainActor
    private func makeAndPlay(_ app: XCUIApplication, shot: String) {
        app.buttons["create.make"].firstMatch.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90),
                      "The picks should become a game that opens to play.")
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        XCTAssertFalse(app.buttons["player.retry"].exists, "The new game should load without an error.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "\(shot)-start")
        // Start it, so the picture shows the game being played.
        let web = app.webViews.firstMatch
        let start = web.buttons["▶ Start"].firstMatch
        if start.exists { start.tap() }
        else { web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        Thread.sleep(forTimeInterval: 3)
        keep(app, shot)
        app.buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["create.done.title"].waitForExistence(timeout: 15))
    }

    /// The fast path: open Create, tap Make.
    @MainActor
    func testOneTapMakesAPlayableGame() throws {
        let app = openGuided()
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.exists && make.isEnabled && make.isHittable,
                      "Every question starts answered, so Make is ready at once.")
        XCTAssertFalse(app.switches["create.sourceConsent"].firstMatch.exists,
                       "Nothing is uploaded, so no permission is asked.")
        makeAndPlay(app, shot: "create-guided-quick-game")
    }

    /// Every page in turn. Each keeps what was picked, and the preview says
    /// what the game has become.
    @MainActor
    func testPageByPageMakesTheGameThatWasPicked() throws {
        let app = openGuided()
        // The pictures come from the backend.
        Thread.sleep(forTimeInterval: 3)
        keep(app, "create-guided-1-play")
        XCTAssertFalse(app.buttons["create.back"].firstMatch.exists)
        pick("create.play.catch", in: app)

        next(app, to: "world")
        let world = app.buttons["create.world.snow"].firstMatch
        XCTAssertTrue(world.waitForExistence(timeout: 5) && world.isHittable,
                      "The worlds should be in reach without scrolling.")
        pick("create.world.snow", in: app)
        Thread.sleep(forTimeInterval: 2)
        keep(app, "create-guided-2-world")

        next(app, to: "cast")
        XCTAssertFalse(app.buttons["create.dodge.more/crab"].firstMatch.exists,
                       "Catching has nothing to dodge, so it isn't asked.")
        pick("create.hero.more/cat", row: "create.hero", in: app)
        pick("create.catch.more/gem", row: "create.catch", in: app)
        Thread.sleep(forTimeInterval: 2)
        keep(app, "create-guided-3-cast")

        next(app, to: "feel")
        pick("create.level.easy", in: app)
        pick("create.progress.path", in: app)
        keep(app, "create-guided-4-feel")

        next(app, to: "look")
        XCTAssertFalse(app.buttons["create.next"].firstMatch.exists)
        Thread.sleep(forTimeInterval: 2)
        pick("create.look.sticker", in: app)
        keep(app, "create-guided-5-look")

        let preview = app.descendants(matching: .any)["create.preview"].firstMatch
        XCTAssertTrue(preview.label.contains("You are the cat") && preview.label.contains("gem"), preview.label)
        XCTAssertTrue(preview.label.contains("Sticker"), preview.label)

        app.buttons["create.back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create.level.easy"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["create.level.easy"].firstMatch.isSelected, "Picks are kept.")
        makeAndPlay(app, shot: "create-guided-picked-game")
    }

    /// The look follows the way to play, and a creator can still bring
    /// their own idea with the same questions.
    @MainActor
    func testLooksRedrawTheGameAndYourOwnIsOneTapAway() throws {
        let app = openGuided()
        pick("create.play.whack", in: app)
        app.buttons["create.step.look"].firstMatch.tap()
        pick("create.look.neon", in: app)
        XCTAssertFalse(app.buttons["create.look.pixel"].firstMatch.exists, "Pixel art doesn't suit tapping.")
        Thread.sleep(forTimeInterval: 3)
        keep(app, "create-guided-neon")
        app.buttons["create.step.play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create.play.whack"].firstMatch.waitForExistence(timeout: 5))

        for _ in 0..<4 { app.scrollViews["create.pick.root"].firstMatch.swipeDown() }
        app.openOwnContentOnCreate()
        XCTAssertTrue(app.textFields["create.idea"].firstMatch.waitForExistence(timeout: 5))
        keep(app, "create-guided-own")
        for _ in 0..<4 { app.scrollViews["create.pick.root"].firstMatch.swipeDown() }
        app.buttons["create.mode.guided"].firstMatch.tap()
        let care = app.buttons["create.play.whack"].firstMatch
        XCTAssertTrue(care.waitForExistence(timeout: 5) && care.isSelected, "Picks are kept when switching.")
    }
}
