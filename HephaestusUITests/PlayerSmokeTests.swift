//
//  PlayerSmokeTests.swift
//  HephaestusUITests
//
//  Phase 4 of the fused detect-and-fix flow (device matrix): the one
//  end-to-end UI test that matters — Discover loads the live feed, Play
//  opens the Pixi player sheet, and a WKWebView actually appears and
//  boots a game. It runs in its own CI job so the production backend's
//  uptime never gates the unit tests, and its failure is the signal
//  that the app <-> server path broke.
//

import XCTest
import UIKit

/// Fixed, privacy-safe reason codes for *actual* native player smoke.
/// Never serialize raw server text, full XCUI tree, URLs, tokens or creator data.
private func safePlayerSmokeFailureCode(_ message: String) -> String {
    switch message {
    case "Check your connection and try again.": return "network"
    case "This game is no longer available. Return to the feed to try another game.": return "unavailable"
    case "This game package is invalid or exceeds its resource limits. Return to the feed to try another game.": return "invalid_package"
    case "This game needs a newer version of the app. Update the app and try again.": return "incompatible"
    case "You don't have access to this game. Return to the feed or sign in again.": return "access_denied"
    case "The player couldn't load this game.": return "unknown"
    case "Your account session changed. Return to the feed and reopen this game.": return "session_revoked"
    case "The player kept stopping — its web process ended repeatedly. Close and reopen the game.": return "process_terminated"
    case "The game has not drawn its first scene. Tap Retry or return to the feed.": return "no_scene_timeout"
    default: return "unclassified"
    }
}

