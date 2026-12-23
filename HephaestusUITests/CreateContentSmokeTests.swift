import XCTest

/// Create a game from the creator's own pictures and story, end to end on
/// the local fake backend (the real generator, with no paid model). The
/// pictures are two drawings the app makes for this test; everything after
/// picking them is the real flow. Screenshots are kept for review.
final class CreateContentSmokeTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        if let run = testRun, run.totalFailureCount > 0, let app {
            keep(app, "create-content-on-failure")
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

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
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

    /// Scrolls the form in short drags along its left edge, clear of the
    /// fields, until the element sits between the title and the tab bar.
    @MainActor
    private func reveal(_ app: XCUIApplication, _ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(target) is missing", file: file, line: line)
        let window = app.windows.firstMatch
        let tabBar = app.tabBars.firstMatch
        let bottom = (UIDevice.current.userInterfaceIdiom == .phone && tabBar.exists
                      ? tabBar.frame.minY : window.frame.maxY) - 24
        let top = window.frame.minY + 110
        for _ in 0..<20 {
            let frame = target.frame
            if frame.minY >= top && frame.maxY <= bottom && target.isHittable { return }
            let up = frame.maxY > bottom
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.6 : 0.35))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.35 : 0.6))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(target.isHittable, "Could not scroll to \(target)", file: file, line: line)
    }

    @MainActor
    private func type(_ app: XCUIApplication, _ id: String, _ text: String) {
        let field = element(app, id)
        reveal(app, field)
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { field.tap() }
        // Return is Done in every field here, so the keyboard goes away.
        field.typeText(text + "\n")
        let gone = Date().addingTimeInterval(5)
        while app.keyboards.firstMatch.exists && Date() < gone { Thread.sleep(forTimeInterval: 0.2) }
    }

    @MainActor
    func testOwnPicturesAndStoryBecomeAPlayableGame() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += ["--ui-test-create-entry", "--ui-test-create-sample-pictures"]
        openCreate(app)

        // The first request on a freshly booted simulator can fail, and
        // Create then stays as it was without kits; open it again.
        let firstCaption = element(app, "create.picture.1.caption")
        for attempt in 1...2 where !firstCaption.waitForExistence(timeout: 25) {
            print("CREATE: content kits not offered yet, reopening (attempt \(attempt))")
            app.terminate()
            openCreate(app)
        }
        XCTAssertTrue(firstCaption.waitForExistence(timeout: 25),
                      "A backend that reads content kits should offer picture names, roles and a story.")
        XCTAssertTrue(element(app, "create.picture.2.caption").exists)
        keep(app, "create-content-pictures")

        type(app, "create.picture.1.caption", "my orange cat")
        let role = element(app, "create.picture.1.role")
        reveal(app, role)
        XCTAssertGreaterThanOrEqual(role.frame.height, 43.5)
        role.tap()
        let hero = app.buttons["Hero"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 5))
        hero.tap()

        let story = element(app, "create.story")
        reveal(app, story)
        story.tap()
        let addBeat = element(app, "create.story.addBeat")
        // With a picture in the game nobody is asked to name a hero.
        XCTAssertTrue(addBeat.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "create.story.hero").exists)
        reveal(app, addBeat)
        addBeat.tap()
        type(app, "create.story.beat.1", "The cat wakes up hungry.")
        reveal(app, addBeat)
        addBeat.tap()
        type(app, "create.story.beat.2", "Breakfast at last.")
        reveal(app, element(app, "create.story.addNote"))
        keep(app, "create-content-story")

        // Nothing is uploaded without consent, however much is filled in.
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.exists && !make.isEnabled, "Make must wait for upload permission.")
        let consent = app.switches["create.sourceConsent"].firstMatch
        reveal(app, consent)
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        if consent.value as? String != "1" { consent.switches.firstMatch.tap() }
        XCTAssertEqual(consent.value as? String, "1")

        reveal(app, make)
        XCTAssertTrue(make.isEnabled)
        keep(app, "create-content-ready")
        make.tap()

        // The finished game opens to play by itself.
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90),
                      "The kit should become a game that opens to play.")
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        XCTAssertFalse(app.buttons["player.retry"].exists, "The new game should load without an error.")
        Thread.sleep(forTimeInterval: 2)
        keep(app, "create-content-game")
        app.buttons["player.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["create.done.title"].waitForExistence(timeout: 15))
    }
}
