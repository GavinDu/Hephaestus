import XCTest

extension XCUIApplication {
    enum ProfileSignIn { case apple, accessCode }

    /// The app under test, pointed at the local fake backend when CI (or a
    /// developer) set `HEPHAESTUS_BACKEND_URL` for the test runner, e.g. with
    /// `TEST_RUNNER_HEPHAESTUS_BACKEND_URL=https://localhost:8443 xcodebuild test ...`.
    /// Without it the app uses its normal backend.
    ///
    /// The app opens on Home. The older smoke tests were written for the
    /// Discover feed, so by default they still start there; pass
    /// `startOnHome: true` for the Home feed tests.
    ///
    /// `signedInAs` is a made-up creator from tools/fake-backend/seed.py; it
    /// has no effect without the fake backend.
    ///
    /// `signIn` is what a signed-out Profile offers. Tests run a Debug build,
    /// which asks for an access code, so by default they ask for the shipping
    /// Sign in with Apple screen instead. `.accessCode` is what a test build
    /// shows on a phone, and uses the practice server with real sessions.
    static func hephaestus(startOnHome: Bool = false, signedInAs fakeUser: String? = nil,
                           signIn: ProfileSignIn = .apple) -> XCUIApplication {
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
        if !startOnHome {
            app.launchArguments.append("--ui-test-start-discover")
        }
        return app
    }

    /// Create opens on Quick start when the backend has the guided questions,
    /// and on the form for a creator's own idea when it does not. This goes
    /// to that form either way.
    @MainActor
    func openOwnContentOnCreate() {
        let own = buttons["create.mode.own"].firstMatch
        let idea = textFields["create.idea"].firstMatch
        let deadline = Date().addingTimeInterval(20)
        while !own.exists && !idea.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.25) }
        guard own.exists else { return }
        // Large text can push the switch below the first screen.
        for _ in 0..<8 where !own.isHittable { scrollViews.firstMatch.swipeUp() }
        own.tap()
    }
}
