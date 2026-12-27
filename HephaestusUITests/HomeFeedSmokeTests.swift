import UIKit
import XCTest

/// Home's gallery of comics on a real simulator. Runs against the local
/// fake backend in CI (tools/fake-backend): made-up creators with games,
/// likes and comments, two of them posted with a comic their creator chose.
/// Screenshots are kept for review.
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

    /// Opens Home with its gallery showing. The first request on a freshly
    /// booted simulator can fail; Home offers Try again, so use it a bounded
    /// number of times, as a person would. A gallery that never loads still
    /// fails the test.
    @MainActor
    private func openGallery(_ app: XCUIApplication) {
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.title"].firstMatch.waitForExistence(timeout: 20),
                      "The app should open on Home.")
        let cover = firstElement(app, prefix: "home.cover.", type: .button)
        let retry = app.buttons["home.retry"].firstMatch
        for attempt in 1...3 where !cover.waitForExistence(timeout: 20) {
            guard retry.exists else { continue }
            print("HOME: feed error, tapping Try again (attempt \(attempt))")
            retry.tap()
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 20), "Home should show at least one cover.")
    }

    private func cover(_ app: XCUIApplication, of title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "home.cover.", title)).firstMatch
    }

    private func waitForPicture(_ cover: XCUIElement) {
        let shown = expectation(for: NSPredicate(format: "value == %@", "Cover displayed"), evaluatedWith: cover)
        wait(for: [shown], timeout: 25)
    }

    /// Short drags, so nothing is skipped between two looks.
    @MainActor
    private func scroll(_ app: XCUIApplication, to element: XCUIElement, most: Int = 16) {
        let window = app.windows.firstMatch
        let bottom = window.frame.height * 0.86
        for _ in 0..<most where !(element.exists && element.isHittable && element.frame.maxY < bottom) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.42)))
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) should come into view.")
    }

    /// From a wall of covers into a creator's own comic: their pictures and
    /// words in order, why they made it, then the game.
    @MainActor
    func testTheGalleryOpensACreatorsComicAndPlaysItsGame() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        openGallery(app)

        // Covers stand side by side, each with its picture.
        let pip = cover(app, of: "Pip's Little Light")
        XCTAssertTrue(pip.waitForExistence(timeout: 10), "The seeded comic should be in the gallery.")
        XCTAssertTrue(pip.label.contains("a comic by Rae Pixel, 6 panels"), pip.label)
        waitForPicture(pip)
        XCTAssertLessThan(pip.frame.width, app.windows.firstMatch.frame.width * 0.6,
                          "A cover should share its row with another.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-1-gallery")

        app.tapReceived(pip)
        let first = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10), "A cover should open its comic.")
        XCTAssertEqual(first.label, "Panel 1 of 6. Rae Pixel's own picture.")
        XCTAssertTrue(firstElement(app, prefix: "home.post.play.", type: .button).isHittable,
                      "Playing should never wait for the end of the story.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-2-comic")

        let boo = app.descendants(matching: .any)["comic.panel.4"].firstMatch
        scroll(app, to: boo)
        XCTAssertEqual(boo.label, "Panel 4 of 6. Rae Pixel's own picture. Rae Pixel wrote: \"Boo!\" said the shadows.")
        keep(app, "home-3-comic-middle")

        let why = app.descendants(matching: .any)["comic.why"].firstMatch
        scroll(app, to: why)
        XCTAssertTrue(why.label.contains("Why Rae Pixel made this: My little brother Theo"), why.label)
        let play = firstElement(app, prefix: "comic.play.", type: .button)
        scroll(app, to: play)
        keep(app, "home-4-comic-end")

        // Under the story: like, comment, share and save.
        let like = firstElement(app, prefix: "home.post.like.", type: .button)
        scroll(app, to: like)
        for prefix in ["home.post.comments.", "home.post.save.", "home.post.viewComments."] {
            XCTAssertTrue(firstElement(app, prefix: prefix).exists, "Missing \(prefix) under the comic.")
        }
        XCTAssertGreaterThanOrEqual(like.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(like.frame.height, 43.5)
        let comments = firstElement(app, prefix: "home.post.comments.", type: .button)
        comments.tap()
        XCTAssertTrue(app.descendants(matching: .any)["comments.sheet.gameHeader"].firstMatch.waitForExistence(timeout: 15),
                      "Comments should open over the comic.")
        Thread.sleep(forTimeInterval: 1)
        keep(app, "home-5-comments")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(like.waitForExistence(timeout: 10))

        scroll(app, to: like)
        for _ in 0..<4 where !(play.exists && play.isHittable) { app.swipeDown() }
        play.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30), "Play should open the game.")
        XCTAssertTrue(app.buttons["player.done"].waitForExistence(timeout: 15))
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        keep(app, "home-6-player")
        XCTAssertFalse(app.buttons["player.retry"].exists, "The game should load from its comic without an error.")

        // Done is back at the comic, and Back at the gallery.
        app.buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(like.waitForExistence(timeout: 15))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(pip.waitForExistence(timeout: 10))
    }

    /// A game whose creator chose no comic still has one, made of what the
    /// game already shows, and one picture without a word is a comic too.
    @MainActor
    func testEveryGameHasAComicHoweverLittleItsCreatorGave() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        openGallery(app)

        let mochi = cover(app, of: "Mochi the Cat")
        XCTAssertTrue(mochi.waitForExistence(timeout: 10))
        XCTAssertFalse(mochi.label.contains("panels"), mochi.label)
        waitForPicture(mochi)
        app.tapReceived(mochi)
        XCTAssertTrue(app.descendants(matching: .any)["comic.panel.1"].firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-7-one-picture")
        app.navigationBars.buttons.firstMatch.tap()

        let frog = cover(app, of: "Frog's Tap Party")
        XCTAssertTrue(frog.waitForExistence(timeout: 10))
        frog.tap()
        let first = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.label.contains("The game's first scene."), first.label)
        // Lines the generator wrote never read as the creator's.
        let helped = app.descendants(matching: .any)["comic.panel.2"].firstMatch
        XCTAssertTrue(helped.waitForExistence(timeout: 5))
        XCTAssertTrue(helped.label.contains("The story helper added:"), helped.label)
        XCTAssertFalse(app.descendants(matching: .any)["comic.why"].exists,
                       "Nobody but the creator can say why they made it.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-8-older-game")
    }

    /// Every cover plays its comic by itself. The pictures come straight from
    /// the screen, because asking the app for anything waits for it to hold
    /// still, and here it never does.
    @MainActor
    func testCoversPlayTheirComics() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true, movingComics: true)
        self.app = app
        app.launch()
        // The first covers and their next panels have to arrive.
        Thread.sleep(forTimeInterval: 15)
        var looks: [Data] = []
        for number in 1...6 {
            let shot = XCUIScreen.main.screenshot()
            let kept = XCTAttachment(screenshot: shot)
            kept.name = "home-moving-\(number)"
            kept.lifetime = .keepAlways
            add(kept)
            looks.append(try XCTUnwrap(Self.middle(of: shot.image)))
            Thread.sleep(forTimeInterval: 1.4)
        }
        XCTAssertGreaterThanOrEqual(Set(looks).count, 5, "The gallery's covers should be moving.")
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 18)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 18)
    }

    /// The part of the screen that only the gallery is on.
    private static func middle(of image: UIImage) -> Data? {
        guard let whole = image.cgImage else { return nil }
        let height = CGFloat(whole.height)
        let part = CGRect(x: 0, y: height * 0.4, width: CGFloat(whole.width), height: height * 0.4)
        return whole.cropping(to: part).flatMap { UIImage(cgImage: $0).pngData() }
    }

    /// The circles across the top open that creator's games.
    @MainActor
    func testCreatorCirclesOpenTheirGames() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        openGallery(app)
        let bubble = firstElement(app, prefix: "home.creator.", type: .button)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        app.tapReceived(bubble)
        // The grid's tiles are the real, reliable AX elements (a SwiftUI
        // grid container is not always exposed with its identifier).
        let tile = firstElement(app, prefix: "creator.game.play.", type: .button)
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "A creator's profile should show their games as a grid.")
        let posterTile = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND value == %@", "creator.game.play.", "Poster displayed")).firstMatch
        XCTAssertTrue(posterTile.waitForExistence(timeout: 20), "Profile grid tiles should show their posters.")
        keep(app, "home-creator-profile-grid")
    }

    /// At the largest text size covers stand one to a row, and every word of
    /// the comic grows with the reader's setting.
    @MainActor
    func testAComicReadsAtTheLargestTextSize() throws {
        let app = XCUIApplication.hephaestus(startOnHome: true)
        self.app = app
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        openGallery(app)
        let pip = cover(app, of: "Pip's Little Light")
        scroll(app, to: pip, most: 24)
        waitForPicture(pip)
        XCTAssertGreaterThan(pip.frame.width, app.windows.firstMatch.frame.width * 0.6)
        keep(app, "home-9-large-gallery")
        app.tapReceived(pip)
        let first = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-9-large-comic")
        let title = firstElement(app, prefix: "home.post.title.")
        XCTAssertTrue(title.exists)
        XCTAssertLessThanOrEqual(title.frame.maxY, first.frame.minY + 1, "Large words should not cover the picture.")
        let boo = app.descendants(matching: .any)["comic.panel.4"].firstMatch
        for _ in 0..<20 where !boo.exists || boo.frame.minY > app.windows.firstMatch.frame.height * 0.5 { app.swipeUp(velocity: .slow) }
        keep(app, "home-9-large-panels")
    }
}
