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
    ///
    /// The gallery's covers play their comics without end, and the test
    /// runner waits for a screen that holds still, so by default they do.
    static func hephaestus(startOnHome: Bool = false, signedInAs fakeUser: String? = nil,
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
        if !startOnHome {
            app.launchArguments.append("--ui-test-start-discover")
        }
        return app
    }
}
