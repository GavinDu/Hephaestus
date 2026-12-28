import XCTest

extension XCUIApplication {
    enum ProfileSignIn { case apple, accessCode }

    /// The app under test, pointed at the local fake backend when CI (or a
    /// developer) set `HEPHAESTUS_BACKEND_URL` for the test runner, e.g. with
    /// `TEST_RUNNER_HEPHAESTUS_BACKEND_URL=https://localhost:8443 xcodebuild test ...`.
    /// Without it the app uses its normal backend.
    ///
    /// `signedInAs` is a made-up creator from tools/fake-backend/seed.py; it
    /// has no effect without the fake backend.
    ///
    /// `signIn` is what a signed-out Profile offers. Tests run a Debug build,
    /// which asks for an access code, so by default they ask for the shipping
    /// Sign in with Apple screen instead. `.accessCode` is what a test build
    /// shows on a phone, and uses the practice server with real sessions.
    ///
    /// The gallery's covers play their comics without end, and the test
    /// runner waits for a screen that holds still, so by default they do.
    static func hephaestus(signedInAs fakeUser: String? = nil,
                           signIn: ProfileSignIn = .apple, movingComics: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        SimulatorTouchRecord.attach(to: app)
        if signIn == .apple {
            app.launchArguments.append("--ui-test-release-sign-in")
        }
        if signIn == .accessCode {
            app.launchEnvironment["HEPHAESTUS_BACKEND_URL"] =
                ProcessInfo.processInfo.environment["HEPHAESTUS_SIGN_IN_BACKEND_URL"]
        } else if let url = ProcessInfo.processInfo.environment["HEPHAESTUS_BACKEND_URL"], !url.isEmpty {
            app.launchEnvironment["HEPHAESTUS_BACKEND_URL"] = url
            app.launchEnvironment["HEPHAESTUS_FAKE_USER"] = fakeUser
        }
        if !movingComics {
            app.launchArguments.append("--ui-test-still-comics")
        }
        return app
    }

    func firstElement(prefix: String, type: ElementType = .any) -> XCUIElement {
        descendants(matching: type)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .firstMatch
    }

    /// Launches on Discover and gives its first cover once the gallery
    /// shows. The first request on a freshly booted simulator can fail;
    /// Discover offers Try again, so use it a bounded number of times, as a
    /// person would. A gallery that never loads still fails the test.
    @MainActor @discardableResult
    func openDiscover(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        launch()
        XCTAssertTrue(descendants(matching: .any)["home.title"].firstMatch.waitForExistence(timeout: 20),
                      "The app should open on Discover.", file: file, line: line)
        let cover = firstElement(prefix: "home.cover.", type: .button)
        let retry = buttons["home.retry"].firstMatch
        for attempt in 1...3 where !cover.waitForExistence(timeout: 20) {
            guard retry.exists else { continue }
            print("DISCOVER: feed error, tapping Try again (attempt \(attempt))")
            retry.tap()
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 20), "Discover should show at least one cover.",
                      file: file, line: line)
        return cover
    }

    /// Short drags along the edge, so nothing is skipped between two looks.
    @MainActor
    func scrollDiscover(to element: XCUIElement, most: Int = 16, file: StaticString = #filePath, line: UInt = #line) {
        let window = windows.firstMatch
        let bottom = window.frame.height * 0.86
        for _ in 0..<most where !(element.exists && element.isHittable && element.frame.maxY < bottom) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.42)))
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) should come into view.", file: file, line: line)
    }
}
