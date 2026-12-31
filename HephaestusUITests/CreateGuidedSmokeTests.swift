import XCTest

/// Create with no pictures at all, on the local fake backend: the
/// recommended game is ready at once, and every part of it is a tap away.
/// Screenshots are kept for review.
final class CreateGuidedSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        if let run = testRun, run.totalFailureCount > 0, let app {
            keepCreateShot("create-guided-on-failure", app)
        }
        app = nil
        try super.tearDownWithError()
    }

    @MainActor
    private func openPage(signedInAs user: String? = "fake-mika") -> XCUIApplication {
        let app = XCUIApplication.hephaestus(signedInAs: user)
        self.app = app
        app.launchArguments.append("--ui-test-create-entry")
        app.openCreatePage()
        return app
    }

    /// The fast path: open Create, tap Make.
    @MainActor
    func testOneTapMakesAPlayableGame() throws {
        let app = openPage()
        Thread.sleep(forTimeInterval: 3)
        keepCreateShot("create-guided-1-page", app)
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.exists && make.isEnabled && make.isHittable,
                      "There is a whole game from the start, so Make is ready at once.")
        make.tap()
        app.playNewCreateGame(shot: "create-guided-quick-game", in: self)
        XCTAssertEqual(app.staticTexts["create.post.status"].firstMatch.label,
                       "It's in Discover with its comic. Anyone can play it.")
    }

    /// Keeping a game is a choice nobody has to make, and posting it later is
    /// one tap.
    @MainActor
    func testOnlyMeStaysPrivateUntilItIsPosted() throws {
        let app = openPage()
        let audience = app.buttons["create.audience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(audience.frame.height, 43.5)
        audience.tap()
        let onlyMe = app.buttons["Only me"].firstMatch
        XCTAssertTrue(onlyMe.waitForExistence(timeout: 5))
        keepCreateShot("create-guided-8-audience", app)
        onlyMe.tap()
        let make = app.buttons["create.make"].firstMatch
        let renamed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Make my game'"), object: make)
        XCTAssertEqual(XCTWaiter.wait(for: [renamed], timeout: 5), .completed, make.label)
        keepCreateShot("create-guided-9-only-me", app)
        make.tap()
        app.playNewCreateGame(shot: "create-guided-private-game", in: self)
        let status = app.staticTexts["create.post.status"].firstMatch
        XCTAssertEqual(status.label, "Only you can see it.")
        let post = app.buttons["create.post.post"].firstMatch
        for _ in 0..<4 where !post.isHittable { app.swipeUp() }
        post.tap()
        let posted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "It's in Discover with its comic. Anyone can play it."), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [posted], timeout: 20), .completed, status.label)
        keepCreateShot("create-guided-10-posted-later", app)
    }

    /// Part by part. Each change keeps the others, and the page says what
    /// the game has become.
    @MainActor
    func testPartByPartMakesTheGameThatWasPicked() throws {
        let app = openPage()
        app.pickCreate("catch", of: "play", shot: "create-guided-2-play", in: self)
        XCTAssertFalse(app.buttons["create.row.dodge"].firstMatch.exists, "Catching has nothing to avoid.")
        app.pickCreate("more/cat", of: "hero", shot: "create-guided-3-hero", in: self)
        app.pickCreate("snow", of: "pack", shot: "create-guided-4-world", in: self)
        app.pickCreate("easy", of: "level", shot: "create-guided-5-level", in: self)
        app.pickCreate("sticker", of: "style", shot: "create-guided-6-look", in: self)
        app.tapCreate("create.more")
        app.pickCreate("path", of: "progress")

        let preview = app.descendants(matching: .any)["create.preview"].firstMatch
        XCTAssertTrue(preview.label.contains("You are the cat") && preview.label.contains("Snow day"), preview.label)
        XCTAssertTrue(preview.label.contains("Sticker"), preview.label)
        keepCreateShot("create-guided-7-picked", app)
        app.buttons["create.make"].firstMatch.tap()
        app.playNewCreateGame(shot: "create-guided-picked-game", in: self)
    }

    /// An adventure with four things to collect and three to avoid.
    @MainActor
    func testSeveralThingsToCollectAndAvoid() throws {
        let app = openPage()
        let preview = app.descendants(matching: .any)["create.preview"].firstMatch
        XCTAssertTrue(preview.label.contains("Adventure"), preview.label)
        XCTAssertTrue(app.buttons["create.row.trail"].firstMatch.exists && app.buttons["create.row.meet"].firstMatch.exists)
        app.pickCreateSeveral(["ocean/shell", "space/star"], of: "catch", shot: "create-guided-11-collect", in: self)
        app.pickCreateSeveral(["space/asteroid", "ocean/jellyfish"], of: "dodge", shot: "create-guided-12-avoid", in: self)
        for thing in ["carrot", "strawberry", "shell", "star", "rain cloud", "asteroid", "jellyfish"] {
            XCTAssertTrue(preview.label.contains("the \(thing)"), "\(thing): \(preview.label)")
        }
        keepCreateShot("create-guided-13-several", app)
        app.buttons["create.make"].firstMatch.tap()
        app.playNewCreateGame(shot: "create-guided-several-game", in: self)
    }

    /// The look follows the way to play, and one tap brings the
    /// recommendation back.
    @MainActor
    func testChangesFitTogetherAndCanBeUndone() throws {
        let app = openPage()
        XCTAssertFalse(app.buttons["create.row.play"].firstMatch.exists, "The game starts as an adventure, and other ways to play wait.")
        app.openCreateAdvanced()
        let recommended = app.buttons["create.row.play"].firstMatch.value as? String
        app.pickCreate("whack", of: "play")
        app.tapCreate("create.row.style")
        XCTAssertTrue(app.buttons["create.look.neon"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["create.look.pixel"].firstMatch.exists, "Pixel art doesn't suit tapping.")
        app.buttons["create.look.neon"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create.sheet.done"].firstMatch.waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("create-guided-neon", app)

        app.tapCreate("create.reset")
        XCTAssertEqual(app.buttons["create.row.play"].firstMatch.value as? String, recommended)
        XCTAssertFalse(app.buttons["create.reset"].firstMatch.exists)
    }

    /// Signed out, the whole page works; only making the game asks to sign
    /// in, and nothing is sent.
    @MainActor
    func testSignedOutStillSeesTheRecommendedGame() throws {
        let app = openPage(signedInAs: nil)
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.isEnabled && make.label.contains("Sign in"), make.label)
        XCTAssertTrue(app.buttons["create.pick.chooseDrawing"].firstMatch.exists)
        app.pickCreate("wander", of: "play")
        keepCreateShot("create-guided-signed-out", app)
    }
}
