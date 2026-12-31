import XCTest

/// Scratch, never merged: Create before and after.
final class AdventureShots: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor func testAPlain() throws { try shoot(pictures: false) }
    @MainActor func testBPhotos() throws { try shoot(pictures: true) }

    @MainActor private func shoot(pictures: Bool) throws {
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        app.launchArguments += ["--ui-test-create-entry"]
        if pictures { app.launchArguments += ["--ui-test-create-sample-pictures"] }
        app.openCreatePage()
        let n = pictures ? "shot-photos" : "shot-plain"
        Thread.sleep(forTimeInterval: 3)
        keepCreateShot("\(n)-1-top", app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("\(n)-2-rows", app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        if app.buttons["create.advanced"].firstMatch.exists {
            app.tapCreate("create.advanced")
            Thread.sleep(forTimeInterval: 1)
            keepCreateShot("\(n)-3-advanced", app)
            app.tapCreate("create.row.play")
            Thread.sleep(forTimeInterval: 2)
            keepCreateShot("\(n)-4-play-types", app)
            app.closeCreateSheet()
        }
        pick(["ocean/shell", "garden/carrot"], of: "catch", app, "\(n)-5-collect")
        pick(["garden/cloud", "ocean/jellyfish"], of: "dodge", app, "\(n)-6-avoid")
        Thread.sleep(forTimeInterval: 2)
        keepCreateShot("\(n)-7-picked", app)
        app.buttons["create.make"].firstMatch.tap()
        let agree = app.buttons["create.sourceConsent"].firstMatch
        if agree.waitForExistence(timeout: 4) { agree.tap() }
        guard app.webViews.firstMatch.waitForExistence(timeout: 120) else { return }
        let loading = app.staticTexts["player.loading"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while loading.exists && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
        Thread.sleep(forTimeInterval: 3)
        let wide = app.windows.firstMatch.frame.width > 700
        func tap(_ x: Double, _ y: Double) { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap() }
        tap(0.5, wide ? 0.612 : 0.7)
        for (i, at) in [(0.7, 0.45), (0.3, 0.4), (0.65, 0.6), (0.35, 0.62), (0.5, 0.35), (0.72, 0.52)].enumerated() {
            Thread.sleep(forTimeInterval: 2.5)
            keepCreateShot("\(n)-8-game-\(i)", app)
            tap(at.0, at.1)
        }
    }

    @MainActor private func pick(_ ids: [String], of question: String, _ app: XCUIApplication, _ shot: String) {
        for (i, id) in ids.enumerated() {
            if !app.buttons["create.sheet.done"].firstMatch.exists { app.tapCreate("create.row.\(question)") }
            let choice = app.buttons["create.\(question).\(id)"].firstMatch
            if !choice.waitForExistence(timeout: 2) {
                let others = app.buttons["create.sheet.others"].firstMatch
                for _ in 0..<4 where others.exists && !others.isHittable { app.swipeUp(velocity: .slow) }
                if others.exists { others.tap() }
            }
            for _ in 0..<4 where !choice.isHittable { app.swipeUp(velocity: .slow) }
            choice.tap()
            Thread.sleep(forTimeInterval: 1.5)
            if i == ids.count - 1 {
                if !app.buttons["create.sheet.done"].firstMatch.exists { app.tapCreate("create.row.\(question)"); Thread.sleep(forTimeInterval: 1.5) }
                keepCreateShot(shot, app)
                app.closeCreateSheet()
            }
        }
    }
}
