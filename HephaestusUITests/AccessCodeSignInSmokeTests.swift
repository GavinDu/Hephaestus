import XCTest

/// Signing in with an access code, as a test build does on a real phone:
/// real sessions and the real Keychain, against the empty practice server
/// that tools/fake-backend/run.sh starts beside the fake backend. The code
/// is made up. Screenshots are kept for review.
final class AccessCodeSignInSmokeTests: XCTestCase {
    /// Set in tools/fake-backend/run.sh.
    private static let practiceCode = "practice-code"
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf((ProcessInfo.processInfo.environment["HEPHAESTUS_SIGN_IN_BACKEND_URL"] ?? "").isEmpty,
                      "Signing in needs the practice server.")
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Written for the iPhone tab bar.")
    }

    override func tearDownWithError() throws {
        if let app {
            if let run = testRun, run.totalFailureCount > 0 { keep(app, "sign-in-on-failure") }
            // The Keychain outlives the app: leave no session for later tests.
            MainActor.assumeIsolated {
                app.terminate()
                app.launchArguments.append("--ui-test-clear-session")
                app.launch()
                app.terminate()
            }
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
    private func openProfile(_ app: XCUIApplication) {
        app.launch()
        let tab = app.tabBars.buttons["Profile"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        app.tapReceived(tab)
    }

    /// Signs in and waits for the server's answer. A slow simulator can stall
    /// a newly launched app's first secure requests for minutes, so "try again
    /// in a minute" gets more tries, as a person would give it. Any other
    /// answer is final.
    @MainActor
    private func submit(_ code: String, in app: XCUIApplication) {
        let field = app.secureTextFields["profile.accessCode.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "A test build should ask for the access code.")
        app.tapReceived(field)
        field.typeText(code)
        let button = app.buttons["profile.accessCode.signIn"].firstMatch
        let status = app.staticTexts["session-status"].firstMatch
        for attempt in 1...6 {
            app.tapReceived(button)
            // The old message goes when the request starts, so this is its answer.
            XCTAssertTrue(status.waitForExistence(timeout: 90), "Sign-in should end with a message.")
            print("SIGN_IN attempt=\(attempt) status=\(status.label)")
            guard status.label.hasSuffix("in a minute.") else { return }
        }
    }

    /// Taps a button of the Account section, which sits below your creator
    /// profile once you are signed in.
    @MainActor
    private func tapInAccount(_ label: String, in app: XCUIApplication) {
        let button = app.buttons[label].firstMatch
        for _ in 0..<4 where !(button.exists && button.isHittable) { app.swipeUp() }
        XCTAssertTrue(button.exists && button.isHittable, "\(label) should be in reach.")
        app.tapReceived(button)
    }

    @MainActor
    private func waitUntilConnected(_ app: XCUIApplication) {
        let row = app.descendants(matching: .any)["profile.account.session-row"].firstMatch
        // Case matters: signed out reads "Not connected".
        let connected = expectation(for: NSPredicate(format: "label CONTAINS %@", "Connected"), evaluatedWith: row)
        wait(for: [connected], timeout: 40)
    }

    @MainActor
    func testAccessCodeSignInSurvivesARelaunchSignOutAndDeletion() throws {
        let app = XCUIApplication.hephaestus(signIn: .accessCode)
        self.app = app
        app.launchArguments.append("--ui-test-clear-session")
        openProfile(app)

        let button = app.buttons["profile.accessCode.signIn"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCTAssertFalse(button.isEnabled, "There is nothing to send yet.")
        XCTAssertGreaterThanOrEqual(button.frame.height, 43.5)
        XCTAssertFalse(app.buttons["Sign in with Apple"].exists,
                       "A test build can't use Apple sign-in, so it shouldn't offer it.")
        keep(app, "sign-in-start")

        let show = app.buttons["profile.accessCode.show"].firstMatch
        app.tapReceived(show)
        XCTAssertTrue(app.textFields["profile.accessCode.field"].firstMatch.waitForExistence(timeout: 5),
                      "The code can be shown while it is typed.")
        app.tapReceived(show)

        submit("not-the-code", in: app)
        let status = app.staticTexts["session-status"].firstMatch
        XCTAssertTrue(status.label.contains("isn't right"), "Unexpected message: \(status.label)")
        keep(app, "sign-in-wrong-code")

        submit(Self.practiceCode, in: app)
        waitUntilConnected(app)
        // Loading your own profile needs the session the server just gave.
        XCTAssertTrue(app.descendants(matching: .any)["profile.me.emptyGames"].firstMatch.waitForExistence(timeout: 30),
                      "The signed-in profile should load.")
        keep(app, "sign-in-done")

        // Opened again, the phone is still signed in.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-test-clear-session" }
        openProfile(app)
        waitUntilConnected(app)

        tapInAccount("Sign out", in: app)
        submit(Self.practiceCode, in: app)
        waitUntilConnected(app)

        // A deleted account is gone for good; the code then starts a new one.
        tapInAccount("Delete account", in: app)
        let confirm = app.alerts.buttons["Delete account"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.secureTextFields["profile.accessCode.field"].firstMatch.waitForExistence(timeout: 40))
        submit(Self.practiceCode, in: app)
        waitUntilConnected(app)
    }
}
