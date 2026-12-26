import XCTest

/// The activity inbox, comment counts and remix credit on a real simulator,
/// signed in as the made-up creator Mika on the local fake backend
/// (tools/fake-backend). Screenshots are kept for review.
final class ActivityInboxSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf((ProcessInfo.processInfo.environment["HEPHAESTUS_BACKEND_URL"] ?? "").isEmpty,
                      "Signing in as a made-up creator needs the fake backend.")
    }

    override func tearDownWithError() throws {
        if let run = testRun, run.totalFailureCount > 0, let app {
            keep(app, "activity-on-failure")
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

    private func firstElement(_ app: XCUIApplication, prefix: String, type: XCUIElement.ElementType = .button) -> XCUIElement {
        app.descendants(matching: type)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .firstMatch
    }

    /// Opens Home with a loaded feed. The first request on a freshly booted
    /// simulator can fail, so use Try again a bounded number of times.
    @MainActor
    private func openHome(_ app: XCUIApplication) {
        app.launch()
        let cover = firstElement(app, prefix: "home.cover.")
        let retry = app.buttons["home.retry"].firstMatch
        for _ in 1...3 where !cover.waitForExistence(timeout: 20) {
            if retry.exists { retry.tap() }
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 20), "Home should show at least one cover.")
    }

    @MainActor
    func testInboxShowsWhatHappenedAndMarksItSeen() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true, signedInAs: "fake-mika")
        self.app = app
        openHome(app)

        let heart = app.buttons["home.activity"].firstMatch
        if !heart.waitForExistence(timeout: 20) {
            // Its own request may have failed on a cold simulator; pulling
            // the feed down asks again.
            app.swipeDown()
        }
        XCTAssertTrue(heart.waitForExistence(timeout: 20), "A signed-in creator should have the activity button.")
        XCTAssertGreaterThanOrEqual(heart.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(heart.frame.height, 43.5)
        XCTAssertTrue((heart.value as? String ?? "").hasSuffix(" new"),
                      "The seeded activity should be unread, got \(String(describing: heart.value)).")
        keep(app, "activity-badge")

        heart.tap()
        for kind in ["follow", "comment", "like"] {
            XCTAssertTrue(firstElement(app, prefix: "activity.row.\(kind):").waitForExistence(timeout: 20),
                          "The inbox should show a \(kind).")
        }
        XCTAssertTrue(app.staticTexts["activity.section.new"].exists)
        Thread.sleep(forTimeInterval: 2)
        keep(app, "activity-inbox")

        // The remix is the oldest row; scroll to it if it isn't up yet.
        let remix = firstElement(app, prefix: "activity.row.remix:")
        for _ in 0..<4 where !(remix.exists && remix.isHittable) { app.swipeUp() }
        XCTAssertTrue(remix.exists, "The inbox should show the remix.")

        app.buttons["activity.done"].firstMatch.tap()
        XCTAssertTrue(heart.waitForExistence(timeout: 10))
        let seen = expectation(for: NSPredicate(format: "value == %@", "Nothing new"), evaluatedWith: heart)
        wait(for: [seen], timeout: 15)
        keep(app, "activity-seen")

        // Opened again, the same rows are all under Earlier.
        heart.tap()
        XCTAssertTrue(app.staticTexts["activity.section.earlier"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["activity.section.new"].exists)
        // A comment row opens the comments on that game.
        let comment = firstElement(app, prefix: "activity.row.comment:")
        XCTAssertTrue(comment.waitForExistence(timeout: 10))
        comment.tap()
        XCTAssertTrue(app.descendants(matching: .any)["comments.sheet.gameHeader"].firstMatch.waitForExistence(timeout: 15),
                      "A comment row should open the comments.")
    }

    @MainActor
    func testPostsShowCommentCountsAndWhereARemixCameFrom() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true, signedInAs: "fake-mika")
        self.app = app
        openHome(app)

        let window = app.windows.firstMatch
        func scroll(to element: XCUIElement, above bottom: CGFloat) {
            for _ in 0..<16 where !(element.exists && element.isHittable && element.frame.maxY < bottom) {
                // Short drags, so nothing can be skipped between two looks.
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.42)))
            }
        }
        let remix = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "home.cover.", "Remixed from ")).firstMatch
        scroll(to: remix, above: window.frame.height * 0.9)
        XCTAssertTrue(remix.exists && remix.isHittable, "The seeded remix should be in the gallery.")
        remix.tap()
        let credit = firstElement(app, prefix: "home.post.remixedFrom.")
        XCTAssertTrue(app.descendants(matching: .any)["comic.panel.1"].firstMatch.waitForExistence(timeout: 10))
        scroll(to: credit, above: window.frame.height * 0.8)
        XCTAssertTrue(credit.exists && credit.isHittable, "The seeded remix should credit its original.")
        XCTAssertTrue(credit.label.hasPrefix("Remixed from ") && credit.label.hasSuffix(" by Mika Draws"),
                      "Unexpected credit: \(credit.label)")
        // Its comments line sits just below the credit.
        let id = credit.identifier.replacingOccurrences(of: "home.post.remixedFrom.", with: "")
        let comments = app.buttons["home.post.viewComments.\(id)"].firstMatch
        XCTAssertTrue(comments.waitForExistence(timeout: 10))
        XCTAssertEqual(comments.label, "View all 2 comments")
        scroll(to: comments, above: window.frame.height * 0.9)
        Thread.sleep(forTimeInterval: 1)
        keep(app, "activity-remix-post")
    }

    @MainActor
    func testGuestsHaveNoActivityButton() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        openHome(app)
        XCTAssertFalse(app.buttons["home.activity"].waitForExistence(timeout: 3))
    }
}