final class PlayerSmokeTests: XCTestCase {

    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// On failure, attach a screenshot of whatever the app was showing:
    /// a render failure without a picture of what rendered is almost
    /// unactionable for the next iteration (docs/TESTING_FRAMEWORK.md
    /// §5.4). The success-path screenshot after boot settles stays in
    /// the test body as the baseline. Verified by the Hephaestus CI
    /// xcode job — this VM has no Xcode to compile Swift locally.
    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
        if let run = testRun, run.totalFailureCount > 0, let app {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "player-on-failure"
            shot.lifetime = .keepAlways
            add(shot)
        }
        app = nil
        try super.tearDownWithError()
    }

    func testPlayerSmokeFailureClassificationNeverSerializesPrivateText() {
        XCTAssertEqual(safePlayerSmokeFailureCode("Check your connection and try again."), "network")
        XCTAssertEqual(safePlayerSmokeFailureCode("The player couldn't load this game."), "unknown")
        XCTAssertEqual(safePlayerSmokeFailureCode(
            "The player kept stopping — its web process ended repeatedly. Close and reopen the game."
        ), "process_terminated")
        XCTAssertEqual(safePlayerSmokeFailureCode(
            "The game has not drawn its first scene. Tap Retry or return to the feed."
        ), "no_scene_timeout")
        XCTAssertEqual(safePlayerSmokeFailureCode(
            "https://private.example.test/?token=bearer&creator=secret"
        ), "unclassified")
        XCTAssertEqual(safePlayerSmokeFailureCode(""), "unclassified")
    }

    @MainActor
    func testDiscoverLaunchesPlayer() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        let cover = app.openDiscover()
        app.tapReceived(cover)
        let play = app.firstElement(prefix: "home.post.play.", type: .button)
        XCTAssertTrue(play.waitForExistence(timeout: 10) && play.isHittable,
                      "A cover should open its comic with Play in reach.")
        play.tap()

        // The player is a bridgeless WKWebView in a full-screen sheet;
        // the web view is in the hierarchy from the moment the sheet
        // presents (a loading overlay sits on top while it boots).
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30),
                      "Player sheet has no WKWebView; web_exists=\(web.exists)")
        print("SMOKE: player web view visible")

        // A loaded game must always have a stable, accessible way back to
        // the feed; this catches toolbar regressions independently of copy.
        let done = app.buttons["player.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10),
                      "Player sheet has no Done control; done_exists=\(done.exists)")

        // A web view appearing is not evidence that its navigation has finished.
        // The previous fixed six-second sleep captured a still-loading sheet
        // while the smoke test reported success. Wait for the *actual* loading
        // overlay to disappear, fail on an actionable retry state, and retain
        // the failure screenshot through tearDownWithError when either happens.
        let loading = app.staticTexts["player.loading"].firstMatch
        let failed = app.buttons["player.retry"].firstMatch
        let navigationDeadline = Date().addingTimeInterval(90)
        while loading.exists && !failed.exists && Date() < navigationDeadline {
            Thread.sleep(forTimeInterval: 1)
        }
        let errorText = app.staticTexts["player.error.message"].firstMatch
        let safeReason = errorText.exists
            ? safePlayerSmokeFailureCode(errorText.label) : "no_error_text"
        let evidence = "reason=\(safeReason) loading=\(loading.exists) retry=\(failed.exists) web=\(web.exists) done=\(done.exists)"
        XCTAssertFalse(failed.exists,
                       "Player entered a recoverable failure instead of loading its game. \(evidence)")
        XCTAssertFalse(loading.exists,
                       "Player remained on the loading overlay after bounded navigation. \(evidence)")
        // This certifies native navigation/overlay readiness, not a verified
        // in-game win or first-render frame. Browser playtest owns that gate.
        // The old source-only .frame on the toolbar Button passed existence,
        // but PR #239's real iPhone/iPad native test rejected its hit target.
        // Require actual XCUI hittability and both measured dimensions.
        // Preserve original native pixels even if the safe-area host still
        // constrains Done. A failed hitbox must leave actionable screenshot
        // evidence, never be made green by broadening XCTest's tolerance.
        let fullScreen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        fullScreen.name = "player-real-done-44pt-native-fullscreen"
        fullScreen.lifetime = .keepAlways
        add(fullScreen)
        print("PLAYER_DONE_NATIVE_AX frame=\(done.frame) screen=\(app.windows.firstMatch.frame)")
        XCTAssertEqual(app.buttons.matching(identifier: "player.done").count, 1,
                       "One native escape owner only; no duplicate toolbar/overlay Done.")
        XCTAssertTrue(done.isHittable,
                      "Player Done must be physically reachable above WKWebView.")
        XCTAssertGreaterThanOrEqual(done.frame.width, 44,
                                    "Player Done requires an actual >=44pt-wide hit target.")
        XCTAssertGreaterThanOrEqual(done.frame.height, 44,
                                    "Player Done requires an actual >=44pt-tall hit target.")
        // A ToolbarItem ShareLink likewise measured only 36pt tall on BOTH
        // genuine native devices in PR #467. The player-owned safe-area row
        // must host one real system ShareLink, not a decorative SF Symbol.
        let share = app.buttons["player.share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10) && share.isHittable,
                      "System Share game must be reachable above live WKWebView.")
        XCTAssertEqual(share.label, "Share game")
        XCTAssertGreaterThanOrEqual(share.frame.width, 44,
                                    "Player Share requires a >=44pt-wide native hit target.")
        XCTAssertGreaterThanOrEqual(share.frame.height, 44,
                                    "Player Share requires a >=44pt-tall native hit target.")
        print("PLAYER_SHARE_NATIVE_AX frame=\(share.frame)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "player-after-boot"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Open a real creator from the row of circles, with the numbers the
    /// server has for them.
    @MainActor
    func testArcadePulseCreatorProfileRendersLiveData() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        let cover = app.openDiscover()
        app.tapReceived(app.firstElement(prefix: "home.creator.", type: .button))
        let header = app.descendants(matching: .any)["creator.profile.header"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 30),
                      "Creator profile must render server-backed identity and metrics.")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "arcade-pulse-creator-profile"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.exists && done.isHittable)
        done.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 10) && cover.isHittable,
                      "Closing a creator's profile must be back at the feed.")
    }

    /// Route through a REAL creator loaded from the live public feed.
    /// An active guest Follow button is not a safe substitute for sign-in.
    @MainActor
    func testArcadePulseCreatorGuestSignInRoutesToProfileAfterDismiss() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.openDiscover()
        app.tapReceived(app.firstElement(prefix: "home.creator.", type: .button))
        let header = app.descendants(matching: .any)["creator.profile.header"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 25))
        let hint = app.descendants(matching: .any)["creator.profile.signInHint"].firstMatch
        XCTAssertTrue(hint.exists, "A guest must see truthful sign-in guidance.")
        XCTAssertFalse(app.buttons["creator.profile.follow"].firstMatch.exists,
                       "A signed-out viewer must not submit a Follow write.")
        let route = app.buttons["creator.profile.openProfile"].firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 8) && route.isHittable)
        XCTAssertGreaterThanOrEqual(route.frame.height, 44)
        route.tap()
        let realGuidance = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Sign in with Apple to publish")).firstMatch
        XCTAssertTrue(realGuidance.waitForExistence(timeout: 18),
                      "Dismiss Creator first, then show the real native Profile destination.")
        XCTAssertFalse(header.exists, "An old creator sheet must not cover the Profile destination.")
        let realSignIn = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(realSignIn.exists && realSignIn.isHittable,
                      "The destination must expose functional Apple sign-in, not a fake CTA.")
        let arrived = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        arrived.name = isPad ? "arcade-pulse-ipad-creator-guest-profile-arrived" :
                               "arcade-pulse-iphone-creator-guest-profile-arrived"
        arrived.lifetime = .keepAlways
        add(arrived)
        XCUIDevice.shared.orientation = .portrait
    }

    /// Normal Done from a REAL Creator Directory must never send a guest to
    /// Profile. The actual directory still calls the deployed endpoint; we
    /// do not seed fake creator IDs or turn a failed JSON request into empty.
    @MainActor
    func testArcadePulseCreatorDirectoryNormalDoneKeepsFeedDestination() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        // The directory must be there even when the feed can't load.
        app.launchArguments.append("--ui-test-feed-error-state")
        app.launch()
        let menu = app.buttons["discover.more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15) && menu.isHittable,
                      "Discover must offer its menu even when the feed is unavailable.")
        func capture(_ stage: String) {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            let name = "arcade-pulse-creator-normal-done-" + stage
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = name + "-ax"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }

        for attempt in 1...2 {
            app.tapReceived(menu)
            let openDirectory = app.buttons["Find creators"].firstMatch
            guard openDirectory.waitForExistence(timeout: 5) && openDirectory.isHittable else {
                capture("missing-entry-\(attempt)")
                XCTFail("Real Creator entry must be reachable before each single tap.")
                return
            }
            capture("entry-before-\(attempt)")
            print("UI_CREATOR_XCT_BEFORE_TAP attempt=\(attempt) hittable=\(openDirectory.isHittable) rect=\(openDirectory.frame)")
            openDirectory.tap()
            let directory = app.navigationBars["Creators"].firstMatch
            guard directory.waitForExistence(timeout: 10) else {
                print("UI_CREATOR_XCT_AFTER_TAP attempt=\(attempt) navigation=false done=\(app.buttons["creator.discovery.done"].firstMatch.exists) entry=\(openDirectory.exists)")
                capture("missing-directory-\(attempt)")
                XCTFail("The actual native Creator Directory must open.")
                return
            }
            print("UI_CREATOR_XCT_AFTER_TAP attempt=\(attempt) navigation=true")
            let doneMatches = app.buttons.matching(identifier: "creator.discovery.done")
            let done = doneMatches.firstMatch
            guard done.waitForExistence(timeout: 5) && done.isHittable else {
                capture("missing-done-\(attempt)")
                XCTFail("Normal Done must be a hittable native sheet action.")
                return
            }
            XCTAssertEqual(doneMatches.count, 1, "Directory must have one Done owner.")
            XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -0.001, dy: -0.001).contains(done.frame))
            let search = app.searchFields.firstMatch
            if search.exists && search.isHittable {
                XCTAssertFalse(done.frame.intersects(search.frame),
                               "Done must not overlap the native creator search.")
            }
            XCTAssertGreaterThanOrEqual(done.frame.width + 0.000001, 44)
            XCTAssertGreaterThanOrEqual(done.frame.height + 0.000001, 44)
            capture("before-\(attempt)")
            done.tap()
            let sheetGone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: directory
            )
            let result = XCTWaiter.wait(for: [sheetGone], timeout: 8)
            capture("after-\(attempt)")
            guard result == .completed else {
                XCTFail("Normal Done must fully dismiss the Directory sheet.")
                return
            }
            XCTAssertTrue(menu.waitForExistence(timeout: 8) && menu.isHittable,
                          "Closing Directory normally must return to Discover, not Profile.")
            XCTAssertFalse(app.buttons["Sign in with Apple"].firstMatch.exists,
                           "Normal Directory Done cannot trigger a guest sign-in route.")
        }
    }

    /// Prove the actual Create screen, not a marketing concept, exposes
    /// a reachable photo picker and blocks upload before consent and art.
    @MainActor
    func testArcadePulseCreateEntryConsentAndControls() throws {
        let app = XCUIApplication.hephaestus()
        self.app = app
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        // Capture the actual iPad Create destination without bypassing any
        // permission, upload or game-generation actions.
        if isPad { app.launchArguments.append("--ui-test-create-entry") }
        app.launch()
        if !isPad {
            let createTab = app.tabBars.buttons["Create"].firstMatch
            XCTAssertTrue(createTab.waitForExistence(timeout: 15),
                          "Create must remain a visible native app tab.")
            createTab.tap()
        }
        let hero = app.descendants(matching: .any)["create.pick.hero"].firstMatch
        let choose = app.descendants(matching: .any)["create.pick.chooseDrawing"].firstMatch
        let idea = app.textFields["create.idea"].firstMatch
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 10))
        // One page: add photos and videos, or type an idea, then Make.
        XCTAssertTrue(choose.waitForExistence(timeout: 10) && choose.isHittable,
                      "Adding photos and videos must be the first thing on the page.")
        XCTAssertGreaterThanOrEqual(choose.frame.height, 44)
        XCTAssertTrue(idea.exists && idea.label.contains("Your game idea"),
                      "The idea TextField needs a VoiceOver label.")
        XCTAssertGreaterThanOrEqual(idea.frame.height, 44)
        // Signed out, the one button says what it needs. It opens Profile
        // and sends nothing.
        XCTAssertTrue(make.exists && make.label.contains("Sign in"),
                      "Making a game needs an account, and the button must say so.")
        // Permission to upload is asked right before pictures are sent;
        // with no picture nothing can be uploaded.
        XCTAssertFalse(app.buttons["create.sourceConsent"].firstMatch.exists,
                       "No upload permission before a picture exists.")
        // Signed-out/empty Create must not invent a selected drawing or
        // imply a failed backend analysis or automatic retry already exists.
        XCTAssertFalse(app.buttons["create.failure.edit"].firstMatch.exists)
        XCTAssertFalse(app.buttons["create.failure.discard"].firstMatch.exists)
        XCTAssertFalse(app.buttons["create.picture.1"].firstMatch.exists)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = isPad ? "arcade-pulse-create-entry-ipad" : "arcade-pulse-create-entry-iphone"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        if !isPad {
            let projects = app.buttons["create.myProjects"].firstMatch
            XCTAssertTrue(projects.waitForExistence(timeout: 10) && projects.isHittable,
                          "Compact Create must expose an accessible My projects entry.")
            XCTAssertGreaterThanOrEqual(projects.frame.height, 44)
            projects.tap()
            let studio = app.descendants(matching: .any)["studio.arcadePulse.root"].firstMatch
            XCTAssertTrue(studio.waitForExistence(timeout: 10),
                          "My projects must open the real owner-only Studio, not a dead CTA.")
            let evidence = XCTAttachment(screenshot: app.screenshot())
            evidence.name = "arcade-pulse-iphone-studio-signed-out"
            evidence.lifetime = .keepAlways
            add(evidence)
            let signIn = app.buttons["studio.openProfile"].firstMatch
            XCTAssertTrue(signIn.waitForExistence(timeout: 5) && signIn.isHittable)
            signIn.tap()
            let appleSignIn = app.buttons["Sign in with Apple"].firstMatch
            XCTAssertTrue(appleSignIn.waitForExistence(timeout: 10),
                          "Studio must dismiss BEFORE the actual Profile sign-in entry appears.")
            XCTAssertTrue(appleSignIn.isHittable,
                          "Real Apple sign-in must not be obscured by lingering Studio.")
            XCTAssertFalse(studio.isHittable,
                           "Former Studio sheet must not cover Profile after dismissal.")
            let arrived = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            arrived.name = "arcade-pulse-iphone-create-studio-profile-arrived"
            arrived.lifetime = .keepAlways
            add(arrived)
        }
    }

    /// Native keyboard Search and Topic Apply are the same real Creator
    /// query. Never seed an artificial Creator when the deployed API fails.
    @MainActor
    func testArcadePulseCreatorTopicSearchKeyboardAndApplyAreReachable() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-feed-error-state")
        app.launch()

        let menu = app.buttons["discover.more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15) && menu.isHittable)
        app.tapReceived(menu)
        let discover = app.buttons["Find creators"].firstMatch
        XCTAssertTrue(discover.waitForExistence(timeout: 5) && discover.isHittable,
                      "Discover must expose the Creator Directory destination.")
        discover.tap()

        let topic = app.textFields["creator.discovery.topicInput"].firstMatch
        let apply = app.buttons["creator.discovery.topicApply"].firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 10) && topic.isHittable)
        XCTAssertTrue(apply.waitForExistence(timeout: 10) && apply.isHittable)
        // These must be actual hit targets, not only oversized outer layout.
        XCTAssertGreaterThanOrEqual(topic.frame.height, 44)
        XCTAssertGreaterThanOrEqual(apply.frame.width, 44)
        XCTAssertGreaterThanOrEqual(apply.frame.height, 44)

        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "arcade-pulse-creator-native-apply-before-keyboard"
        before.lifetime = .keepAlways
        add(before)

        // A previous exact-head failure read "p" immediately after the
        // combined type/Return event, but its original later screenshot
        // showed "puzzle". Separate editing and submission observations
        // rather than accepting a truncated query or adding a blind sleep.
        func requireCompleteTopic(_ stage: String) {
            // #889: distinguish a delayed AX observation from lost editing
            // state. Record only equality/length and fixed UI metadata, not
            // creator data or the text itself. Neither strict gate is relaxed.
            func valueWitness(_ value: String?) -> String {
                guard let value else { return "non-string" }
                return "exact=\(value == "puzzle"),length=\(value.count)"
            }
            // AX queries are separate observations, not an atomic snapshot.
            // Expose their cost rather than hiding a pre-wait delay.
            func locatorWitness(_ phase: String) -> [String] {
                let started = ProcessInfo.processInfo.systemUptime
                let fields = [
                    "\(phase).topicCount=\(app.textFields.matching(identifier: "creator.discovery.topicInput").count)",
                    "\(phase).topicHittable=\(topic.isHittable)",
                    "\(phase).topicFrame=\(topic.frame)",
                    "\(phase).keyboardCount=\(app.keyboards.count)"
                ]
                return fields + ["\(phase).locatorSeconds=\(ProcessInfo.processInfo.systemUptime - started)"]
            }
            let initialValue = topic.value as? String
            let beforeWait = locatorWitness("beforeWait")
            let start = ProcessInfo.processInfo.systemUptime
            let fullValue = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "puzzle"),
                object: topic)
            let result = XCTWaiter.wait(for: [fullValue], timeout: 5)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let observedValue = topic.value as? String
            let afterWait = locatorWitness("afterWait")
            let original = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            original.name = "arcade-pulse-creator-topic-" + stage
            original.lifetime = .keepAlways
            add(original)
            let metadata = [
                "stage=\(stage)",
                "initial=\(valueWitness(initialValue))",
                "postWait=\(valueWitness(observedValue))",
                "waitResult=\(result.rawValue)",
                "waitSeconds=\(elapsed)"
            ]
            let observation = (metadata + beforeWait + afterWait).joined(separator: "\n")
            let witness = XCTAttachment(string: observation)
            witness.name = "arcade-pulse-creator-topic-" + stage + "-observation"
            witness.lifetime = .keepAlways
            add(witness)
            XCTAssertEqual(result, .completed,
                           "Native topic must settle to the complete query at " + stage)
            XCTAssertEqual(observedValue, "puzzle",
                           "The actual topic input must preserve the complete typed query at " + stage)
        }

        topic.tap()
        topic.typeText("puzzle")
        requireCompleteTopic("before-submit")
        // Use the real focused keyboard Return/Search action, not the
        // visible Apply fallback, so this path still tests native submit.
        topic.typeText("\n")
        requireCompleteTopic("after-submit")
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = "arcade-pulse-creator-topic-search-portrait"
        after.lifetime = .keepAlways
        add(after)

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(10)
        while window.frame.width <= window.frame.height && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height,
                             "Record actual landscape viewport, not rotated image metadata.")
        XCTAssertTrue(topic.waitForExistence(timeout: 10))
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(apply.frame.height, 44)
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "arcade-pulse-creator-topic-search-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCUIDevice.shared.orientation = .portrait
    }

    /// Accessibility5 must not turn the readable dark Create idea field into
    /// an unreachable decorative field. Preserve original actual native pixels
    /// without picking a private photo, granting consent, or publishing.
    @MainActor
    func testArcadePulseCreateIdeaAccessibility5ContrastAndInput() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.launchArguments.append("--ui-test-create-entry")
        }
        app.launch()
        if UIDevice.current.userInterfaceIdiom == .phone {
            let tab = app.tabBars.buttons["Create"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15) && tab.isHittable)
            tab.tap()
        }
        let keywords = app.textFields["create.idea"].firstMatch
        XCTAssertTrue(keywords.waitForExistence(timeout: 15))
        // A hittable accessibility node can still sit under translucent
        // floating tabs. Scroll the REAL SwiftUI Create ScrollView, not app
        // chrome, until the whole input is inside the unobscured viewport.
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 8),
                      "Create must expose an actual scrollable form.")
        let tabBar = app.tabBars.firstMatch
        let window = app.windows.firstMatch
        // The Make bar floats over the page too, above the tabs.
        let makeBar = app.buttons["create.make"].firstMatch
        let unobscuredBottom = min(tabBar.exists ? tabBar.frame.minY : window.frame.maxY,
                                   makeBar.exists ? makeBar.frame.minY : window.frame.maxY)
        // Short drags, in whichever way the field is off: at this size a
        // swipe can fling the page past it.
        let highest = window.frame.minY + 8
        let lowest = unobscuredBottom - 28
        for _ in 0..<24 {
            let frame = keywords.frame
            if keywords.isHittable && frame.minY >= highest && frame.maxY <= lowest { break }
            let up = frame.maxY > lowest
            let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.6 : 0.35))
            let to = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.35 : 0.6))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(keywords.isHittable,
                      "At Accessibility5 the genuine idea prompt must be scroll-reachable.")
        XCTAssertLessThanOrEqual(keywords.frame.maxY, unobscuredBottom - 28,
                                 "Do not tap the idea field through the floating tab bar.")
        XCTAssertGreaterThanOrEqual(keywords.frame.height, 44)
        let label = keywords.label
        XCTAssertTrue(label.contains("Your game idea"),
                      "VoiceOver must describe the real input at Accessibility5.")
        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "arcade-pulse-create-idea-a5-native-prompt"
        before.lifetime = .keepAlways
        add(before)

        keywords.tap()
        let nativeKeyboard = app.keyboards.firstMatch
        // Accessibility5 scroll/focus settlement may consume the first
        // genuine tap. Recheck the SAME real input once without increasing
        // the eight-second focus budget or fabricating a focused field.
        var keyboardVisible = nativeKeyboard.waitForExistence(timeout: 4)
        if !keyboardVisible && keywords.isHittable {
            keywords.tap()
            keyboardVisible = nativeKeyboard.waitForExistence(timeout: 4)
        }
        if !keyboardVisible {
            let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            evidence.name = "arcade-pulse-create-idea-a5-native-focus-failed"
            evidence.lifetime = .keepAlways
            add(evidence)
        }
        guard keyboardVisible else {
            XCTFail("The native Create idea field must really receive keyboard focus within 8s after at most two genuine taps.")
            return
        }
        keywords.typeText("puzzle")
        // XCUITest can return from typeText before SwiftUI publishes the
        // accessibility value. Wait for the *whole* actual native input,
        // never accept a prefix such as "p" or inject a fake value.
        // The predicate waiter can time out despite the real native field
        // already committing "puzzle". Observe that exact AX value within
        // the same five-second monotonic deadline, never accept a prefix.
        let commitDeadline = ProcessInfo.processInfo.systemUptime + 5
        var observedValue = keywords.value as? String
        while observedValue != "puzzle" &&
              ProcessInfo.processInfo.systemUptime < commitDeadline {
            Thread.sleep(forTimeInterval: 0.1)
            observedValue = keywords.value as? String
        }
        // Retain original native screenshot even when input commit fails.
        let typedEvidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        typedEvidence.name = "arcade-pulse-create-idea-a5-post-type-commit"
        typedEvidence.lifetime = .keepAlways
        add(typedEvidence)
        XCTAssertEqual(
            observedValue, "puzzle",
            "Real Create field must commit every typed character within 5s; " +
            "actual accessibility value: \(String(describing: observedValue))"
        )
        XCTAssertEqual(keywords.value as? String, "puzzle")
        // A typed idea alone is enough to make a game, and nothing is
        // uploaded, so no consent switch appears. Do not tap Make: that
        // would really generate a game.
        let make = app.buttons["create.make"].firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: 5) && make.isEnabled,
                      "Make must stay in reach with an idea typed.")
        XCTAssertFalse(app.buttons["create.sourceConsent"].firstMatch.exists,
                       "Typing an idea must not ask for picture upload consent.")
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = "arcade-pulse-create-idea-a5-native-typed"
        after.lifetime = .keepAlways
        add(after)
    }

    /// The preferences modal may not claim a successful write until the
    /// backend confirms. Simulate a failed write without changing any user
    /// settings or generating fictitious game/creator data.
    @MainActor
    func testArcadePulseFeedPreferencesFailureStaysEditable() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus(signedInAs: "fake-mika")
        self.app = app
        app.launchArguments.append("--ui-test-feed-preferences-failure-state")
        app.openDiscover()
        app.tapReceived(app.buttons["discover.more"].firstMatch)
        let open = app.buttons["Feed preferences"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5) && open.isHittable)
        open.tap()
        let title = app.navigationBars["Tune your feed"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let save = app.descendants(matching: .any)["feed.preferences.save"].firstMatch
        let reset = app.descendants(matching: .any)["feed.preferences.reset"].firstMatch
        XCTAssertTrue(save.exists && save.isHittable)
        XCTAssertGreaterThanOrEqual(save.frame.height, 44)
        save.tap()
        let error = app.descendants(matching: .any)["feed.preferences.error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10),
                      "Failed preferences update must be visible inside the still-open sheet.")
        XCTAssertTrue(title.exists && save.isEnabled,
                      "Failure must preserve selections and permit a real retry.")
        let saveShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        saveShot.name = "arcade-pulse-feed-preferences-save-failed"
        saveShot.lifetime = .keepAlways
        add(saveShot)
        // A real feed can offer more topics than fit in the iPad form
        // sheet, which pushes Reset below the fold. Scroll the actual
        // list to it, as a person would; it must still be hittable.
        let list = app.collectionViews.firstMatch
        for _ in 0..<6 where !(reset.exists && reset.isHittable) && list.exists {
            list.swipeUp()
        }
        XCTAssertTrue(reset.exists && reset.isHittable)
        reset.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertTrue(title.exists,
                      "Reset failure cannot close the sheet or pretend preferences were cleared.")
        let resetShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        resetShot.name = "arcade-pulse-feed-preferences-reset-failed"
        resetShot.lifetime = .keepAlways
        add(resetShot)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.exists && done.isHittable)
        done.tap()
        XCTAssertFalse(title.waitForExistence(timeout: 2),
                       "Done must still dismiss the editable preferences sheet.")
    }

    /// With no feed to show, Discover says why in plain words and offers one
    /// way on, in reach in both orientations.
    @MainActor
    func testDiscoverOffersTryAgainWhenTheFeedCannotLoad() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-feed-error-state")
        app.launch()

        let retry = app.buttons["home.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15) && retry.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        XCTAssertTrue(app.staticTexts[
            "The game service couldn't establish a secure connection. Check your network and try again."
        ].firstMatch.exists, "The message must use plain language, not raw network errors.")
        XCTAssertFalse(app.firstElement(prefix: "home.cover.").exists)
        let snapshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        snapshot.name = "arcade-pulse-feed-unavailable-recovery-portrait"
        snapshot.lifetime = .keepAlways
        add(snapshot)

        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(12)
        while window.frame.width <= window.frame.height && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        for _ in 0..<4 where !retry.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(retry.isHittable, "Try again must be in reach in landscape.")
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "arcade-pulse-feed-unavailable-recovery-" + (isPad ? "ipad" : "iphone") + "-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCUIDevice.shared.orientation = .portrait
    }

    /// Verify the real saved/recent game library remains reachable through
    /// native tabs and preserves truthful empty/network states.
    @MainActor
    func testArcadePulseLibraryNavigation() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("iPad uses the adaptive NavigationSplitView sidebar.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launch()
        let libraryTab = app.tabBars.buttons["Library"].firstMatch
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 15))
        libraryTab.tap()
        let library = app.descendants(matching: .any)["library.arcadePulse"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10),
                      "Saved/recent Library should be a real navigable Arcade Pulse surface.")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "arcade-pulse-library-iphone"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // When signed out, an account-owned saved list must offer a real
        // Profile route rather than a misleading empty collection.
        let signIn = app.buttons["library.signIn"].firstMatch
        // Clean native CI is signed out; fail if the real CTA is absent.
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
        let savedCaption = app.staticTexts["library.savedCount.status"].firstMatch
        XCTAssertTrue(savedCaption.waitForExistence(timeout: 8),
                      "Saved count must expose real account state rather than a decorative dash.")
        XCTAssertEqual(savedCaption.label, "Sign in to see saved-game count",
                       "Signed-out Library must not imply confirmed zero saves.")
        if signIn.exists {
            XCTAssertTrue(signIn.isHittable)
            XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
            signIn.tap()
            let profile = app.tabBars.buttons["Profile"].firstMatch
            XCTAssertTrue(profile.waitForExistence(timeout: 10) && profile.isSelected,
                          "Library sign-in must navigate to the real Profile tab.")
            libraryTab.tap()
            XCTAssertTrue(library.waitForExistence(timeout: 10))
        }
        let discover = app.tabBars.buttons["Discover"].firstMatch
        XCTAssertTrue(discover.exists && discover.isHittable,
                      "Native tab navigation must remain reachable.")
        discover.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.title"].firstMatch.waitForExistence(timeout: 10),
                      "Returning from Library must show Discover again.")
    }

    /// Native toolbar acceptance on actual Library/account state.
    /// Assert disabled only when the genuine recent shelf is observed empty;
    /// never fake a recent game or clear server-owned saved games to pass.
    @MainActor
    func testArcadePulseLibraryClearRecentToolbarHasReal44ptTarget() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-library-entry")
        app.launch()

        let library = app.descendants(matching: .any)["library.arcadePulse"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15),
                      "Native Library destination must be presented, not a toolbar fixture.")
        let clear = app.buttons["library.toolbar.clearRecent"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 10),
                      "The actual Library clear action must have a stable native identity.")
        XCTAssertEqual(clear.label, "Clear recent")
        XCTAssertEqual(app.buttons.matching(identifier: "library.toolbar.clearRecent").count, 1,
                       "Exactly one native destructive toolbar action is allowed.")
        // Native simulator history may legitimately contain a recently
        // played REAL game from an earlier test. Test the disabled-state
        // contract only when the actual Library declares its list empty,
        // never reset/forge account history just to make this test green.
        let actualEmptyRecent = app.staticTexts["No recent games"].firstMatch.exists
        if actualEmptyRecent {
            XCTAssertFalse(clear.isEnabled,
                           "An actually empty Library must disable destructive Clear recent.")
        }
        func assertActualTarget(_ orientation: String) {
            XCTAssertTrue(clear.exists, "Native Library toolbar action missing in \\(orientation).")
            let rect = clear.frame
            XCTAssertFalse(rect.isNull || rect.isEmpty)
            XCTAssertGreaterThanOrEqual(rect.width + 0.000001, 44,
                                        "Inner Clear recent action is narrower than 44pt.")
            XCTAssertGreaterThanOrEqual(rect.height + 0.000001, 44,
                                        "Inner Clear recent action is shorter than 44pt.")
            XCTAssertTrue(app.windows.firstMatch.frame.intersects(rect),
                          "Clear recent must remain within the genuine app window.")
            let tabs = app.tabBars.firstMatch
            if tabs.exists {
                XCTAssertLessThan(rect.maxY, tabs.frame.minY,
                                  "Destructive toolbar action cannot overlap native bottom tabs.")
            }
        }
        assertActualTarget("portrait")
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-library-clear-recent-real-44pt-portrait"
        portrait.lifetime = .keepAlways
        add(portrait)

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(12)
        while window.frame.width <= window.frame.height && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height,
                             "Real landscape view must not be a rotated portrait screenshot.")
        assertActualTarget("landscape")
        if actualEmptyRecent {
            XCTAssertFalse(clear.isEnabled, "Rotation cannot enable an empty recent shelf's clear action.")
        }
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "arcade-pulse-library-clear-recent-real-44pt-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCUIDevice.shared.orientation = .portrait
    }

    /// The final privacy notice must remain readable in the native iPhone
    /// Library list, not disappear under the translucent bottom tab bar.
    /// This exercises real guest/session UI; it injects no saved games.
    @MainActor
    func testArcadePulseLibraryPrivacyNoticeCanScrollAboveTabs() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("iPhone tab bar overlap regression.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launch()
        let libraryTab = app.tabBars.buttons["Library"].firstMatch
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 15))
        libraryTab.tap()
        let library = app.descendants(matching: .any)["library.arcadePulse"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        let footer = app.descendants(matching: .any)["library.privacyFooter"].firstMatch
        XCTAssertTrue(footer.waitForExistence(timeout: 10),
                      "The Library must show truthful account/session privacy guidance.")
        let tabs = app.tabBars.firstMatch
        for _ in 0..<5 {
            if footer.isHittable && (!tabs.exists ||
               footer.frame.maxY <= tabs.frame.minY + 2) { break }
            app.swipeUp()
        }
        XCTAssertTrue(footer.isHittable,
                      "The privacy footer must be reachable by scrolling.")
        if tabs.exists {
            XCTAssertLessThanOrEqual(footer.frame.maxY, tabs.frame.minY + 2,
                                     "Privacy notice text must not hide beneath the bottom tabs.")
        }
        let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        evidence.name = "arcade-pulse-library-privacy-footer-iphone"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    /// P1 #439: an actual compact-landscape iPhone Library guest CTA must
    /// scroll entirely above the floating system tabs at maximum text size.
    /// The tester physically taps the real sign-in route, no mocked data.
    @MainActor
    func testArcadePulseLibraryCompactLandscapeSignInClearOfTabBar() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("Compact landscape floating tab regression is iPhone-only.")
        }

        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "--ui-test-library-entry",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
        let library = app.descendants(matching: .any)["library.arcadePulse"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15),
                      "Test must start inside the actual signed-out Library destination.")
        let signIn = app.buttons["library.signIn"].firstMatch
        // In an Accessibility5 List, the real sign-in cell is lazily laid
        // out below the oversized genuine hero: it is NOT present in the
        // initial portrait accessibility tree. Do not demand existence
        // before physically scrolling the actual CollectionView.

        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-library-a5-iphone-portrait-before-rotation"
        portrait.lifetime = .keepAlways
        add(portrait)

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let until = Date().addingTimeInterval(12)
        while window.frame.width <= window.frame.height && Date() < until {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height,
                             "A true native landscape frame is required for overlay evidence.")
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))
        // The exact same genuine guest CTA is now hosted in the top safe
        // area instead of the Lazy List at compact A5. Previous exact-head
        // CI proved a visual reorder alone still left its AX node absent.
        // Require the CTA immediately after native rotation, and keep the
        // subsequent real List gesture + one-action + Apple route assertions.
        XCTAssertTrue(signIn.waitForExistence(timeout: 8) && signIn.isHittable,
                      "Library must keep its genuine guest sign-in in native A5 landscape safe area.")
        XCTAssertEqual(app.buttons.matching(identifier: "library.signIn").count, 1,
                       "Only one real guest sign-in action may exist at landscape A5.")
        XCTAssertGreaterThanOrEqual(signIn.frame.width, 44)
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
        XCTAssertLessThanOrEqual(signIn.frame.maxY, tabs.frame.minY - 4,
                                 "Pinned guest route must remain wholly above native tab bar.")
        let prioritized = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        prioritized.name = "arcade-pulse-library-a5-guest-first-landscape-before-scroll"
        prioritized.lifetime = .keepAlways
        add(prioritized)

        // SwiftUI List is lazy: the genuine sign-in row can be absent from
        // the accessibility tree until scrolled on-screen. Original failed
        // screenshot 14283548914 showed the Accessibility5 hero occupying
        // the initial screen with Saved Games only just entering view.
        // Scroll physically, then require real row existence and full
        // geometry clearance; do not fabricate or bypass the CTA.
        // At Accessibility5 the Library's giant hero can occupy multiple
        // viewports. A root-app swipe can hit the floating tab bar instead of
        // the SwiftUI List. Target the genuine native scrolling container.
        let collection = app.collectionViews.firstMatch
        let table = app.tables.firstMatch
        let scrollingList = collection.exists ? collection : table
        XCTAssertTrue(scrollingList.exists,
                      "Actual Library must expose a native scrollable List container.")
        for _ in 0..<12 {
            if signIn.exists && signIn.isHittable &&
               signIn.frame.maxY <= tabs.frame.minY - 4 {
                break
            }
            scrollingList.swipeUp()
        }
        print("LIBRARY_A5_NATIVE_SCROLL frame=\(window.frame) list=\(scrollingList.frame) tabs=\(tabs.frame) sign_in_exists=\(signIn.exists)")
        let afterPhysicalScroll = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        afterPhysicalScroll.name = "arcade-pulse-library-a5-native-scroll-before-signin-assertion"
        afterPhysicalScroll.lifetime = .keepAlways
        add(afterPhysicalScroll)
        XCTAssertTrue(signIn.exists,
                      "Real Library sign-in must materialize after actual native scrolling.")
        XCTAssertEqual(app.buttons.matching(identifier: "library.signIn").count, 1,
                       "Guest Library must own exactly one real Profile sign-in action.")
        XCTAssertTrue(signIn.isHittable,
                      "Real Library sign-in must be reachable at Accessibility5 in landscape.")
        XCTAssertGreaterThanOrEqual(signIn.frame.width, 44)
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
        XCTAssertLessThanOrEqual(signIn.frame.maxY, tabs.frame.minY - 4,
                                 "The full sign-in control must clear native floating tabs.")

        let clear = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        clear.name = "arcade-pulse-library-a5-iphone-landscape-clear-of-tabs"
        clear.lifetime = .keepAlways
        add(clear)

        // A genuine native hit must reach Profile; visibility alone does
        // not prove the CTA is usable after rotation and scrolling.
        signIn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let apple = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(apple.waitForExistence(timeout: 10) && apple.isHittable,
                      "After a physical tap, actual Apple sign-in must be usable.")
        let arrived = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        arrived.name = "arcade-pulse-library-a5-iphone-landscape-profile-arrived"
        arrived.lifetime = .keepAlways
        add(arrived)
        XCUIDevice.shared.orientation = .portrait
    }

    /// Open the actual saved/recent Library stage in iPad portrait and landscape.
    /// No account, mock saved items or successful API response is injected.
    @MainActor
    func testArcadePulseLibraryIPadAdaptiveLayout() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("The expanded Library screenshot is iPad-only.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-library-entry")
        app.launch()
        let library = app.descendants(matching: .any)["library.arcadePulse"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15),
                      "iPad Library must render in the adaptive detail stage.")
        let signIn = app.buttons["library.signIn"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 10),
                      "A clean unauthenticated simulator must show the real saved-game sign-in route.")
        XCTAssertTrue(signIn.isHittable)
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
        let savedCaption = app.staticTexts["library.savedCount.status"].firstMatch
        XCTAssertTrue(savedCaption.waitForExistence(timeout: 8))
        XCTAssertEqual(savedCaption.label, "Sign in to see saved-game count")
        XCTAssertTrue(app.frame.intersects(savedCaption.frame),
                      "Actual iPad portrait saved-count status must be on screen.")
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-library-ipad-portrait"
        portrait.lifetime = .keepAlways
        add(portrait)

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let orientationDeadline = Date().addingTimeInterval(10)
        while window.frame.width <= window.frame.height && Date() < orientationDeadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height,
                             "Capture must follow a completed landscape rotation.")
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        XCTAssertTrue(signIn.isHittable,
                      "iPad landscape Library sign-in must not be hidden by the sidebar.")
        XCTAssertEqual(savedCaption.label, "Sign in to see saved-game count")
        XCTAssertTrue(app.frame.intersects(savedCaption.frame),
                      "Real iPad landscape saved-count status must remain visible.")
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "arcade-pulse-library-ipad-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)

        signIn.tap()
        XCTAssertTrue(app.navigationBars["Profile"].firstMatch.waitForExistence(timeout: 10),
                      "iPad Library sign-in must open the actual Profile destination.")
    }

    /// A comic stays one readable column on iPad, with Play in reach, in
    /// both orientations.
    @MainActor
    func testArcadePulseIPadComicPageInBothOrientations() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad only.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.tapReceived(app.openDiscover())
        let play = app.firstElement(prefix: "home.post.play.", type: .button)
        let panel = app.descendants(matching: .any)["comic.panel.1"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let window = app.windows.firstMatch
        for landscape in [false, true] {
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            let deadline = Date().addingTimeInterval(12)
            while (window.frame.width > window.frame.height) != landscape && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.2)
            }
            XCTAssertTrue(play.waitForExistence(timeout: 10) && play.isHittable)
            XCTAssertLessThanOrEqual(panel.frame.width, 620, "A comic must not stretch across the iPad.")
            Thread.sleep(forTimeInterval: 2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "arcade-pulse-ipad-comic-page-" + (landscape ? "landscape" : "portrait")
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Verify the actual social sheet on a live feed, not the design render.
    /// No synthetic comments or engagement counters are injected.
    @MainActor
    func testArcadePulseCommentsSheetAndSafeAreaComposer() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.tapReceived(app.openDiscover())
        let title = app.firstElement(prefix: "home.post.title.")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "A cover should open its comic.")
        let expectedPublishedTitle = title.label
        let expectedTitleIdentifier = title.identifier
        XCTAssertFalse(expectedPublishedTitle.isEmpty)
        let commentAction = app.firstElement(prefix: "home.post.comments.", type: .button)
        app.scrollDiscover(to: commentAction)
        let beforeTap = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        beforeTap.name = "arcade-pulse-comments-genuine-before-tap"
        beforeTap.lifetime = .keepAlways
        add(beforeTap)
        commentAction.tap()
        let realHeader = app.descendants(matching: .any)[
            "comments.sheet.gameHeader"
        ].firstMatch
        let headerMounted = realHeader.waitForExistence(timeout: 10)
        let headerEvidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        headerEvidence.name = headerMounted
            ? "arcade-pulse-comments-genuine-header-before-keyboard"
            : "arcade-pulse-comments-genuine-header-missing"
        headerEvidence.lifetime = .keepAlways
        add(headerEvidence)
        XCTAssertTrue(headerMounted,
                      "Actual published game's native Comments header must mount after the real tap.")
        XCTAssertTrue(realHeader.label.contains(expectedPublishedTitle),
                      "Native header must announce the unchanged backend game title.")
        // An axis:.vertical SwiftUI TextField can surface as a UITextView
        // rather than the generic accessibility wrapper carrying the SwiftUI
        // identifier. Require an actual *editable* native field, not an
        // adjacent placeholder StaticText or screenshot-only decoration.
        let identifiedComposer = app.descendants(matching: .any)["comments.composer"].firstMatch
        let editView = app.textViews.firstMatch
        let editField = app.textFields.firstMatch
        let composer: XCUIElement
        if identifiedComposer.waitForExistence(timeout: 3) &&
           (identifiedComposer.elementType == .textView ||
            identifiedComposer.elementType == .textField) {
            composer = identifiedComposer
        } else if editView.waitForExistence(timeout: 5) {
            composer = editView
        } else {
            composer = editField
        }
        let send = app.buttons["comments.send"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10),
                      "Arcade Pulse comments must expose a real editable native text view or text field, not just a caption.")
        XCTAssertTrue(composer.elementType == .textView || composer.elementType == .textField,
                      "The composer must be an editable element for VoiceOver and XCTest.")
        XCTAssertTrue(composer.isHittable,
                      "Comment composer must remain reachable above the safe-area inset.")
        XCTAssertLessThanOrEqual(realHeader.frame.maxY, composer.frame.minY,
                                 "Native expanded header must not cover the editable composer.")
        // Combined header AX bounds may include system navigation chrome.
        // Preserve the strict physical Done tap and real feed return below.
        let unavailable = app.descendants(matching: .any)["comments.send.unavailable"].firstMatch
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5),
                      "Empty comments must show an explicitly unavailable Send affordance.")
        XCTAssertFalse(send.exists,
                       "No actionable Send button may exist before the user enters a comment.")
        composer.tap()
        composer.typeText("Nice game")
        XCTAssertTrue(send.waitForExistence(timeout: 5) && send.isEnabled,
                      "Typing non-empty text must expose a real enabled Send button without submitting.")
        // An actual native Send key must be visible for the text editor.
        // Do NOT tap it: this smoke uses the genuine public game service.
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8),
                      "The real comment draft must raise an actual native keyboard.")
        let sendKey = keyboard.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "send")
        ).firstMatch
        XCTAssertTrue(sendKey.waitForExistence(timeout: 5),
                      "The actual keyboard must offer Send for the composer.")
        let keyboardEvidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        keyboardEvidence.name = "arcade-pulse-comments-native-keyboard-send"
        keyboardEvidence.lifetime = .keepAlways
        add(keyboardEvidence)
        // Do not submit this smoke-test draft to the real public comment API.
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "arcade-pulse-comments-sheet"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.exists && done.isHittable)
        done.tap()
        let returnedTitle = app.descendants(matching: .any)[expectedTitleIdentifier].firstMatch
        XCTAssertTrue(returnedTitle.waitForExistence(timeout: 10),
                      "Closing comments must return to the same comic.")
        XCTAssertEqual(returnedTitle.label, expectedPublishedTitle)
    }

    /// The Studio must not pretend to show private drafts or generated
    /// analytics when no authenticated session or backend evidence exists.
    @MainActor
    func testArcadePulseStudioSignedOutState() throws {
        XCUIDevice.shared.orientation = .portrait
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Creator Studio is a native iPad sidebar destination.")
        }
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments.append("--ui-test-studio")
        app.launch()
        let root = app.descendants(matching: .any)["studio.arcadePulse.root"].firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Sign in to see your projects"].firstMatch.exists,
                      "Signed-out Studio must explain that private drafts require sign-in.")
        XCTAssertFalse(app.buttons["game.play"].firstMatch.exists,
                       "Without an authenticated owner there can be no playable project card.")
        // Signed-out Studio must never show a previous account's retained
        // refresh state, status count, or stale private project cards.
        XCTAssertFalse(app.descendants(matching: .any)["studio.projects.staleWarning"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["studio.projects.refreshingPrior"].firstMatch.exists)
        XCTAssertFalse(app.buttons["studio.projects.retryPrior"].firstMatch.exists)
        let openProfile = app.buttons["studio.openProfile"].firstMatch
        XCTAssertTrue(openProfile.waitForExistence(timeout: 5) && openProfile.isHittable,
                      "The signed-out Studio must offer a reachable route to real Apple sign-in.")
        XCTAssertGreaterThanOrEqual(openProfile.frame.height, 44,
                                    "The Studio sign-in CTA must meet the minimum touch target.")
        XCTAssertTrue(app.frame.intersects(openProfile.frame),
                      "Studio sign-in must be visible in the actual iPad viewport.")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "arcade-pulse-ipad-creator-studio-signed-out-portrait"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        // A regular-width iPad also needs a usable Studio in landscape.
        // Capture the actual simulator screen rather than rotating a portrait
        // attachment after the fact; the image exporter retains orientation.
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(openProfile.waitForExistence(timeout: 10) && openProfile.isHittable,
                      "Studio sign-in must remain visible after iPad rotation.")
        XCTAssertGreaterThanOrEqual(openProfile.frame.height, 44,
                                    "Landscape Studio sign-in must remain a 44pt target.")
        // The regular-width workspace should make honest use of iPad space,
        // without inventing project cards, analytics or fake thumbnails.
        let guide = app.descendants(matching: .any)["studio.signedOutGuide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 10),
                      "Regular-width signed-out Studio should explain real capabilities.")
        XCTAssertTrue(app.frame.intersects(guide.frame),
                      "The Studio guide should be visible within the landscape viewport.")
        XCTAssertFalse(openProfile.frame.intersects(guide.frame),
                       "The Studio guidance must not obscure the real sign-in CTA.")
        XCTAssertFalse(app.buttons["game.play"].firstMatch.exists,
                       "No private or publicly playable project may be synthesized.")
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "arcade-pulse-ipad-creator-studio-signed-out-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(openProfile.waitForExistence(timeout: 10) && openProfile.isHittable)
        openProfile.tap()
        let realSignIn = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(realSignIn.waitForExistence(timeout: 10) && realSignIn.isHittable,
                      "Studio must navigate to the actual visible Profile sign-in, not stale Studio.")
        XCTAssertGreaterThanOrEqual(realSignIn.frame.height, 44)
        XCTAssertFalse(app.buttons["studio.openProfile"].firstMatch.isHittable,
                       "An old hidden Studio CTA must not own the destination after navigation.")
        let arrived = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        arrived.name = "arcade-pulse-ipad-after-studio-to-profile"
        arrived.lifetime = .keepAlways
        add(arrived)
    }

    /// P1 #425: old 250pt sidebar at Accessibility5 broke real destination
    /// names *inside words* despite green route smoke. Inspect the untouched
    /// full-screen native frame; do not accept the XCUI label string alone.
    @MainActor
    func testArcadePulseIPadAccessibilityFiveSidebarHasRoomForWholeWords() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Expanded sidebar sizing is iPad-only.")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "--ui-test-sidebar-open", "--ui-test-library-entry",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
        let window = app.windows.firstMatch
        let landscapeDeadline = Date().addingTimeInterval(15)
        while window.frame.width <= window.frame.height &&
              Date() < landscapeDeadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height)

        for (section, name) in [
            ("discover", "Discover"), ("create", "Create"),
            ("studio", "Studio"), ("library", "Library"),
            ("profile", "Profile")
        ] {
            let destination = app.buttons["nav.sidebar.\(section)"].firstMatch
            XCTAssertTrue(destination.waitForExistence(timeout: 10),
                          "The actual \(name) sidebar action must exist at Accessibility5.")
            XCTAssertTrue(destination.label.contains(name),
                          "Never substitute an abbreviated or fake destination title.")
            XCTAssertGreaterThanOrEqual(destination.frame.height, 44)
            XCTAssertGreaterThanOrEqual(destination.frame.width, 260,
                          "The actual Accessibility5 sidebar row must not be squeezed into a narrow broken-word column.")
        }
        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "arcade-pulse-ipad-sidebar-a5-full-words-landscape"
        before.lifetime = .keepAlways
        add(before)

        let profile = app.buttons["nav.sidebar.profile"].firstMatch
        XCTAssertTrue(profile.isHittable, "Profile must be reachable without cutting off its row.")
        profile.tap()
        let signIn = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 12) && signIn.isHittable,
                      "Native sidebar must route to the real Profile Apple sign-in.")
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = "arcade-pulse-ipad-sidebar-a5-real-profile-landscape"
        after.lifetime = .keepAlways
        add(after)

        XCUIDevice.shared.orientation = .portrait
        let portraitDeadline = Date().addingTimeInterval(15)
        while window.frame.width >= window.frame.height &&
              Date() < portraitDeadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.height, window.frame.width)
        XCTAssertTrue(signIn.waitForExistence(timeout: 12) && signIn.isHittable)
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-ipad-sidebar-a5-real-profile-portrait"
        portrait.lifetime = .keepAlways
        add(portrait)
    }

    /// Independent source iPad accessibility gate (#336); screenshot pixels
    /// and button routing are real native UI, no mock backend game/creator.
    @MainActor
    func testArcadePulseIPadSidebarXXLDestinationsAndProfileRoute() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("The adaptive sidebar is only presented on regular-width iPad.")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "--ui-test-sidebar-open", "--ui-test-library-entry",
            "-UIPreferredContentSizeCategoryName",
            // Accessibility5 (not Accessibility1): verify the maximum native text size.
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
        let library = app.buttons["nav.sidebar.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15),
                      "The real Library must be available at accessibility text size.")
        XCTAssertTrue(library.label.contains("Library"))
        XCTAssertGreaterThanOrEqual(library.frame.height, 44)
        // Assert every genuine section destination exists at accessibility
        // text sizes; do not infer route quality from a decorative sidebar.
        for name in ["Discover", "Create", "Studio", "Library", "Profile"] {
            let destination = app.buttons["nav.sidebar.\(name.lowercased())"].firstMatch
            XCTAssertTrue(destination.waitForExistence(timeout: 10),
                          "All five real destinations must exist in the iPad sidebar.")
            XCTAssertTrue(destination.label.contains(name),
                          "Sidebar VoiceOver name must preserve the full destination.")
            XCTAssertGreaterThanOrEqual(destination.frame.height, 44)
            XCTAssertGreaterThanOrEqual(destination.frame.width, 44,
                                       "Every sidebar control must retain a reachable 44pt width.")
        }
        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "arcade-pulse-ipad-sidebar-xxl-landscape-before-profile"
        before.lifetime = .keepAlways
        add(before)

        let profile = app.buttons["nav.sidebar.profile"].firstMatch
        XCTAssertTrue(profile.exists && profile.isHittable)
        XCTAssertTrue(profile.label.contains("Profile"))
        XCTAssertGreaterThanOrEqual(profile.frame.height, 44)
        func captureRoute(_ stage: String) {
            let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screen.name = "arcade-pulse-ipad-sidebar-xxl-route-\(stage)"
            screen.lifetime = .keepAlways
            add(screen)
            let selected = "library_exists=\(library.exists) library_selected=\(library.exists && library.isSelected) profile_exists=\(profile.exists) profile_selected=\(profile.exists && profile.isSelected)"
            let evidence = XCTAttachment(string: selected)
            evidence.name = "arcade-pulse-ipad-sidebar-xxl-selection-\(stage)"
            evidence.lifetime = .keepAlways
            add(evidence)
        }
        captureRoute("before-tap")
        profile.tap()
        captureRoute("after-tap")
        let signIn = app.buttons["Sign in with Apple"].firstMatch
        let profileArrived = signIn.waitForExistence(timeout: 15) && signIn.isHittable
        captureRoute(profileArrived ? "profile-arrived" : "profile-not-hittable")
        XCTAssertTrue(profileArrived,
                      "Sidebar Profile must expose a hittable real Apple authentication action.")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 64, "Accessibility5 real Apple target requires 64pt.")
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = "arcade-pulse-ipad-sidebar-xxl-landscape-after-profile"
        after.lifetime = .keepAlways
        add(after)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(signIn.waitForExistence(timeout: 15) && signIn.isHittable,
                      "Rotation must retain a hittable real Profile sign-in action.")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 64, "Accessibility5 real Apple target requires 64pt.")
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-ipad-sidebar-xxl-portrait-profile"
        portrait.lifetime = .keepAlways
        add(portrait)
    }

    /// Real maximum Dynamic Type Profile layout regression: no mid-word
    /// Session break and no Account explanation hidden by the floating tab bar.
    /// No Apple authentication or fabricated session is performed.
    @MainActor
    func testArcadePulseIPhoneProfileSessionReadabilityAtAccessibility5() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("Compact iPhone Profile layout only.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
        let profile = app.tabBars.buttons["Profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15) && profile.isHittable)
        profile.tap()

        let session = app.descendants(matching: .any)["profile.account.session-row"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 15),
                      "Actual Account status must be accessible at Accessibility5.")
        XCTAssertTrue(session.label.contains("Session"),
                      "Do not split the full Session word across constrained HStack columns.")
        XCTAssertTrue(session.label.contains("Not connected") ||
                      session.label.contains("Connected"),
                      "Keep the truthful native backend identity state readable.")
        XCTAssertFalse(session.label.contains("Ses-"),
                       "Actual Accessibility5 status label may not break mid-word.")

        let apple = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(apple.exists && apple.isHittable,
                      "Preserve the genuine Apple authentication action.")
        XCTAssertGreaterThanOrEqual(apple.frame.height, 64)
        let original = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        original.name = "arcade-pulse-iphone-profile-a5-full-session-portrait"
        original.lifetime = .keepAlways
        add(original)

        let explanation = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@",
                        "Sign in with Apple to publish")).firstMatch
        XCTAssertTrue(explanation.exists, "Privacy explanation cannot be dropped.")
        let scroller = app.collectionViews.firstMatch.exists
            ? app.collectionViews.firstMatch : app.tables.firstMatch
        let tabs = app.tabBars.firstMatch
        for _ in 0..<8 where explanation.exists &&
                (!explanation.isHittable || explanation.frame.midY >= tabs.frame.minY) {
            XCTAssertTrue(scroller.exists, "Scroll the real Profile list, not the app root.")
            scroller.swipeUp()
        }
        XCTAssertTrue(explanation.isHittable,
                      "Account explanation must be physically reachable after scrolling.")
        XCTAssertLessThan(explanation.frame.midY, tabs.frame.minY,
                          "Reachable privacy copy must not sit behind the floating tab bar.")
        let scrolled = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        scrolled.name = "arcade-pulse-iphone-profile-a5-explanation-above-tabs"
        scrolled.lifetime = .keepAlways
        add(scrolled)

        // The compact landscape viewport is much shorter than portrait.
        // Move the real Profile List, never the app root or floating tabs.
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(12)
        while window.frame.width <= window.frame.height && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height,
                             "Original landscape Profile screenshots need a truly wide app window.")
        XCTAssertTrue(scroller.exists)
        for _ in 0..<10 where !session.exists || !session.isHittable {
            scroller.swipeDown()
        }
        XCTAssertTrue(session.exists && session.label.contains("Session"))
        XCTAssertFalse(session.label.contains("Ses-"))
        for _ in 0..<10 where apple.exists && !apple.isHittable {
            scroller.swipeUp()
        }
        XCTAssertTrue(apple.exists && apple.isHittable,
                      "Genuine Apple sign-in must stay reachable in compact landscape.")
        XCTAssertGreaterThanOrEqual(apple.frame.height, 64)
        let wide = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        wide.name = "arcade-pulse-iphone-profile-a5-full-session-landscape"
        wide.lifetime = .keepAlways
        add(wide)
        XCUIDevice.shared.orientation = .portrait
    }

    /// Native Accessibility5 Apple sign-in geometry on compact iPhone.
    /// No actual authentication is performed or simulated.
    @MainActor
    func testArcadePulseIPhoneAppleSignInDynamicTypeTarget() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("iPhone tab bar and compact landscape regression.")
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
        let profile = app.tabBars.buttons["Profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15) && profile.isHittable)
        profile.tap()
        let signIn = app.buttons["Sign in with Apple"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 15) && signIn.isHittable)
        XCTAssertGreaterThanOrEqual(signIn.frame.width, 44)
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 64)
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portrait.name = "arcade-pulse-iphone-profile-a5-real-apple-portrait"
        portrait.lifetime = .keepAlways
        add(portrait)

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(10)
        while window.frame.width <= window.frame.height && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(window.frame.width, window.frame.height)
        let scroller = app.collectionViews.firstMatch.exists
            ? app.collectionViews.firstMatch : app.tables.firstMatch
        for _ in 0..<8 where signIn.exists && !signIn.isHittable {
            XCTAssertTrue(scroller.exists, "Real Profile List must own scroll")
            scroller.swipeUp()
        }
        let original = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        original.name = "arcade-pulse-iphone-profile-a5-real-apple-landscape"
        original.lifetime = .keepAlways
        add(original)
        XCTAssertTrue(signIn.exists && signIn.isHittable,
                      "Real Apple sign-in remains reachable at Accessibility5 landscape.")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 64)
        XCUIDevice.shared.orientation = .portrait
    }

    /// In accessibility text sizes the multi-column explainer is intentionally
    /// hidden, keeping the single owner sign-in route legible and reachable.
    @MainActor
    func testArcadePulseStudioSignedOutAccessibilityTextSize() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Creator Studio is an iPad-only sidebar destination.")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.hephaestus()
        self.app = app
        app.launchArguments += [
            "--ui-test-studio",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityM"
        ]
        app.launch()
        let studio = app.descendants(matching: .any)["studio.arcadePulse.root"].firstMatch
        XCTAssertTrue(studio.waitForExistence(timeout: 15))
        let signIn = app.buttons["studio.openProfile"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 10) && signIn.isHittable,
                      "Large text must keep the real Profile sign-in reachable.")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
        XCTAssertFalse(app.descendants(matching: .any)["studio.signedOutGuide"].firstMatch.exists,
                       "Accessibility text sizes must prioritize the compact single-column sign-in.")
        XCTAssertFalse(app.buttons["game.play"].firstMatch.exists,
                       "Accessible signed-out UI must not imply private games exist.")
        let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        evidence.name = "arcade-pulse-ipad-studio-accessibility-large-text-landscape"
        evidence.lifetime = .keepAlways
        add(evidence)
        XCUIDevice.shared.orientation = .portrait
    }

    /// The feed in both orientations, one game a row, before and after a scroll, from the
    /// whole screen (`feed-full-screen-`) and from the app's window.
    @MainActor
    func testDiscoverShowsOneGameARowInBothOrientations() throws {
        for name in ["portrait", "landscape"] {
            let app = XCUIApplication.hephaestus()
            self.app = app
            let landscape = name == "landscape"
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            app.openDiscover()
            let window = app.windows.firstMatch
            let deadline = Date().addingTimeInterval(12)
            while (window.frame.width > window.frame.height) != landscape && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.2)
            }
            XCTAssertEqual(window.frame.width > window.frame.height, landscape,
                           "The simulator should really be in \(name).")
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertTrue(app.tabBars.buttons["Discover"].firstMatch.isSelected, "Discover should be the first tab.")
                XCTAssertFalse(app.tabBars.buttons["Home"].firstMatch.exists, "Home is called Discover now.")
            }
            let covers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "home.cover."))
            let widest = min(window.frame.width, 560)
            XCTAssertGreaterThan(covers.element(boundBy: 0).frame.width, widest * 0.9,
                                 "A game should have the row to itself.")
            let frames = covers.allElementsBoundByIndex.map(\.frame).sorted { $0.minY < $1.minY }
            for (upper, lower) in zip(frames, frames.dropFirst()) {
                XCTAssertGreaterThan(lower.minY, upper.maxY, "Games should stand one under the other.")
            }
            // Let the covers' pictures arrive.
            Thread.sleep(forTimeInterval: 4)
            capture("before", name, app)
            let title = app.descendants(matching: .any)["home.title"].firstMatch
            let top = title.frame.minY
            app.swipeUp(velocity: .slow)
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(!title.exists || title.frame.minY < top - 20, "The feed should scroll.")
            Thread.sleep(forTimeInterval: 2)
            capture("after", name, app)
            if !landscape {
                let spread = try XCTUnwrap(Self.colorSpreadBesideTheClock())
                XCTAssertLessThan(spread, 12, "The scrolled feed should stay clear of the status bar.")
            }
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// How much the color changes along the status bar, over a cover's place
    /// but beside the clock and the battery: next to nothing on plain ground.
    @MainActor
    private static func colorSpreadBesideTheClock() -> Int? {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        guard let screen = XCUIScreen.main.screenshot().image.cgImage else { return nil }
        let (width, height) = (CGFloat(screen.width), CGFloat(screen.height))
        let strip = isPad
            ? CGRect(x: width * 0.32, y: 2, width: width * 0.12, height: height * 0.01)
            : CGRect(x: width * 0.05, y: height * 0.005, width: width * 0.05, height: height * 0.055)
        guard let part = screen.cropping(to: strip) else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return (0..<3).map { channel in
            let values = stride(from: channel, to: pixels.count, by: 4).map { Int(pixels[$0]) }
            return (values.max() ?? 0) - (values.min() ?? 0)
        }.max()
    }

    @MainActor
    private func capture(_ moment: String, _ orientation: String, _ app: XCUIApplication) {
        for (kind, shot) in [("feed-full-screen", XCUIScreen.main.screenshot()),
                             ("feed-ui-evaluator", app.screenshot())] {
            let kept = XCTAttachment(screenshot: shot)
            kept.name = "\(kind)-\(moment)-swipe-\(orientation)"
            kept.lifetime = .keepAlways
            add(kept)
        }
    }

}
