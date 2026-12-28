import XCTest

/// Create on its one page, from the creator's own photos and a video, end
/// to end on the local fake backend (the real generator, with no paid
/// model). The pictures are drawings the app makes for this test, labeled
/// as Vision would; everything after picking them is the real flow.
/// Screenshots are kept for review.
final class CreateContentSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        if let run = testRun, run.totalFailureCount > 0, let app {
            keepCreateShot("create-content-on-failure", app)
        }
        app = nil
        try super.tearDownWithError()
    }

    /// Seven pictures become an adventure with a part for each. Changing a
    /// part keeps the rest, nothing is sent before permission, and the game
    /// that opens is the one on the page.
    @MainActor
    func testPhotosAndAVideoBecomeTheRecommendedGame() throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        self.app = app
        app.launchArguments += ["--ui-test-create-entry", "--ui-test-create-sample-pictures"]
        app.openCreatePage()

        XCTAssertEqual(app.staticTexts["create.media.count"].firstMatch.label, "7 of 10")
        let preview = app.descendants(matching: .any)["create.preview"].firstMatch
        XCTAssertTrue(preview.label.contains("Adventure") && preview.label.contains("You are the cat"), preview.label)
        XCTAssertTrue(app.staticTexts["create.reason"].firstMatch.label.contains("7 pictures are enough"),
                      app.staticTexts["create.reason"].firstMatch.label)
        XCTAssertEqual(app.buttons["create.picture.1"].firstMatch.value as? String, "Hero")
        XCTAssertEqual(app.buttons["create.picture.6"].firstMatch.value as? String, "Place")
        // The ready-made pictures come from the backend.
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("create-content-1-page", app)

        try seeIdeasAndFeelLucky(app, preview: preview)

        // Name the cat.
        app.tapCreate("create.picture.1")
        let caption = app.textFields["create.picture.caption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        keepCreateShot("create-content-2-picture", app)
        caption.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { caption.tap() }
        caption.typeText("my cat Mochi\n")
        app.closeCreateSheet()
        XCTAssertTrue(preview.label.contains("You are my cat Mochi"), preview.label)

        // The dog is the hero instead, and the cat finds another part.
        app.tapCreate("create.row.hero")
        let dog = app.buttons["create.hero.picture.2"].firstMatch
        XCTAssertTrue(dog.waitForExistence(timeout: 5))
        keepCreateShot("create-content-3-hero", app)
        dog.tap()
        XCTAssertTrue(dog.isSelected)
        app.closeCreateSheet()
        XCTAssertTrue(preview.label.contains("You are the dog") && preview.label.contains("my cat Mochi"), preview.label)
        XCTAssertTrue(app.buttons["create.reset"].firstMatch.exists)

        app.tapCreate("create.row.catch")
        XCTAssertTrue(app.buttons["create.goodie.picture.3"].firstMatch.waitForExistence(timeout: 5))
        keepCreateShot("create-content-4-collect", app)
        app.closeCreateSheet()
        keepCreateShot("create-content-5-choices", app)

        // Nothing is uploaded without permission.
        app.buttons["create.make"].firstMatch.tap()
        let agree = app.buttons["create.sourceConsent"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "Pictures are only sent after the creator agrees.")
        keepCreateShot("create-content-6-permission", app)
        agree.tap()
        app.playNewCreateGame(shot: "create-content-7-game", in: self)
        try postWithAComic(app)
    }

    /// The ideas name what is in the pictures, a tap on one makes it the
    /// game, and Feel lucky brings another one every time.
    @MainActor
    private func seeIdeasAndFeelLucky(_ app: XCUIApplication, preview: XCUIElement) throws {
        let recommended = preview.label
        for number in 1...3 {
            let idea = app.buttons["create.idea.\(number)"].firstMatch
            XCTAssertTrue(idea.waitForExistence(timeout: 5), "There should be three ideas.")
            XCTAssertTrue(idea.label.lowercased().contains("cat"), idea.label)
        }
        XCTAssertTrue(app.buttons["create.idea.1"].firstMatch.isSelected, "The first idea is the recommended game.")
        app.tapCreate("create.idea.2")
        XCTAssertTrue(app.buttons["create.idea.2"].firstMatch.isSelected)
        var last = preview.label
        XCTAssertNotEqual(last, recommended)
        keepCreateShot("create-content-11-second-idea", app)
        for tap in 1...3 {
            app.tapCreate("create.lucky")
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", last), object: preview)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, "Tap \(tap) should bring another game.")
            last = preview.label
            XCTAssertTrue(last.contains("You are the cat"), "The pictures stay: \(last)")
            // It is shown where they tapped, before the other ideas.
            let card = app.buttons["create.idea.lucky"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5) && card.isSelected && card.isHittable)
            XCTAssertTrue(card.label.lowercased().contains("cat"), card.label)
            XCTAssertEqual(app.staticTexts["create.media.count"].firstMatch.label, "7 of 10")
            Thread.sleep(forTimeInterval: 1.5)
            keepCreateShot("create-content-12-lucky-\(tap)", app)
        }
        // What goes with the pictures comes first, and the rest is a tap away.
        app.tapCreate("create.row.pack")
        XCTAssertTrue(app.buttons["create.sheet.done"].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        keepCreateShot("create-content-13-worlds", app)
        app.closeCreateSheet()
        app.tapCreate("create.row.play")
        XCTAssertTrue(app.buttons["create.sheet.done"].firstMatch.waitForExistence(timeout: 5))
        keepCreateShot("create-content-14-ways-to-play", app)
        app.closeCreateSheet()
        app.tapCreate("create.reset")
        XCTAssertEqual(preview.label, recommended)
        XCTAssertFalse(app.buttons["create.idea.lucky"].firstMatch.exists)
    }

    /// Posting it: the pictures stay private unless the creator turns the
    /// comic on, and then they see it, change it and leave one out first.
    @MainActor
    private func postWithAComic(_ app: XCUIApplication) throws {
        let comic = app.switches["create.publish.comic"].firstMatch
        XCTAssertTrue(comic.waitForExistence(timeout: 20), "A game made from pictures should offer a comic.")
        XCTAssertEqual(comic.value as? String, "0", "Nothing private goes public unless the creator says so.")
        let agree = app.switches["create.publicPublishConsent"].firstMatch
        scrollUp(app, to: agree)
        flip(agree)
        XCTAssertEqual(agree.value as? String, "1")
        scrollDown(app, to: comic)
        keepCreateShot("create-content-91-post", app)
        flip(comic)

        // Turning it on opens the comic, panel by panel.
        let why = app.descendants(matching: .any)["comic.edit.why"].firstMatch
        XCTAssertTrue(why.waitForExistence(timeout: 10), "Turning the comic on should show what goes in it.")
        why.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { why.tap() }
        why.typeText("My cat and dog are best friends.")
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("create-content-92-comic-why", app)
        // Scrolling on puts the keyboard away.
        dragOnce(app, on: why, from: 0.5, to: 0.4)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
                      "The keyboard should not cover the panels.")
        let second = app.switches["comic.edit.include.2"].firstMatch
        scrollUp(app, to: second)
        XCTAssertEqual(second.value as? String, "1")
        flip(second)
        XCTAssertEqual(second.value as? String, "0")
        XCTAssertFalse(app.descendants(matching: .any)["comic.edit.text.2"].exists,
                       "A panel that is left out needs no words.")
        keepCreateShot("create-content-93-comic-choose", app)

        for _ in 0..<6 where !app.buttons["Preview"].firstMatch.isHittable { app.swipeDown() }
        app.buttons["Preview"].firstMatch.tap()
        let cover = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        XCTAssertTrue(cover.label.contains("Your own picture."), cover.label)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("create-content-94-comic-preview", app)
        app.buttons["comic.edit.done"].firstMatch.tap()

        let summary = app.staticTexts["create.publish.comic.summary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.label.contains("6 of your own pictures"), summary.label)
        // What they agreed to has changed, so they are asked again.
        scrollUp(app, to: agree)
        XCTAssertEqual(agree.value as? String, "0")
        flip(agree)
        let publish = app.buttons["create.publish.action"].firstMatch
        scrollUp(app, to: publish)
        keepCreateShot("create-content-95-ready-to-post", app)
        publish.tap()
        let status = app.staticTexts["create.publish.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        XCTAssertEqual(status.label, "Your game is in Discover now. Anyone can play it.")
        keepCreateShot("create-content-96-posted", app)
    }

    /// A switch in a row of its own: its handle is at the right end.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -25, dy: 0)).tap()
    }

    @MainActor
    private func scrollUp(_ app: XCUIApplication, to element: XCUIElement) {
        drag(app, to: element, from: 0.62, to: 0.42)
    }

    @MainActor
    private func scrollDown(_ app: XCUIApplication, to element: XCUIElement) {
        drag(app, to: element, from: 0.42, to: 0.62)
    }

    /// Short drags along the edge, clear of the fields, until it can be used.
    @MainActor
    private func drag(_ app: XCUIApplication, to element: XCUIElement, from: Double, to: Double) {
        let page = app.windows.firstMatch.frame.height
        for _ in 0..<16 {
            if element.exists, element.isHittable,
               element.frame.minY > page * 0.12, element.frame.maxY < page * 0.86 { break }
            dragOnce(app, on: element, from: from, to: to)
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) should come into view.")
    }

    /// One short drag along the left edge of the page that holds an element.
    /// On iPad that page doesn't start at the edge of the window.
    @MainActor
    private func dragOnce(_ app: XCUIApplication, on element: XCUIElement, from: Double, to: Double) {
        let window = app.windows.firstMatch
        var x = window.frame.width * 0.02
        if element.exists {
            let page = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
            if page.exists { x = page.frame.minX + 8 }
        }
        let corner = window.coordinate(withNormalizedOffset: .zero)
        let height = window.frame.height
        corner.withOffset(CGVector(dx: x, dy: height * from))
            .press(forDuration: 0.05, thenDragTo: corner.withOffset(CGVector(dx: x, dy: height * to)))
    }

    /// The pictures come back in reach after changing the way to play, each
    /// still with something to do, and one of them can be taken out.
    @MainActor
    func testEveryPictureKeepsAPartInAnotherGame() throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        self.app = app
        app.launchArguments += ["--ui-test-create-entry", "--ui-test-create-sample-pictures"]
        app.openCreatePage()

        app.pickCreate("dodge", of: "play")
        app.pickCreate("sticker", of: "style")
        for number in 1...7 {
            let picture = app.buttons["create.picture.\(number)"].firstMatch
            app.scrollCreateUp(to: picture)
            XCTAssertFalse((picture.value as? String ?? "").isEmpty, "Picture \(number) should have a part.")
        }
        app.tapCreate("create.picture.7")
        let remove = app.buttons["create.picture.remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        for _ in 0..<4 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        let count = app.staticTexts["create.media.count"].firstMatch
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "6 of 10"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
        keepCreateShot("create-content-8-sticker", app)

        app.buttons["create.make"].firstMatch.tap()
        let agree = app.buttons["create.sourceConsent"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5))
        agree.tap()
        app.playNewCreateGame(shot: "create-content-9-sticker-game", in: self)
    }
}

