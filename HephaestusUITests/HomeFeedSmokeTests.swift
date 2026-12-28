import UIKit
import XCTest

/// Discover's feed of comics on a real simulator. Runs against the local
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

    private func cover(_ app: XCUIApplication, of title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "home.cover.", title)).firstMatch
    }

    private func waitForPicture(_ cover: XCUIElement) {
        let shown = expectation(for: NSPredicate(format: "value == %@", "Cover displayed"), evaluatedWith: cover)
        wait(for: [shown], timeout: 25)
    }

    /// One game a row, each with everything to do with it: like, comment,
    /// share, Play, save and a menu, without opening its comic first.
    @MainActor
    func testEveryGameInTheFeedHasItsTools() throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        self.app = app
        let first = app.openDiscover()
        waitForPicture(first)
        let game = first.identifier.replacingOccurrences(of: "home.cover.", with: "")
        func tool(_ name: String) -> XCUIElement { app.buttons["feed.post.\(name).\(game)"].firstMatch }

        // Short drags that don't glide on: the whole card has to fit on the
        // screen at once.
        let save = tool("save")
        keep(app, "home-feed-0-signed-in")
        let window = app.windows.firstMatch
        for _ in 0..<8 where !(save.exists && save.isHittable && save.frame.maxY < window.frame.height * 0.9) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.52)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        for name in ["creator", "more", "like", "comments", "share", "play", "save"] {
            let button = tool(name)
            XCTAssertTrue(button.exists && button.isHittable, "\(name) should be on the card.")
            XCTAssertGreaterThanOrEqual(button.frame.width, 43.5, name)
            XCTAssertGreaterThanOrEqual(button.frame.height, 43.5, name)
        }
        XCTAssertGreaterThanOrEqual(save.frame.minY, first.frame.maxY - 1, "Nothing should lie over the comic.")

        // Saved and liked right there, and taken back for the next test.
        XCTAssertTrue(save.label.hasPrefix("Save "), save.label)
        app.tapReceived(save)
        let saved = expectation(for: NSPredicate(format: "label ENDSWITH %@", "from saved"), evaluatedWith: save)
        wait(for: [saved], timeout: 5)
        let like = tool("like")
        like.tap()
        let liked = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Unlike "), evaluatedWith: like)
        wait(for: [liked], timeout: 5)
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-feed-1-saved-and-liked")
        XCTAssertTrue(save.label.hasSuffix("from saved"), "The server should have kept it.")
        save.tap()
        like.tap()
        let unsaved = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Save "), evaluatedWith: save)
        let unliked = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Like "), evaluatedWith: like)
        wait(for: [unsaved, unliked], timeout: 5)

        tool("more").tap()
        XCTAssertTrue(app.buttons["Remix this game"].firstMatch.waitForExistence(timeout: 5))
        for name in ["Not interested", "Report"] { XCTAssertTrue(app.buttons[name].firstMatch.exists, name) }
        Thread.sleep(forTimeInterval: 1)
        keep(app, "home-feed-2-menu")
        app.buttons["Block creator"].firstMatch.tap()
        let question = app.staticTexts["You won't see their games, and they won't see yours."].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 5), "Blocking from the feed should ask first.")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))

        tool("comments").tap()
        XCTAssertTrue(app.descendants(matching: .any)["comments.sheet.gameHeader"].firstMatch.waitForExistence(timeout: 15),
                      "Comments should open over the feed.")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(tool("play").waitForExistence(timeout: 10))

        tool("play").tap()
        let done = app.buttons["player.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 30), "Play should open the game from the feed.")
        done.tap()

        let share = tool("share")
        XCTAssertTrue(share.waitForExistence(timeout: 15))
        share.tap()
        Thread.sleep(forTimeInterval: 4)
        keep(app, "home-feed-3-share")
        XCTAssertTrue(app.otherElements["ActivityListView"].firstMatch.exists || !share.isHittable, "The share sheet should be in front of the feed.")
    }

    /// From the feed into a creator's own comic: their pictures and
    /// words in order, why they made it, then the game.
    @MainActor
    func testTheGalleryOpensACreatorsComicAndPlaysItsGame() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.openDiscover()

        waitForPicture(app.firstElement(prefix: "home.cover.", type: .button))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-1-gallery")

        let pip = cover(app, of: "Pip's Little Light")
        app.scrollDiscover(to: pip)
        XCTAssertTrue(pip.label.contains("a comic by Rae Pixel, 6 panels"), pip.label)
        waitForPicture(pip)
        XCTAssertGreaterThan(pip.frame.width, min(app.windows.firstMatch.frame.width, 560) * 0.9,
                             "A cover should have the row to itself.")
        Thread.sleep(forTimeInterval: 1)
        keep(app, "home-1-next-game")

        app.tapReceived(pip)
        let first = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10), "A cover should open its comic.")
        XCTAssertEqual(first.label, "Panel 1 of 6. Rae Pixel's own picture.")
        XCTAssertTrue(app.firstElement(prefix: "home.post.play.", type: .button).isHittable,
                      "Playing should never wait for the end of the story.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-2-comic")

        let boo = app.descendants(matching: .any)["comic.panel.4"].firstMatch
        app.scrollDiscover(to: boo)
        XCTAssertEqual(boo.label, "Panel 4 of 6. Rae Pixel's own picture. Rae Pixel wrote: \"Boo!\" said the shadows.")
        keep(app, "home-3-comic-middle")

        let why = app.descendants(matching: .any)["comic.why"].firstMatch
        app.scrollDiscover(to: why)
        XCTAssertTrue(why.label.contains("Why Rae Pixel made this: My little brother Theo"), why.label)
        let play = app.firstElement(prefix: "comic.play.", type: .button)
        app.scrollDiscover(to: play)
        keep(app, "home-4-comic-end")

        // Under the story: like, comment, share and save.
        let like = app.firstElement(prefix: "home.post.like.", type: .button)
        app.scrollDiscover(to: like)
        for prefix in ["home.post.comments.", "home.post.save.", "home.post.viewComments."] {
            XCTAssertTrue(app.firstElement(prefix: prefix).exists, "Missing \(prefix) under the comic.")
        }
        XCTAssertGreaterThanOrEqual(like.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(like.frame.height, 43.5)
        let comments = app.firstElement(prefix: "home.post.comments.", type: .button)
        comments.tap()
        XCTAssertTrue(app.descendants(matching: .any)["comments.sheet.gameHeader"].firstMatch.waitForExistence(timeout: 15),
                      "Comments should open over the comic.")
        Thread.sleep(forTimeInterval: 1)
        keep(app, "home-5-comments")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(like.waitForExistence(timeout: 10))

        app.scrollDiscover(to: like)
        for _ in 0..<4 where !(play.exists && play.isHittable) { app.swipeDown() }
        play.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30), "Play should open the game.")
        XCTAssertTrue(app.buttons["player.done"].waitForExistence(timeout: 15))
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        keep(app, "home-6-player")
        XCTAssertFalse(app.buttons["player.retry"].exists, "The game should load from its comic without an error.")

        // Done is back at the comic, and Back at the feed.
        app.buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(like.waitForExistence(timeout: 15))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(pip.waitForExistence(timeout: 10))
    }

    /// A game whose creator chose no comic still has one, made of what the
    /// game already shows, and one picture without a word is a comic too.
    @MainActor
    func testEveryGameHasAComicHoweverLittleItsCreatorGave() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.openDiscover()

        let frog = cover(app, of: "Frog's Tap Party")
        app.scrollDiscover(to: frog)
        app.tapReceived(frog)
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
        app.navigationBars.buttons.firstMatch.tap()

        let mochi = cover(app, of: "Mochi the Cat")
        app.scrollDiscover(to: mochi)
        XCTAssertFalse(mochi.label.contains("panels"), mochi.label)
        waitForPicture(mochi)
        mochi.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-7-one-picture")
    }

    /// Every cover plays its comic by itself. The pictures come straight from
    /// the screen, because asking the app for anything waits for it to hold
    /// still, and here it never does.
    @MainActor
    func testCoversPlayTheirComics() throws {
        let app = XCUIApplication.hephaestus(movingComics: true)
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
        XCTAssertGreaterThanOrEqual(Set(looks).count, 5, "The feed's covers should be moving.")
    }

    /// The part of the screen that only a cover is on.
    private static func middle(of image: UIImage) -> Data? {
        guard let whole = image.cgImage else { return nil }
        let height = CGFloat(whole.height)
        let part = CGRect(x: 0, y: height * 0.4, width: CGFloat(whole.width), height: height * 0.4)
        return whole.cropping(to: part).flatMap { UIImage(cgImage: $0).pngData() }
    }

    /// The circles across the top open that creator's games.
    @MainActor
    func testCreatorCirclesOpenTheirGames() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.openDiscover()
        let bubble = app.firstElement(prefix: "home.creator.", type: .button)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        app.tapReceived(bubble)
        // The grid's tiles are the real, reliable AX elements (a SwiftUI
        // grid container is not always exposed with its identifier).
        let tile = app.firstElement(prefix: "creator.game.play.", type: .button)
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "A creator's profile should show their games as a grid.")
        let posterTile = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND value == %@", "creator.game.play.", "Poster displayed")).firstMatch
        XCTAssertTrue(posterTile.waitForExistence(timeout: 20), "Profile grid tiles should show their posters.")
        keep(app, "home-creator-profile-grid")
    }

    /// At the largest text size every word of the comic grows with the
    /// reader's setting, and Play has a row of its own.
    @MainActor
    func testAComicReadsAtTheLargestTextSize() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.openDiscover()
        let pip = cover(app, of: "Pip's Little Light")
        app.scrollDiscover(to: pip, most: 24)
        waitForPicture(pip)
        XCTAssertGreaterThanOrEqual(pip.frame.width, 280, "A cover needs room for large words.")
        keep(app, "home-9-large-gallery")
        let tools = ["like", "comments", "share", "save"].map { app.firstElement(prefix: "feed.post.\($0).", type: .button) }
        for (left, right) in zip(tools, tools.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX + 1, "Large icons should not run into each other.")
        }
        app.tapReceived(pip)
        let first = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep(app, "home-9-large-comic")
        let title = app.firstElement(prefix: "home.post.title.")
        XCTAssertTrue(title.exists)
        XCTAssertLessThanOrEqual(title.frame.maxY, first.frame.minY + 1, "Large words should not cover the picture.")
        let boo = app.descendants(matching: .any)["comic.panel.4"].firstMatch
        for _ in 0..<20 where !boo.exists || boo.frame.minY > app.windows.firstMatch.frame.height * 0.5 { app.swipeUp(velocity: .slow) }
        keep(app, "home-9-large-panels")
    }

    /// Search looks at titles, creators and topics, and clearing it brings
    /// the whole feed back.
    @MainActor
    func testSearchFindsAGameAndClearsAgain() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.openDiscover()
        // The feed's first game, so it needs no scrolling to be there.
        let frog = cover(app, of: "Frog's Tap Party")
        XCTAssertTrue(frog.waitForExistence(timeout: 10))
        let search = app.buttons["discover.search"].firstMatch
        XCTAssertGreaterThanOrEqual(search.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(search.frame.height, 43.5)
        app.tapReceived(search)
        let field = app.textFields["discover.search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("mochi")
        let mochi = cover(app, of: "Mochi the Cat")
        XCTAssertTrue(mochi.waitForExistence(timeout: 10))
        XCTAssertTrue(frog.waitForNonExistence(timeout: 5), "Only what matches should stay.")
        waitForPicture(mochi)
        keep(app, "home-search")

        app.buttons["discover.search.clear"].firstMatch.tap()
        XCTAssertTrue(frog.waitForExistence(timeout: 5))
        field.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["No games found"].firstMatch.waitForExistence(timeout: 30))
        search.tap()
        XCTAssertTrue(frog.waitForExistence(timeout: 5), "Closing the search should bring every game back.")
        XCTAssertFalse(field.exists)
    }

    /// What used to be in the old Discover tab: the creator directory and
    /// feed preferences in the menu, friends' games, and remix and block
    /// under a comic's own menu.
    @MainActor
    func testDiscoverHoldsWhatTheOldFeedOffered() throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        self.app = app
        app.openDiscover()
        app.tapReceived(app.buttons["discover.more"].firstMatch)
        XCTAssertTrue(app.buttons["Find creators"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Feed preferences"].firstMatch.exists)
        keep(app, "home-menu")
        app.buttons["Find creators"].firstMatch.tap()
        let done = app.buttons["creator.discovery.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        done.tap()

        let friends = app.buttons["Friends"].firstMatch
        XCTAssertTrue(friends.waitForExistence(timeout: 10))
        friends.tap()
        // Mika and Otto follow each other.
        XCTAssertTrue(cover(app, of: "Frog").waitForExistence(timeout: 20), "A friend's games should show under Friends.")
        XCTAssertFalse(cover(app, of: "Pip's Little Light").exists)
        app.buttons["For You"].firstMatch.tap()

        let pip = cover(app, of: "Pip's Little Light")
        app.scrollDiscover(to: pip)
        pip.tap()
        let more = app.firstElement(prefix: "home.post.more.", type: .button)
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        XCTAssertTrue(app.buttons["Remix this game"].firstMatch.waitForExistence(timeout: 5))
        keep(app, "home-comic-menu")
        app.buttons["Block creator"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["You won't see their games, and they won't see yours."].firstMatch
            .waitForExistence(timeout: 5), "Blocking should ask first.")
        keep(app, "home-block")
    }
}
