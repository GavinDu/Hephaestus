import XCTest

/// The Instagram-style Home feed on a real simulator. Runs against the
/// local fake backend in CI (tools/fake-backend): fake creators with
/// names, posters, likes and comments. Screenshots are kept for review.
final class HomeFeedSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
        if let run = testRun, run.totalFailureCount > 0, let app {
            keep(app, "home-on-failure")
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

    private func firstElement(_ app: XCUIApplication, prefix: String, type: XCUIElement.ElementType = .any) -> XCUIElement {
        app.descendants(matching: type)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .firstMatch
    }

    @MainActor
    func testHomeShowsPhotoStylePostsAndPlaysAGame() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["home.title"].firstMatch.waitForExistence(timeout: 20),
                      "The app should open on Home.")
        let play = firstElement(app, prefix: "home.post.play.", type: .button)
        // The first request on a freshly booted simulator can fail; Home
        // offers Try again, so use it a bounded number of times, as a
        // person would. A feed that never loads still fails the test.
        let retry = app.buttons["home.retry"].firstMatch
        for attempt in 1...3 where !play.waitForExistence(timeout: 20) {
            guard retry.exists else { continue }
            print("HOME: feed error, tapping Try again (attempt \(attempt))")
            retry.tap()
        }
        XCTAssertTrue(play.waitForExistence(timeout: 20), "Home should show at least one playable post.")

        // Instagram anatomy on the first post: creator header, poster with
        // Play, like / comment / share / save, likes line and caption.
        for prefix in ["home.post.creator.", "home.post.like.", "home.post.comments.",
                       "home.post.save.", "home.post.title."] {
            XCTAssertTrue(firstElement(app, prefix: prefix).waitForExistence(timeout: 10),
                          "Missing \(prefix) on the first post.")
        }
        // Posts show the server-made poster, not the fallback art. Every
        // game on the fake backend has one, the shipped samples included.
        XCTAssertTrue(firstElement(app, prefix: "home.poster.").waitForExistence(timeout: 20),
                      "The first post should show its server-made poster.")
        let like = firstElement(app, prefix: "home.post.like.", type: .button)
        XCTAssertGreaterThanOrEqual(like.frame.width, 44)
        XCTAssertGreaterThanOrEqual(like.frame.height, 44)
        keep(app, "home-feed-top")

        // Creator circles across the top open that creator's profile grid.
        let bubble = firstElement(app, prefix: "home.creator.", type: .button)
        if bubble.waitForExistence(timeout: 10) {
            app.tapReceived(bubble)
            // The grid's tiles are the real, reliable AX elements (a SwiftUI
            // grid container is not always exposed with its identifier).
            let tile = firstElement(app, prefix: "creator.game.play.", type: .button)
            XCTAssertTrue(tile.waitForExistence(timeout: 20), "A creator's profile should show their games as a grid.")
            let posterTile = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND value == %@", "creator.game.play.", "Poster displayed")).firstMatch
            XCTAssertTrue(posterTile.waitForExistence(timeout: 20), "Profile grid tiles should show their posters.")
            keep(app, "home-creator-profile-grid")
            app.buttons["Done"].firstMatch.tap()
        }

        // Comments open from the post.
        let comments = firstElement(app, prefix: "home.post.comments.", type: .button)
        XCTAssertTrue(comments.waitForExistence(timeout: 10))
        comments.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-comments")
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)

        // Scrolling shows the next posts.
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        keep(app, "home-feed-scrolled")
        app.swipeDown()

        // Play opens the full-screen player for that game.
        let playAgain = firstElement(app, prefix: "home.post.play.", type: .button)
        XCTAssertTrue(playAgain.waitForExistence(timeout: 10))
        playAgain.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30), "Play should open the game player.")
        XCTAssertTrue(app.buttons["player.done"].waitForExistence(timeout: 15))
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        keep(app, "home-player")
        XCTAssertFalse(app.buttons["player.retry"].exists, "The game should load from Home without an error.")
    }
}
