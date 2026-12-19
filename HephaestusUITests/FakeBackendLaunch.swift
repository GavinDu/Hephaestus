import XCTest

extension XCUIApplication {
    /// The app under test, pointed at the local fake backend when CI (or a
    /// developer) set `HEPHAESTUS_BACKEND_URL` for the test runner, e.g. with
    /// `TEST_RUNNER_HEPHAESTUS_BACKEND_URL=https://localhost:8443 xcodebuild test ...`.
    /// Without it the app uses its normal backend.
    static func hephaestus() -> XCUIApplication {
        let app = XCUIApplication()
        if let url = ProcessInfo.processInfo.environment["HEPHAESTUS_BACKEND_URL"], !url.isEmpty {
            app.launchEnvironment["HEPHAESTUS_BACKEND_URL"] = url
        }
        return app
    }
}