/// What the Create tests share.
extension XCTestCase {
    func keepCreateShot(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension XCUIApplication {
    /// Opens Create with its recommended game showing.
    @MainActor
    func openCreatePage() {
        func open() {
            launch()
            if UIDevice.current.userInterfaceIdiom == .phone {
                let tab = tabBars.buttons["Create"].firstMatch
                XCTAssertTrue(tab.waitForExistence(timeout: 20))
                tab.tap()
            }
        }
        open()
        // The first request on a freshly booted simulator can fail.
        let row = buttons["create.row.play"].firstMatch
        for attempt in 1...2 where !row.waitForExistence(timeout: 25) {
            print("CREATE: no recommended game yet, reopening (attempt \(attempt))")
            terminate()
            open()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 25), "Create should recommend a whole game.")
    }

    /// Brings a line or picture on the page clear of the bars at both ends,
    /// and taps its middle. Where it is on screen decides whether it is in
    /// reach: the page scrolls behind the Make bar, and XCTest calls a view
    /// under it hittable.
    @MainActor
    func tapCreate(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = buttons[id].firstMatch
        if !target.waitForExistence(timeout: 2) { scrollCreateUp(to: target) }
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(id) should be on the page.", file: file, line: line)
        let page = scrollViews["create.pick.root"].firstMatch
        let bottom = buttons["create.make"].firstMatch.frame.minY - 14
        let top = max(page.frame.minY, navigationBars.firstMatch.exists ? navigationBars.firstMatch.frame.maxY : 0) + 4
        for _ in 0..<16 {
            let frame = target.frame
            if frame.minY >= top && frame.maxY <= bottom { break }
            let up = frame.maxY > bottom
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.62 : 0.42))
            let to = page.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.42 : 0.62))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertGreaterThanOrEqual(target.frame.height, 43.5, "\(id) should be big enough to tap.", file: file, line: line)
        XCTAssertTrue(target.frame.minY >= top && target.frame.maxY <= bottom,
                      "\(id) should come into view: \(target.frame)", file: file, line: line)
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// The pictures are at the top, and the page lets go of them while they
    /// are well out of sight.
    @MainActor
    func scrollCreateUp(to picture: XCUIElement) {
        let page = scrollViews["create.pick.root"].firstMatch
        for _ in 0..<6 where !picture.exists {
            page.swipeDown()
        }
    }

    @MainActor
    func closeCreateSheet() {
        let done = buttons["create.sheet.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Done should close the sheet.")
    }

    /// Opens a line, picks one answer, and is back on the page.
    @MainActor
    func pickCreate(_ answer: String, of question: String, shot: String? = nil, in test: XCTestCase? = nil) {
        tapCreate("create.row.\(question)")
        let names = ["pack": "world", "style": "look"]
        let choice = buttons["create.\(names[question] ?? question).\(answer)"].firstMatch
        // What goes less well with the creator's pictures waits behind a button.
        if !choice.waitForExistence(timeout: 2) {
            let others = buttons["create.sheet.others"].firstMatch
            for _ in 0..<4 where others.exists && !others.isHittable { swipeUp() }
            if others.exists { others.tap() }
        }
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(answer) should be offered for \(question).")
        if let shot, let test {
            Thread.sleep(forTimeInterval: 2)
            test.keepCreateShot(shot, self)
        }
        for _ in 0..<4 where !choice.isHittable { swipeUp() }
        choice.tap()
        XCTAssertTrue(buttons["create.sheet.done"].firstMatch.waitForNonExistence(timeout: 5),
                      "One answer is all it takes to be back at the game.")
        let row = buttons["create.row.\(question)"].firstMatch
        XCTAssertTrue((row.value as? String ?? "").contains("changed by you"), "\(question): \(String(describing: row.value))")
    }

    /// Waits until the new game is on screen, and starts it, so the picture
    /// shows it being played.
    @MainActor
    func playNewCreateGame(shot: String, in test: XCTestCase) {
        XCTAssertTrue(webViews.firstMatch.waitForExistence(timeout: 90),
                      "It should become a game that opens to play.")
        let loading = staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        XCTAssertFalse(buttons["player.retry"].exists, "The new game should load without an error.")
        Thread.sleep(forTimeInterval: 2)
        test.keepCreateShot("\(shot)-start", self)
        let web = webViews.firstMatch
        let start = web.buttons["▶ Start"].firstMatch
        if start.exists { start.tap() }
        else { web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        Thread.sleep(forTimeInterval: 3)
        test.keepCreateShot(shot, self)
        buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(staticTexts["create.done.title"].waitForExistence(timeout: 15))
    }
}
