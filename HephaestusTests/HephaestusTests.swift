import AVFoundation
import Foundation
import SwiftUI
import WebKit
import Testing
@testable import Hephaestus

// The Game IR runtime test suite retired with the native Swift
// interpreter (removed 2026-10-20 in the single-runtime consolidation).
// Runtime conformance now lives with the PixiJS + Rapier runtime in the
// backend repository, which interprets the same Game IR packages.
// App-level tests will regrow around the WebView player and the
// creation flow.
struct HephaestusTests {
    @Test func arcadePulseCreatorDiscoveryErrorsNeverLeakNetworkSecrets() {
        let privateError = NSError(
            domain: "https://internal.creator.local/api/owners",
            code: 503,
            userInfo: [NSLocalizedDescriptionKey:
                "https://internal.creator.local?token=ownerSecret bearer hiddenAccount"]
        )
        let initial = CreatorDiscoveryErrorPresentation.message(
            for: privateError, isPagination: false)
        #expect(initial.hasPrefix("Couldn't load creators."))
        #expect(initial.localizedCaseInsensitiveContains("try again"))
        for secret in ["internal.creator.local", "ownerSecret", "hiddenAccount", "bearer", "503"] {
            #expect(!initial.contains(secret))
        }
        let page = CreatorDiscoveryErrorPresentation.message(
            for: privateError, isPagination: true)
        #expect(page.hasPrefix("Couldn't load more creators."))
        #expect(!page.contains("internal.creator.local"))
        let offline = CreatorDiscoveryErrorPresentation.message(
            for: URLError(.notConnectedToInternet), isPagination: false)
        #expect(offline.localizedCaseInsensitiveContains("offline"))
        let tls = CreatorDiscoveryErrorPresentation.message(
            for: URLError(.secureConnectionFailed), isPagination: false)
        #expect(tls.contains("secure connection"))
        #expect(!tls.localizedCaseInsensitiveContains("certificate"))
        let slow = CreatorDiscoveryErrorPresentation.message(
            for: URLError(.timedOut), isPagination: true)
        #expect(slow.contains("taking too long"))
        let limited = CreatorDiscoveryErrorPresentation.message(
            for: APIError.badStatus(429), isPagination: false)
        #expect(limited.contains("Too many requests"))
        let expired = CreatorDiscoveryErrorPresentation.message(
            for: APIError.badStatus(401), isPagination: false)
        #expect(expired.contains("Profile"))
    }


    @Test func arcadePulseLibrarySavedCountNeverInventsZeroBeforeConfirmedGet() {
        // Current-user/current-credential and successful GET are required:
        // an empty fail-closed array must not be announced as zero saves.
        func count(_ value: Int, _ signedIn: Bool, _ loading: Bool,
                   _ failed: Bool, _ current: Bool) -> Int? {
            LibrarySavedCountPolicy.confirmedCount(
                visibleCount: value, isSignedIn: signedIn,
                isLoading: loading, hasError: failed, currentSessionData: current
            )
        }
        #expect(count(0, true, false, false, true) == 0)
        #expect(count(4, true, false, false, true) == 4)
        #expect(count(0, true, true, false, true) == nil)
        #expect(count(0, true, false, true, true) == nil)
        #expect(count(0, false, false, false, false) == nil)
        #expect(count(0, true, false, false, false) == nil)
        #expect(count(9, true, true, true, false) == nil)
    }

    @Test func arcadePulseCreatorCardsPreferReadableLayoutAtLargeText() {
        // Policy-only coverage; live real-creator pixel validation is
        // independently required under Epic #172 / #258 / #266.
        func stacked(_ pad: Bool, _ regular: Bool, _ large: Bool, _ accessible: Bool) -> Bool {
            CreatorGameRowLayout.prefersStacked(
                isIPad: pad, isRegularWidth: regular,
                isEnlargedText: large, isAccessibilityText: accessible
            )
        }
        #expect(!stacked(false, false, false, false))
        #expect(stacked(false, false, true, false))
        // iPhone can report regular size class in landscape.
        #expect(stacked(false, true, true, false))
        #expect(stacked(true, false, true, false))
        #expect(!stacked(true, true, true, false))
        #expect(stacked(true, true, true, true))
        #expect(stacked(true, false, false, true))
        #expect(ArcadePulseTheme.minimumTarget >= 44)
    }

    @Test func arcadePulseCreatorIdentityKeepsLongNamesReadableAtLargeText() {
        // This is a pure layout policy test, not screenshot evidence that
        // actual creator / Follow / Play controls fit on a narrow device.
        #expect(ArcadePulseCreatorIdentity.visibleNameLineLimit(for: .large) == 1)
        #expect(ArcadePulseCreatorIdentity.visibleNameLineLimit(for: .xxxLarge) == 1)
        #expect(ArcadePulseCreatorIdentity.visibleNameLineLimit(for: .accessibility1) == 2)
        #expect(ArcadePulseCreatorIdentity.visibleNameLineLimit(for: .accessibility5) == 2)
        #expect(ArcadePulseCreatorIdentity.avatarDimension(for: .large) == 26)
        #expect(ArcadePulseCreatorIdentity.avatarDimension(for: .accessibility3) == 32)
        #expect(ArcadePulseTheme.minimumTarget >= 44)
    }

    @Test func arcadePulseActionGlyphHonorsLargeTextWithoutShrinkingCaptions() {
        // Ordinary compact rails retain the visual caption, but at a large
        // size the 48pt icon-only target avoids clipped words or a blocked
        // Play CTA. Buttons, menus, and ShareLink keep full VoiceOver labels.
        #expect(ArcadePulseActionGlyph.showsCaption("Like", for: .large))
        #expect(ArcadePulseActionGlyph.showsCaption("More", for: .xLarge))
        #expect(!ArcadePulseActionGlyph.showsCaption("Comment", for: .xxLarge))
        #expect(!ArcadePulseActionGlyph.showsCaption("Share", for: .xxxLarge))
        #expect(!ArcadePulseActionGlyph.showsCaption("Save", for: .accessibility3))
        #expect(!ArcadePulseActionGlyph.showsCaption(nil, for: .large))
        #expect(!ArcadePulseActionGlyph.showsCaption("", for: .large))
        #expect(!ArcadePulseActionGlyph.usesAccessibleMenu(for: .large))
        #expect(!ArcadePulseActionGlyph.usesAccessibleMenu(for: .xLarge))
        #expect(ArcadePulseActionGlyph.usesAccessibleMenu(for: .xxLarge))
        #expect(ArcadePulseActionGlyph.usesAccessibleMenu(for: .xxxLarge))
        #expect(ArcadePulseActionGlyph.usesAccessibleMenu(for: .accessibility1))
        #expect(ArcadePulseActionGlyph.usesAccessibleMenu(for: .accessibility5))
    }

    @Test func arcadePulseSocialActionErrorCopyDoesNotExposeRawBackendFailures() {
        let anonymous = FeedSocialErrorPresentation.message(
            action: "Saving this game", error: APIError.badStatus(401), signedIn: false)
        #expect(anonymous.contains("Sign in from Profile"))
        #expect(!anonymous.localizedCaseInsensitiveContains("HTTP"))

        let expired = FeedSocialErrorPresentation.message(
            action: "Liking this game", error: APIError.badStatus(401), signedIn: true)
        #expect(expired.contains("session has expired"))

        let forbidden = FeedSocialErrorPresentation.message(
            action: "Following this creator", error: APIError.badStatus(403), signedIn: true)
        #expect(forbidden.contains("isn't allowed"))
        #expect(!forbidden.contains("403"))

        let uncertain = FeedSocialErrorPresentation.message(
            action: "Saving this game",
            error: URLError(.networkConnectionLost), signedIn: true)
        #expect(uncertain.contains("couldn't be confirmed"))
        #expect(uncertain.contains("displayed status has not changed"))
        #expect(!uncertain.localizedCaseInsensitiveContains("URL"))
    }

    @Test func arcadePulseSocialMutationLeasesRejectDoubleTapAndStaleAccountCompletion() throws {
        var gate = FeedSocialMutationGate()
        // Swift Testing macros internally capture the expression's receiver
        // as an immutable value. Evaluate mutating actions beforehand, then
        // assert against their immutable results (Xcode 26 compiler fix).
        let invalid = gate.begin(.like, id: "")
        #expect(invalid == nil)
        let maybeFirst = gate.begin(.save, id: "public-game")
        let first = try #require(maybeFirst)
        let repeatedSave = gate.begin(.save, id: "public-game")
        #expect(repeatedSave == nil)
        let maybeLike = gate.begin(.like, id: "public-game")
        let like = try #require(maybeLike)
        let maybeFollow = gate.begin(.follow, id: "creator-a")
        let follow = try #require(maybeFollow)
        #expect(gate.pending.count == 3)
        gate.finish(.like, id: "public-game", lease: like)
        #expect(gate.pending.count == 2)
        gate.finish(.save, id: "public-game", lease: UUID())
        let staleSave = gate.begin(.save, id: "public-game")
        #expect(staleSave == nil)
        gate.finish(.save, id: "public-game", lease: first)
        let resumedSave = gate.begin(.save, id: "public-game")
        #expect(resumedSave != nil)

        // Logout invalidates earlier account leases; stale completions must
        // not release the next viewer's pending request for the same creator.
        gate.revokeAll()
        #expect(gate.pending.isEmpty)
        let maybeSecond = gate.begin(.follow, id: "creator-a")
        let second = try #require(maybeSecond)
        gate.finish(.follow, id: "creator-a", lease: follow)
        let staleFollow = gate.begin(.follow, id: "creator-a")
        #expect(staleFollow == nil)
        gate.finish(.follow, id: "creator-a", lease: second)
        let resumedFollow = gate.begin(.follow, id: "creator-a")
        #expect(resumedFollow != nil)
    }

    @Test func arcadePulseCommentFailureMessagesDoNotLeakRawTransportData() {
        #expect(!CommentsErrorPresentation.showsConfirmedCount(
            isLoading: true, loadFailed: false))
        #expect(!CommentsErrorPresentation.showsConfirmedCount(
            isLoading: false, loadFailed: true))
        #expect(CommentsErrorPresentation.showsConfirmedCount(
            isLoading: false, loadFailed: false))
        let raw = NSError(domain: "private-backend", code: 42, userInfo: [
            NSLocalizedDescriptionKey: "Bearer owner@example.test https://private.invalid/v1/comments"
        ])
        for action in [CommentsErrorPresentation.Action.load, .post, .delete] {
            let shown = CommentsErrorPresentation.message(
                for: raw, action: action, signedIn: true)
            #expect(!shown.contains("owner@example.test"))
            #expect(!shown.contains("private.invalid"))
            #expect(!shown.contains("Bearer"))
        }
        #expect(CommentsErrorPresentation.message(
            for: URLError(.notConnectedToInternet),
            action: .load, signedIn: false).contains("offline"))
        #expect(CommentsErrorPresentation.message(
            for: URLError(.secureConnectionFailed),
            action: .load, signedIn: false).contains("secure connection"))
        #expect(CommentsErrorPresentation.message(
            for: raw, action: .post, signedIn: false).contains("Sign in"))
        #expect(CommentsErrorPresentation.message(
            for: APIError.badStatus(401),
            action: .post, signedIn: true).contains("expired"))
        #expect(CommentsErrorPresentation.message(
            for: APIError.badStatus(403),
            action: .delete, signedIn: true).contains("isn't allowed"))
        #expect(CommentsErrorPresentation.message(
            for: APIError.badStatus(429),
            action: .load, signedIn: true).contains("Too many"))
    }

    @Test func arcadePulseOldCommentGetCannotClearUnconfirmedDelete() {
        func permits(_ readMutation: Int, _ currentMutation: Int,
                     _ duringDelete: Bool, _ readGeneration: Int,
                     _ currentGeneration: Int, _ sameViewer: Bool) -> Bool {
            CommentsDeleteReadPolicy.mayApply(
                readViewer: 3, currentViewer: sameViewer ? 3 : 4,
                readMutation: readMutation, currentMutation: currentMutation,
                startedDuringDeletion: duringDelete,
                readGeneration: readGeneration, currentGeneration: currentGeneration
            )
        }
        #expect(!permits(7, 8, false, 2, 2, true))
        #expect(!permits(8, 8, true, 2, 2, true))
        #expect(!permits(8, 8, false, 1, 2, true))
        #expect(!permits(8, 8, false, 2, 2, false))
        // Only a fresh GET initiated after the destructive write completes
        // can unlock retry of an uncertain deletion.
        #expect(permits(8, 8, false, 2, 2, true))
    }

    @Test func arcadePulseUnconfirmedCommentWritesNeverClaimSuccessOrCertainFailure() {
        let privateError = NSError(
            domain: "https://private.comments.local",
            code: 503,
            userInfo: [NSLocalizedDescriptionKey:
                "Bearer privateCommentToken https://private.comments.local/v1/delete"]
        )
        for action in [CommentsErrorPresentation.Action.post, .delete] {
            for error in [privateError as Error, URLError(.timedOut) as Error,
                          URLError(.networkConnectionLost) as Error] {
                let copy = CommentsErrorPresentation.message(
                    for: error, action: action, signedIn: true)
                #expect(copy.localizedCaseInsensitiveContains("unconfirmed") ||
                        copy.contains("Couldn't confirm"))
                #expect(!copy.contains("privateCommentToken"))
                #expect(!copy.contains("private.comments.local"))
                #expect(!copy.contains("comment sent"))
                #expect(!copy.contains("comment deleted"))
            }
        }
        #expect(CommentsErrorPresentation.message(
            for: privateError, action: .post, signedIn: true).contains("draft"))
        #expect(CommentsErrorPresentation.message(
            for: privateError, action: .delete, signedIn: true).contains("Refresh comments"))
        #expect(CommentsErrorPresentation.message(
            for: URLError(.timedOut), action: .load, signedIn: true)
            .contains("Loading comments"))
        #expect(CommentsErrorPresentation.message(
            for: APIError.badStatus(401), action: .post, signedIn: true)
            .contains("expired"))
        #expect(CommentsErrorPresentation.message(
            for: APIError.badStatus(403), action: .delete, signedIn: true)
            .contains("isn't allowed"))
    }

    @Test func arcadePulseStudioErrorsNeverShowPrivateServerDetails() {
        let raw = NSError(domain: "https://private.invalid", code: 42, userInfo: [
            NSLocalizedDescriptionKey: "Bearer alice@example.test https://private.invalid/v1/projects"
        ])
        let failures: [Error] = [
            raw,
            URLError(.cannotConnectToHost),
            APIError.badStatus(500),
            APIError.badStatus(404)
        ]
        for error in failures {
            let shown = CreatorStudioErrorPresentation.message(for: error)
            #expect(!shown.contains("alice@example.test"))
            #expect(!shown.contains("private.invalid"))
            #expect(!shown.contains("Bearer"))
            #expect(!shown.contains("500"))
        }
        #expect(CreatorStudioErrorPresentation.mustRevokeVisibleProjects(
            for: APIError.badStatus(401)))
        #expect(CreatorStudioErrorPresentation.mustRevokeVisibleProjects(
            for: APIError.badStatus(403)))
        #expect(!CreatorStudioErrorPresentation.mustRevokeVisibleProjects(
            for: APIError.badStatus(404)))
        #expect(!CreatorStudioErrorPresentation.mustRevokeVisibleProjects(
            for: URLError(.notConnectedToInternet)))
        #expect(CreatorStudioErrorPresentation.message(
            for: APIError.badStatus(401)).contains("expired"))
        #expect(CreatorStudioErrorPresentation.message(
            for: APIError.badStatus(403)).contains("isn't allowed"))
        #expect(CreatorStudioErrorPresentation.message(
            for: APIError.badStatus(429)).contains("Too many"))
        #expect(CreatorStudioErrorPresentation.message(
            for: URLError(.notConnectedToInternet)).contains("offline"))
        #expect(CreatorStudioErrorPresentation.message(
            for: URLError(.secureConnectionFailed)).contains("secure connection"))
        #expect(CreatorStudioErrorPresentation.message(
            for: URLError(.timedOut)).contains("too long"))
    }

    @Test func arcadePulseRetryControlsMeetNormalTextAAContrast() {
        // This shared style is used by the real loading and terminal error
        // Retry buttons, not a mock overlay or invented feed response.
        #expect(ArcadePulseRecoveryButtonStyle.minimumHeight >= 44)
        #expect(ArcadePulseRecoveryButtonStyle.minimumHeight >= ArcadePulseTheme.minimumTarget)
        #expect(ArcadePulseRecoveryButtonStyle.foregroundContrastRatio >= 4.5)
        // Automatic white-on-violet and tinted .bordered on dark surfaces
        // are insufficient for normal-sized recovery text.
        #expect(ArcadePulseTheme.electricVioletContrastWithWhite < 4.5)
    }

    @Test func arcadePulseElectricVioletUsesAAReadableCTAForeground() {
        // WCAG relative-sRGB luminance; the real design token is the source
        // of truth for both native Library and Studio sign-in controls.
        #expect(ArcadePulseTheme.electricVioletContrastWithBlack >= 4.5)
        #expect(ArcadePulseTheme.electricVioletContrastWithWhite < 4.5)
        #expect(ArcadePulseTheme.electricVioletContrastWithBlack > 5)
    }

    @Test func gridCardUsesOnlyValidatedBackendPosterURLs() {
        // Source gate only; native screenshot acceptance still requires
        // decoded real image pixels and true AVPlayer first-frame evidence.
        #expect(GameFeedCard.validatedPosterURL(nil) == nil)
        #expect(GameFeedCard.validatedPosterURL("") == nil)
        #expect(GameFeedCard.validatedPosterURL("  \n  ") == nil)
        #expect(GameFeedCard.validatedPosterURL("/posters/image.png") == nil)
        #expect(GameFeedCard.validatedPosterURL("file:///private/image.png") == nil)
        #expect(GameFeedCard.validatedPosterURL("javascript:alert(1)") == nil)
        #expect(GameFeedCard.validatedPosterURL("https://example.org/real.webp")?.host == "example.org")
        #expect(GameFeedCard.validatedPosterURL(" http://localhost:3000/preview.png ")?.scheme == "http")
    }

    @Test func arcadePulseFoundationUsesSinglePaletteAndAccessibleTargetSizes() {
        #expect(ArcadePulseTheme.fallbackPalettes.count == 5)
        #expect(ArcadePulseTheme.minimumTarget >= 44)
        #expect(ArcadePulseTheme.playHeight >= ArcadePulseTheme.minimumTarget)
        #expect(ArcadePulseTheme.pillRadius > 0)
        for gameID in ["sample-ribbon-sky", "sample-rainbow-bear",
                       "escape-from-injection", "penguin-heartlight-rescue"] {
            #expect(ArcadePulseTheme.fallbackPalette(gameID: gameID).count == 2)
        }
        // Play is a real 48pt native action, not a fake recorded preview
        // or a zero-distance gesture layered over the feed pager.
    }

    @Test func ownerlessFeedNeverOffersDeadCreatorProfileOrFollowActions() {
        // A real server may publish a playable game without a creator ID.
        // Never manufacture a profile route, display a fake identity, or
        // expose Follow on the missing/empty/whitespace-only owner.
        for owner in [nil, "", " ", "\n\t", "  \r\n "] as [String?] {
            #expect(!ForYouPageLayout.hasNavigableCreator(ownerID: owner))
        }
        #expect(ForYouPageLayout.hasNavigableCreator(ownerID: "real-creator"))
        #expect(ForYouPageLayout.hasNavigableCreator(ownerID: "creator-without-display-name"))
    }

    @Test func shippedFeedFallbackPalettesDoNotCollide() {
        // Run against the same real game IDs used by native screenshot QA.
        // The old scalar sum and an in-loop modulo five both mapped Ribbon
        // and Bobo to one fallback gradient, even after a successful swipe.
        let ids = ["sample-ribbon-sky", "sample-rainbow-bear",
                   "escape-from-injection", "penguin-heartlight-rescue"]
        let slots = ids.map {
            ForYouPageLayout.fallbackPaletteIndex(gameID: $0, paletteCount: 5)
        }
        #expect(Set(slots).count == ids.count)
        #expect(slots == [4, 0, 1, 2])
        #expect(ForYouPageLayout.fallbackPaletteIndex(gameID: "anything", paletteCount: 0) == 0)
    }

    @Test func compactHeightFeedUsesAccessibleScopeMenuWithoutHidingSearchNavigation() {
        #expect(ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .compact, searchText: ""))
        #expect(ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .compact, searchText: "   "))
        #expect(!ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .compact, searchText: "Bobo"))
        #expect(!ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .regular, searchText: ""))
        #expect(!ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: nil, searchText: ""))
        #expect(ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .regular, horizontalSizeClass: .compact, searchText: ""))
        #expect(ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .regular, horizontalSizeClass: .compact, searchText: "   "))
        #expect(!ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .regular, horizontalSizeClass: .compact, searchText: "Bobo"))
        #expect(!ForYouPageLayout.prefersCompactScopeMenu(
            verticalSizeClass: .regular, horizontalSizeClass: .regular, searchText: ""))
    }

    @Test func compactCommittedSearchCommandRowOnlyReplacesChromeForPhoneAccessibilityLandscape() {
        for phone in [false, true] {
            for compact in [false, true] {
                for accessibility in [false, true] {
                    for query in ["", "   ", "Real title"] {
                        #expect(CompactCommittedSearchLayoutPolicy.usesCommandRow(
                            isPhone: phone, isCompactHeight: compact,
                            isAccessibilityText: accessibility, committedQuery: query)
                            == (phone && compact && accessibility && query == "Real title"))
                    }
                }
            }
        }
    }

    @Test func compactSearchConfirmationActionsStackAtNarrowAccessibilityWidths() {
        for width in [CGFloat(320), 400, 599] {
            #expect(CompactCommittedSearchLayoutPolicy.stacksConfirmationActions(width: width, isAccessibilityText: true))
            #expect(!CompactCommittedSearchLayoutPolicy.stacksConfirmationActions(width: width, isAccessibilityText: false))
        }
        for width in [CGFloat(600), 744, 874, 1024] {
            #expect(!CompactCommittedSearchLayoutPolicy.stacksConfirmationActions(width: width, isAccessibilityText: true))
        }
    }

    @Test func compactSearchGridResetRequiresChangedExplicitNonemptyQuery() {
        #expect(CompactCommittedSearchLayoutPolicy.resetsGridOnExplicitCommit(
            previous: "", next: "Real title"))
        #expect(CompactCommittedSearchLayoutPolicy.resetsGridOnExplicitCommit(
            previous: "Old title", next: "New title"))
        #expect(!CompactCommittedSearchLayoutPolicy.resetsGridOnExplicitCommit(
            previous: "Real title", next: " Real title "))
        #expect(!CompactCommittedSearchLayoutPolicy.resetsGridOnExplicitCommit(
            previous: "Real title", next: " "))
        #expect(!CompactCommittedSearchLayoutPolicy.resetsGridOnExplicitCommit(
            previous: "", next: ""))
    }

    @Test func arcadePulseIPadContextPanelNeverCrushesTheGameStage() {
        #expect(ForYouPageLayout.showsIPadContextPanel(
            width: 1_366, height: 1_024, isRegular: true, isAccessibilityText: false))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_024, height: 1_366, isRegular: true, isAccessibilityText: false))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 860, height: 700, isRegular: true, isAccessibilityText: false))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_366, height: 1_024, isRegular: true, isAccessibilityText: true))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_366, height: 1_024, isRegular: false, isAccessibilityText: false))
        // A regular size class can persist in a 620pt-high Stage Manager window.
        // Fail closed to the single immersive stage rather than clipping a
        // non-scrollable panel, and keep standard iPad landscapes two-pane.
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_366, height: 620, isRegular: true, isAccessibilityText: false))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_024, height: 699, isRegular: true, isAccessibilityText: false))
        #expect(ForYouPageLayout.showsIPadContextPanel(
            width: 1_024, height: 700, isRegular: true, isAccessibilityText: false))
        #expect(ForYouPageLayout.showsIPadContextPanel(
            width: 1_194, height: 834, isRegular: true, isAccessibilityText: false))
        #expect(!ForYouPageLayout.showsIPadContextPanel(
            width: 1_194, height: 834, isRegular: true,
            isAccessibilityText: false, isLargeText: true))
        #expect(ForYouPageLayout.minimumContextPanelHeight >= 700)
        #expect(ForYouPageLayout.usesShortIPadViewport(height: 620, isIPad: true))
        #expect(ForYouPageLayout.usesShortIPadViewport(height: 699, isIPad: true))
        #expect(!ForYouPageLayout.usesShortIPadViewport(height: 700, isIPad: true))
        #expect(!ForYouPageLayout.usesShortIPadViewport(height: 620, isIPad: false))
        for width: CGFloat in [1_024, 1_194, 1_366] {
            let stage = ForYouPageLayout.adaptiveLandscapeStageWidth(containerWidth: width)
            let panel = ForYouPageLayout.contextPanelWidth(containerWidth: width)
            #expect(stage / width > 0.60)
            #expect(stage + panel + 44 <= width)
        }
    }

    @Test func compactLandscapeOverlayPreservesPlayerSpaceAndNavigation() {
        #expect(ForYouPageLayout.usesCompactLandscapeOverlay(
            verticalSizeClass: .compact, horizontalSizeClass: .compact, hasImmersivePager: true))
        #expect(!ForYouPageLayout.usesCompactLandscapeOverlay(
            verticalSizeClass: .regular, horizontalSizeClass: .compact, hasImmersivePager: true))
        #expect(ForYouPageLayout.usesCompactLandscapeOverlay(
            verticalSizeClass: .compact, horizontalSizeClass: .regular, hasImmersivePager: true))
        #expect(!ForYouPageLayout.usesCompactLandscapeOverlay(
            verticalSizeClass: .compact, horizontalSizeClass: .compact, hasImmersivePager: false))
    }

    @Test func studioProjectDecodingNeverMistakesPrivateDraftForPublishedPlayableGame() throws {
        let payload = """
        {"projects":[
            {"game_id":"private-draft-1","title":"My draft","status":"draft",
             "visibility":"private","created_at":"2026-11-10T12:00:00Z",
             "updated_at":"2026-11-10T12:30:00Z"},
            {"game_id":"public-ready-2","title":"Public title","status":"ready",
             "visibility":"public","moderation_status":"approved","published_version":1,
             "preview_poster_url":"/v1/games/public-ready-2/previews/1/poster.png",
             "created_at":"2026-11-09T12:00:00Z","updated_at":"2026-11-10T12:00:00Z"}
        ],"next_cursor":null}
        """
        let response = try JSONDecoder().decode(
            CreatorProjectsResponse.self, from: Data(payload.utf8))
        #expect(response.projects.count == 2)
        #expect(response.projects[0].id == "private-draft-1")
        #expect(response.projects[0].displayStatus == "Draft")
        #expect(!response.projects[0].isPubliclyPlayable)
        #expect(response.projects[1].displayStatus == "Published")
        #expect(response.projects[1].isPubliclyPlayable)
        #expect(response.projects[0].resolvedPosterURL == nil)
        #expect(response.projects[1].resolvedPosterURL?.absoluteString ==
            BackendConfig.baseURL.absoluteString + "/v1/games/public-ready-2/previews/1/poster.png")
        #expect(response.nextCursor == nil)
    }

    @Test func socialFeedScopesAreStableAndDistinct() {
        #expect(SocialFeedScope.allCases.map(\.rawValue) == ["for_you", "following", "friends"])
        #expect(SocialFeedScope.allCases.map(\.title) == ["For You", "Following", "Friends"])
    }

    @Test func moderationAppealAndContactResponsesDecode() throws {
        let appealJSON = """
        {"appeal_id":"appeal-1","status":"open","message":"queued for moderator review"}
        """.data(using: .utf8)!
        let appeal = try JSONDecoder().decode(BackendAPI.ModerationAppealResponse.self, from: appealJSON)
        #expect(appeal.appeal_id == "appeal-1")
        #expect(appeal.status == "open")

        let contactJSON = """
        {"contact_url":"https://example.test/moderation","contact_email":"safety@example.test","appeals_endpoint":"POST /v1/games/{id}/moderation-appeals","external_contact_configured":true}
        """.data(using: .utf8)!
        let contact = try JSONDecoder().decode(BackendAPI.ModerationContactResponse.self, from: contactJSON)
        #expect(contact.external_contact_configured)
        #expect(contact.contact_email == "safety@example.test")
    }

    @Test func productionRequestsDoNotTrustCallerSuppliedIdentity() {
        var request = URLRequest(url: URL(string: "https://example.test/v1/users/me")!)
        BackendConfig.applyAuthentication(to: &request)
        #expect(request.value(forHTTPHeaderField: "X-User-ID") == nil)
        if let token = BackendConfig.loadSessionToken() {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
        } else {
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        }
    }
    @Test func backendConfigIsSane() {
        #expect(BackendConfig.baseURL.scheme == "https")
        #expect(!BackendConfig.userID.isEmpty)
    }

    @MainActor @Test func nativePlayerURLUsesPlayPresentation() {
        let url = PlayerWebViewPool.playerURL(gameID: "game-1", quality: "low")
        #expect(url != nil)
        guard let url else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let values = Dictionary(uniqueKeysWithValues: (query ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
        #expect(values["game"] == "game-1")
        #expect(values["quality"] == "low")
        #expect(values["presentation"] == "play")
    }

    @Test func devLogRecordsAndExports() {
        let before = DevLog.shared.count
        DevLog.info(.app, "test entry")
        #expect(DevLog.shared.count == before + 1)
        #expect(DevLog.shared.exportText().contains("test entry"))
    }

    @Test func offlineOverlayOnlyAppearsWhileLoading() {
        #expect(PlayerLoadingPolicy.shouldShowOfflineOverlay(isOffline: true, isLoading: true, hasError: false))
        #expect(!PlayerLoadingPolicy.shouldShowOfflineOverlay(isOffline: true, isLoading: false, hasError: false))
        #expect(!PlayerLoadingPolicy.shouldShowOfflineOverlay(isOffline: true, isLoading: true, hasError: true))
        #expect(!PlayerLoadingPolicy.shouldShowOfflineOverlay(isOffline: false, isLoading: true, hasError: false))
    }
    @Test func playerLoadFailureMapsToFixedMessages() {
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: "The Internet connection appears to be offline. https://example.test/player"])
        #expect(PlayerLoadFailure.category(for: offline) == .network)
        #expect(PlayerLoadFailure.userMessage(for: offline) == "Check your connection and try again.")
        // The raw detail (including the URL) must never reach the UI string.
        #expect(!PlayerLoadFailure.userMessage(for: offline).contains("example.test"))
        let timedOut = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil)
        #expect(PlayerLoadFailure.category(for: timedOut) == .network)
        let tlsHandshakeFailed = NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed, userInfo: [NSLocalizedDescriptionKey: "TLS connection failed"])
        #expect(PlayerLoadFailure.category(for: tlsHandshakeFailed) == .network)
        #expect(PlayerLoadFailure.userMessage(for: tlsHandshakeFailed) == "Check your connection and try again.")
        let other = NSError(domain: "SomeOtherDomain", code: 42, userInfo: [NSLocalizedDescriptionKey: "internal backend detail"])
        #expect(PlayerLoadFailure.category(for: other) == .unknown)
        #expect(PlayerLoadFailure.userMessage(for: other) == "The player couldn't load this game.")
        #expect(!PlayerLoadFailure.userMessage(for: other).contains("internal backend detail"))

        #expect(PlayerLoadFailure.category(for: PlayerLoadFailure.httpError(statusCode: 404)) == .unavailable)
        #expect(PlayerLoadFailure.userMessage(for: PlayerLoadFailure.httpError(statusCode: 404)).contains("Return to the feed"))
        #expect(PlayerLoadFailure.category(for: PlayerLoadFailure.httpError(statusCode: 426)) == .incompatible)
        #expect(PlayerLoadFailure.userMessage(for: PlayerLoadFailure.httpError(statusCode: 426)).contains("Update the app"))
        #expect(PlayerLoadFailure.category(for: PlayerLoadFailure.httpError(statusCode: 403)) == .accessDenied)
        #expect(PlayerLoadFailure.userMessage(for: PlayerLoadFailure.httpError(statusCode: 403)).contains("sign in again"))
    }
    @Test func previewDwellIsMeasuredNotFixed() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(FeedPreviewDwell.dwellMS(from: start, to: start.addingTimeInterval(2.5)) == 2_500)
        #expect(FeedPreviewDwell.dwellMS(from: start, to: start) == 0)
        // A clock jump backwards can never produce a negative dwell.
        #expect(FeedPreviewDwell.dwellMS(from: start, to: start.addingTimeInterval(-5)) == 0)
    }
    @Test func gameplayTelemetryQuickExitThresholdIsBounded() {
        #expect(GameplayTelemetryPolicy.shouldTrackQuickExit(durationMS: 0))
        #expect(GameplayTelemetryPolicy.shouldTrackQuickExit(durationMS: 4_999))
        #expect(!GameplayTelemetryPolicy.shouldTrackQuickExit(durationMS: 5_000))
        #expect(!GameplayTelemetryPolicy.shouldTrackQuickExit(durationMS: 12_000))
        #expect(!GameplayTelemetryPolicy.shouldTrackQuickExit(durationMS: -1))
    }
    @Test func playableExpressionDecodesAndRoundTripsBackendContract() throws {
        let json = """
        {
          "schemaVersion":"1.0",
          "status":"ready",
          "source":{"type":"image","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
          "creator":{"ownerId":"apple:creator-1","consent":true,"visibility":"private"},
          "mode":"what_if",
          "intent":"A quiet world",
          "anchors":[{"id":"a1","kind":"place","value":"garden","preserve":true}],
          "evidence":[{"id":"e1","kind":"image_region","start":0,"end":1}],
          "chosenInterpretation":"A moon garden",
          "interpretation":{"preserved":[{"id":"p1","text":"garden","confidence":0.9,"evidenceIds":["e1"]}],"invented":[{"id":"i1","text":"moon flowers","confidence":0.7}],"uncertain":[]},
          "generation":{"seed":42,"gameIrVersion":"1.2","packageVersion":"2.0","modelVersion":"model-1","promptVersion":"prompt-1"}
        }
        """.data(using: .utf8)!
        let expression = try JSONDecoder().decode(PlayableExpression.self, from: json)
        #expect(expression.validationError() == nil)
        let encoded = try JSONEncoder().encode(expression)
        let decoded = try JSONDecoder().decode(PlayableExpression.self, from: encoded)
        #expect(decoded == expression)
        #expect(decoded.interpretation?.preserved?.first?.text == "garden")
        #expect(decoded.interpretation?.invented?.first?.text == "moon flowers")
    }

    @Test func playableExpressionRejectsUnknownEvidenceAndMissingRemixParent() throws {
        let json = """
        {
          "schemaVersion":"1.0","status":"draft",
          "source":{"type":"text","reference":"source-ref"},
          "creator":{"ownerId":"creator-1","consent":true,"visibility":"private"},
          "mode":"remix",
          "interpretation":{"preserved":[{"id":"claim-1","text":"castle","confidence":0.8,"evidenceIds":["missing"]}]},
          "generation":{"seed":1}
        }
        """.data(using: .utf8)!
        let expression = try JSONDecoder().decode(PlayableExpression.self, from: json)
        #expect(expression.validationError() != nil)
    }

    @Test func playableExpressionRejectsUnconsentedSourceAndInvalidDigest() throws {
        let json = """
        {
          "schemaVersion":"1.0","status":"draft",
          "source":{"type":"image","sha256":"not-a-digest"},
          "creator":{"ownerId":"creator-1","consent":false,"visibility":"private"},
          "mode":"make_playable",
          "generation":{"seed":1}
        }
        """.data(using: .utf8)!
        let expression = try JSONDecoder().decode(PlayableExpression.self, from: json)
        #expect(expression.validationError() != nil)
    }

}


    @Test func feedGameDecodesSocialPostMetadata() throws {
        let json = """
        {
          "game_id": "game-1",
          "title": "Tiny Adventure",
          "owner_id": "creator-1",
          "caption": "A small story",
          "topics": ["puzzle", "family"],
          "published_version": 1,
          "remix_parent_id": "parent-game",
          "moderation_status": "approved"
        }
        """.data(using: .utf8)!
        let game = try JSONDecoder().decode(FeedGame.self, from: json)
        #expect(game.id == "game-1")
        #expect(game.ownerID == "creator-1")
        #expect(game.caption == "A small story")
        #expect(game.topics == ["puzzle", "family"])
        #expect(game.remixParentID == "parent-game")
        #expect(game.publishedVersion == 1)
    }

    @Test func publicFeedDecodesRedactedPlayableExpressionSummary() throws {
        let json = """
        {
          "game_id": "expression-game",
          "title": "Moon Garden",
          "playable_expression": {
            "source_type": "image",
            "source_visibility": "public",
            "intent": "A quiet garden in the moonlight",
            "chosen_interpretation": "Moon garden",
            "preserved": [{"text": "garden", "confidence": 0.95}],
            "invented": [{"text": "moon flowers", "confidence": 0.7}],
            "uncertain": [],
            "parent_game_id": "parent-game",
            "parent_version": 2
          }
        }
        """.data(using: .utf8)!
        let game = try JSONDecoder().decode(FeedGame.self, from: json)
        #expect(game.playableExpression?.source_visibility == "public")
        #expect(game.playableExpression?.intent == "A quiet garden in the moonlight")
        #expect(game.playableExpression?.chosen_interpretation == "Moon garden")
        #expect(game.playableExpression?.preserved?.first?.text == "garden")
        #expect(game.playableExpression?.invented?.first?.text == "moon flowers")
        #expect(game.playableExpression?.parent_game_id == "parent-game")
        let encoded = try JSONEncoder().encode(game)
        let roundTrip = try JSONDecoder().decode(FeedGame.self, from: encoded)
        #expect(roundTrip.playableExpression == game.playableExpression)
    }

    @Test func creatorDiscoveryDecodesSearchResultsAndCursor() throws {
        let json = """
        {
          "creators": [
            {
              "creator_id": "alice",
              "post_count": 3,
              "topics": ["puzzle", "family"]
            }
          ],
          "next_cursor": "alice"
        }
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(CreatorDiscoveryResponse.self, from: json)
        #expect(response.creators.count == 1)
        #expect(response.creators[0].id == "alice")
        #expect(response.creators[0].post_count == 3)
        #expect(response.creators[0].topics == ["puzzle", "family"])
        #expect(response.next_cursor == "alice")
    }

    @Test func creatorDiscoveryDecodesEmptyResultsWithoutCursor() throws {
        let json = """
        {
          "creators": [],
          "next_cursor": ""
        }
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(CreatorDiscoveryResponse.self, from: json)
        #expect(response.creators.isEmpty)
        #expect(response.next_cursor == "")
    }


@Test func playerPermanentPackageAndAuthorizationErrorsDoNotRetry() {
    for status in [400, 401, 403, 404, 409, 410, 413, 422, 426] {
        let category = PlayerLoadFailure.category(
            for: PlayerLoadFailure.httpError(statusCode: status)
        )
        #expect(!PlayerLoadRetryPolicy.shouldOfferManualRetry(category: category))
        #expect(!PlayerLoadRetryPolicy.shouldRetryOnForeground(category: category))
        // The same pure policy guards both the visible Retry button and
        // the WebContent-crash path, which must preserve this permanent error.
        #expect(!PlayerLoadFailure.userMessage(
            for: PlayerLoadFailure.httpError(statusCode: status)
        ).isEmpty)
    }
    for status in [408, 425, 429, 500, 502, 503, 504] {
        let category = PlayerLoadFailure.category(
            for: PlayerLoadFailure.httpError(statusCode: status)
        )
        #expect(category == .network)
        #expect(PlayerLoadRetryPolicy.shouldOfferManualRetry(category: category))
        #expect(PlayerLoadRetryPolicy.shouldRetryOnForeground(category: category))
    }
    // Unexpected WebContent failures may be manually retried, never looped.
    #expect(PlayerLoadRetryPolicy.shouldOfferManualRetry(category: .unknown))
    #expect(!PlayerLoadRetryPolicy.shouldRetryOnForeground(category: .unknown))
    #expect(PlayerLoadRetryPolicy.shouldOfferManualRetry(category: nil))
    #expect(!PlayerLoadRetryPolicy.shouldRetryOnForeground(category: nil))
}

@Test func playerConnectivityRestoredRetryIsNetworkOnlyAndEpochSafe() {
    // A genuine offline -> online transition after a transport failure is
    // the only automatic reconnect reason. 4xx package/auth failures remain
    // visible until an explicit safe route or account/package update.
    let transientStatuses = [408, 425, 429, 500, 502, 503, 504]
    for status in transientStatuses {
        let category = PlayerLoadFailure.category(
            for: PlayerLoadFailure.httpError(statusCode: status)
        )
        #expect(category == .network)
        #expect(PlayerLoadRetryPolicy.shouldRetryOnConnectivityRestored(
            wasOffline: true, isOffline: false, category: category,
            hasError: true, sessionRevoked: false
        ))
    }

    for status in [400, 401, 403, 404, 409, 410, 413, 422, 426] {
        let category = PlayerLoadFailure.category(
            for: PlayerLoadFailure.httpError(statusCode: status)
        )
        #expect(category != .network)
        #expect(!PlayerLoadRetryPolicy.shouldRetryOnConnectivityRestored(
            wasOffline: true, isOffline: false, category: category,
            hasError: true, sessionRevoked: false
        ))
    }

    let permanentCategories: [PlayerLoadFailure.Category?] = [
        .accessDenied, .unavailable, .invalidPackage, .incompatible, .unknown, nil
    ]
    for category in permanentCategories {
        #expect(!PlayerLoadRetryPolicy.shouldRetryOnConnectivityRestored(
            wasOffline: true, isOffline: false, category: category,
            hasError: true, sessionRevoked: false
        ))
    }

    // Each callback is a pure current-state decision. A second callback,
    // a background reconnect, or account revocation cannot create retries.
    let transitions: [(Bool, Bool, Bool, Bool, Bool)] = [
        (false, false, true, false, false),
        (false, true, true, false, false),
        (true, true, true, false, false),
        (true, false, false, false, false),
        (true, false, true, true, false),
        (true, false, true, false, true),
    ]
    for (wasOffline, isOffline, hasError, revoked, expected) in transitions {
        #expect(PlayerLoadRetryPolicy.shouldRetryOnConnectivityRestored(
            wasOffline: wasOffline, isOffline: isOffline, category: .network,
            hasError: hasError, sessionRevoked: revoked
        ) == expected)
    }
}

@Test func attachedFirstSceneSheetCallbackRequiresOneMilestoneAndCurrentLeaseAcross160Attempts() {
    // Existing trusted message admission, one-shot scene and lease policies
    // must all agree before a renderer-submitted diagnostic reaches the sheet.
    for iteration in 1...160 {
        let lease = UInt64(iteration)
        var lifecycle = PlayerHostLaunchReducer()
        var sequence = PlayerRuntimeMetricSequenceGate()
        var oneShot = PlayerFirstSceneRenderSubmissionGate()
        let acceptedSequence = sequence.accept(
            metric: "first_scene_render_submit", sequence: 1
        )
        let acceptedMS = oneShot.accept(milliseconds: 40)
        let acceptedLifecycle = lifecycle.sceneSubmitted()
        let owns = PlayerAttachmentLeasePolicy.mayRecycle(
            isCurrentPooledView: true, isAttached: true,
            expectedLease: lease, currentLease: lease
        )
        let mayDeliver = PlayerHostCallbackDeliveryPolicy.mayDeliver(
            ownsCurrentAttachment: owns,
            acceptsRuntimeEvents: lifecycle.permitsRuntimeEvents
        )
        #expect(acceptedSequence && acceptedMS && acceptedLifecycle && mayDeliver)

        let duplicateSequence = sequence.accept(
            metric: "first_scene_render_submit", sequence: 2
        )
        let duplicateMS = oneShot.accept(milliseconds: 50)
        let duplicateLifecycle = lifecycle.sceneSubmitted()
        #expect(duplicateSequence && !duplicateMS && !duplicateLifecycle)

        let staleOwns = PlayerAttachmentLeasePolicy.mayRecycle(
            isCurrentPooledView: true, isAttached: true,
            expectedLease: lease, currentLease: lease + 1
        )
        #expect(!PlayerHostCallbackDeliveryPolicy.mayDeliver(
            ownsCurrentAttachment: staleOwns,
            acceptsRuntimeEvents: lifecycle.permitsRuntimeEvents
        ))
        lifecycle.detach()
        #expect(!PlayerHostCallbackDeliveryPolicy.mayDeliver(
            ownsCurrentAttachment: owns,
            acceptsRuntimeEvents: lifecycle.permitsRuntimeEvents
        ))
    }
}

@Test func nativePlayerTelemetryNeverUploadsUnstructuredDevLogTail() {
    let privateLines = [
        "Bearer private-bearer-token",
        "https://private.example.test/games?token=very-secret",
        "creator user private-identifier",
        "NSError: connection failed on private host",
        String(repeating: "S", count: 1000),
        "first\\nsecond\\nAuthorization: secret"
    ]
    #expect(PlayerTelemetryLogUploadPolicy.remoteTail(from: privateLines).isEmpty)
    #expect(PlayerTelemetryLogUploadPolicy.remoteTail(from: []).isEmpty)
    for line in privateLines {
        #expect(PlayerTelemetryLogUploadPolicy.remoteTail(from: [line]).isEmpty)
    }
}

@Test func nativeTelemetryTransportRedactsFutureCallerLogTailBeforeEncoding() throws {
    // A future or indirect caller might accidentally populate the DTO even
    // though PlayerTelemetry.report itself no longer reads DevLog.
    let secrets = [
        "Bearer private-token-abc",
        "https://private.example.test/player?access_token=secret",
        "NSError auth-user-info private creator identity"
    ]
    var report = BackendAPI.PlayerTelemetryReport(
        gameId: "public-game",
        runtimeVersion: "ios-player-1.1",
        kind: "ios-load-failed",
        name: "LoadFailed",
        message: "http_status=403 category=accessDenied"
    )
    report.logTail = secrets
    let redacted = report.sanitizedForTransport()
    #expect(redacted.logTail.isEmpty)
    #expect(report.logTail == secrets) // caller value remains unmodified
    let serialized = String(
        decoding: try JSONEncoder().encode(redacted),
        as: UTF8.self
    )
    #expect(serialized.contains(#""logTail":[]"#))
    #expect(serialized.contains("http_status=403"))
    for secret in secrets {
        #expect(!serialized.contains(secret))
    }
}

@Test func playerLoadDiagnosticsCannotLeakNSErrorDescriptionsOrPrivateURLs() {
    let secret = "https://private.example.test/player?token=private-bearer-abc123"
    let privateUserInfo: [String: Any] = [
        NSLocalizedDescriptionKey: "Internal backend failure: \(secret)",
        NSLocalizedFailureReasonErrorKey: "Authorization secret from \(secret)",
        NSURLErrorFailingURLStringErrorKey: secret,
    ]
    let transport = NSError(
        domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
        userInfo: privateUserInfo
    )
    let httpDenied = NSError(
        domain: PlayerLoadFailure.httpErrorDomain, code: 403,
        userInfo: privateUserInfo
    )
    let arbitraryDomain = NSError(
        domain: "private-domain-\(secret)", code: -987_654,
        userInfo: privateUserInfo
    )
    let invalidStatus = NSError(
        domain: PlayerLoadFailure.httpErrorDomain, code: 999,
        userInfo: privateUserInfo
    )
    #expect(PlayerLoadFailure.safeDiagnostic(for: transport) ==
            "url_error_code=\(NSURLErrorTimedOut) category=network")
    #expect(PlayerLoadFailure.safeDiagnostic(for: httpDenied) ==
            "http_status=403 category=accessDenied")
    #expect(PlayerLoadFailure.safeDiagnostic(for: arbitraryDomain) ==
            "other_error category=unknown")
    #expect(PlayerLoadFailure.safeDiagnostic(for: invalidStatus) ==
            "other_error category=unknown")
    let examples: [NSError] = [transport, httpDenied, arbitraryDomain, invalidStatus]
    for error in examples {
        let safe = PlayerLoadFailure.safeDiagnostic(for: error)
        #expect(!safe.contains(secret))
        #expect(!safe.contains("Authorization"))
        #expect(!safe.contains("private-domain"))
        #expect(!safe.contains("token="))
        #expect(!safe.contains("backend"))
        #expect(safe.count < 90)
    }
}

@Test func playerForegroundRetryRequiresBackgroundErrorAndConnectivity() {
    #expect(PlayerLifecyclePolicy.shouldRetryAfterForeground(wasBackgrounded: true, isOffline: false, hasError: true))
    #expect(!PlayerLifecyclePolicy.shouldRetryAfterForeground(wasBackgrounded: true, isOffline: true, hasError: true))
    #expect(!PlayerLifecyclePolicy.shouldRetryAfterForeground(wasBackgrounded: true, isOffline: false, hasError: false))
    #expect(!PlayerLifecyclePolicy.shouldRetryAfterForeground(wasBackgrounded: false, isOffline: false, hasError: true))
}

@Test func feedResponseMergesVersionedCardsAndKeepsLegacyCompatibility() throws {
    let cardJSON = """
    {
      "games": [{"game_id":"game-1","title":"Orbit Garden","owner_id":"creator-1","caption":"Legacy caption"}],
      "cards": [{
        "game_id":"game-1","version":"7","title":"Orbit Garden","caption":"A cozy universe","topics":["space"],
        "creator":{"id":"creator-1","display_name":"Star Maker","avatar_url":"https://cdn.example.test/avatar.png"},
        "preview":{"poster_url":"https://cdn.example.test/poster.webp","clip_url":"https://cdn.example.test/clip.mp4","aspect":1.5,"duration_ms":6000,"dominant_color":"#334455","status":"ready"},
        "stats":{"likes":12,"play_starts":30,"completions":18},
        "viewer":{"liked":true,"saved":false,"following":true},
        "package":{"url":"/v1/games/game-1/package","min_runtime_version":"2026.10.23.2"}
      }],
      "next_cursor":"next"
    }
    """.data(using: .utf8)!
    let response = try JSONDecoder().decode(FeedResponse.self, from: cardJSON)
    #expect(response.games.count == 1)
    #expect(response.games[0].creatorDisplayName == "Star Maker")
    #expect(response.games[0].creatorAvatarURL == "https://cdn.example.test/avatar.png")
    #expect(response.games[0].previewPosterURL == "https://cdn.example.test/poster.webp")
    #expect(response.games[0].previewStatus == "ready")
    #expect(response.games[0].likeCount == 12)
    #expect(response.games[0].viewerLiked == true)
    #expect(response.games[0].viewerFollowing == true)
    #expect(response.next_cursor == "next")

    let legacyJSON = """
    {"games":[{"game_id":"old-game","title":"Old client payload"}]}
    """.data(using: .utf8)!
    let legacy = try JSONDecoder().decode(FeedResponse.self, from: legacyJSON)
    #expect(legacy.games.first?.id == "old-game")
    #expect(legacy.games.first?.previewPosterURL == nil)
    #expect(legacy.games.first?.viewerSaved == nil)
}


@MainActor @Test func discoverFeedRetryCancelsPriorRequestAndProtectsNewerResults() async throws {
    let coordinator = FeedRequestCoordinator()
    let stale = coordinator.begin {
        // A transport can finish despite cancellation (for example when a
        // mocked server response has already been buffered). Simulate that
        // by deliberately swallowing sleep cancellation before returning.
        do { try await Task.sleep(for: .seconds(30)) } catch { }
        return try JSONDecoder().decode(FeedResponse.self,
                                        from: Data(#"{"games":[{"game_id":"stale","title":"Stale"}]}"#.utf8))
    }
    let current = coordinator.begin {
        try JSONDecoder().decode(FeedResponse.self,
                                 from: Data(#"{"games":[{"game_id":"fresh","title":"Fresh"}]}"#.utf8))
    }
    #expect(stale.request.isCancelled)
    #expect(!coordinator.isCurrent(stale.generation))
    #expect(coordinator.isCurrent(current.generation))

    let staleResponse = try await stale.request.value
    #expect(staleResponse.games.first?.id == "stale")
    coordinator.finishIfCurrent(stale.generation)
    #expect(coordinator.isCurrent(current.generation))
    let freshResponse = try await current.request.value
    #expect(freshResponse.games.first?.id == "fresh")
    coordinator.finishIfCurrent(current.generation)
    #expect(coordinator.isCurrent(current.generation))
}

@MainActor @Test func discoverFeedRetryCancelsCancellableTransport() async throws {
    let coordinator = FeedRequestCoordinator()
    let first = coordinator.begin {
        try await Task.sleep(for: .seconds(30))
        return try JSONDecoder().decode(FeedResponse.self, from: Data(#"{"games":[]}"#.utf8))
    }
    let second = coordinator.begin {
        try JSONDecoder().decode(FeedResponse.self, from: Data(#"{"games":[]}"#.utf8))
    }
    #expect(first.request.isCancelled)
    var wasCancelled = false
    do { _ = try await first.request.value }
    catch { wasCancelled = error is CancellationError }
    #expect(wasCancelled)
    _ = try await second.request.value
    #expect(coordinator.isCurrent(second.generation))
}

@Test func feedPreviewAutoplayRespectsMotionPowerAndNetworkPolicies() {
    #expect(FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: false, lowPowerMode: false, constrainedNetwork: false))
    #expect(!FeedPreviewPolicy.shouldAutoplay(hasClip: false, reduceMotion: false, lowPowerMode: false, constrainedNetwork: false))
    #expect(!FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: true, lowPowerMode: false, constrainedNetwork: false))
    #expect(!FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: false, lowPowerMode: true, constrainedNetwork: false))
    #expect(!FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: false, lowPowerMode: false, constrainedNetwork: true))
    #expect(!FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: false, lowPowerMode: false, constrainedNetwork: false, isOnline: false))
    #expect(FeedPreviewPolicy.shouldAutoplay(hasClip: true, reduceMotion: false, lowPowerMode: false, constrainedNetwork: false, isOnline: true))
}

@Test func nativePreviewFirstFrameReadinessCannotLeakBetweenGamesOrVersions() {
    // Starting AVPlayer (and receiving its URL) does NOT prove an actual
    // video frame is ready for display. Require the layer's current lease.
    #expect(!FeedPreviewPolicy.hasDisplayReadyClip(
        activeGameID: "a", displayedGameID: nil, expectedGameID: "a"))
    #expect(!FeedPreviewPolicy.hasDisplayReadyClip(
        activeGameID: "a", displayedGameID: "b", expectedGameID: "a"))
    #expect(!FeedPreviewPolicy.hasDisplayReadyClip(
        activeGameID: nil, displayedGameID: "a", expectedGameID: "a"))
    #expect(!FeedPreviewPolicy.hasDisplayReadyClip(
        activeGameID: "a", displayedGameID: "a", expectedGameID: "b"))
    #expect(FeedPreviewPolicy.hasDisplayReadyClip(
        activeGameID: "a", displayedGameID: "a", expectedGameID: "a"))
    // Even if a new asset belongs to the same title/game, stale first-frame
    // callbacks from a prior version or detached AVPlayerLayer must not win.
    #expect(FeedPreviewPolicy.acceptsFrameCallback(
        activeGameID: "a", generation: 7,
        callbackGameID: "a", callbackGeneration: 7))
    #expect(!FeedPreviewPolicy.acceptsFrameCallback(
        activeGameID: "a", generation: 8,
        callbackGameID: "a", callbackGeneration: 7))
    #expect(!FeedPreviewPolicy.acceptsFrameCallback(
        activeGameID: "b", generation: 8,
        callbackGameID: "a", callbackGeneration: 8))
    #expect(!FeedPreviewPolicy.acceptsFrameCallback(
        activeGameID: nil, generation: 8,
        callbackGameID: "a", callbackGeneration: 8))
    #expect(!FeedPreviewPolicy.acceptsFrameCallback(
        activeGameID: "", generation: 8,
        callbackGameID: "", callbackGeneration: 8))
}

@Test func settledFeedPreviewReusesOnlyTheExactVersionedClip() {
    let old = URL(string: "https://example.test/v1/games/a/previews/1/clip.mp4")!
    let fresh = URL(string: "https://example.test/v1/games/a/previews/2/clip.mp4")!
    #expect(FeedPreviewPolicy.shouldReusePreview(
        activeGameID: "a", activeURL: old,
        pendingGameID: nil, pendingURL: nil,
        nextGameID: "a", nextURL: old))
    #expect(!FeedPreviewPolicy.shouldReusePreview(
        activeGameID: "a", activeURL: old,
        pendingGameID: nil, pendingURL: nil,
        nextGameID: "a", nextURL: fresh))
    #expect(FeedPreviewPolicy.shouldReusePreview(
        activeGameID: nil, activeURL: nil,
        pendingGameID: "a", pendingURL: fresh,
        nextGameID: "a", nextURL: fresh))
    #expect(!FeedPreviewPolicy.shouldReusePreview(
        activeGameID: nil, activeURL: nil,
        pendingGameID: "a", pendingURL: old,
        nextGameID: "a", nextURL: fresh))
    #expect(!FeedPreviewPolicy.shouldReusePreview(
        activeGameID: "a", activeURL: fresh,
        pendingGameID: nil, pendingURL: nil,
        nextGameID: "b", nextURL: fresh))
}

@Test func settledFeedPreviewRetiresOldClipEvenWhenNextPageHasNoVideo() {
    #expect(FeedPreviewPolicy.shouldRetirePrevious(activeGameID: "game-a", pendingGameID: nil, nextGameID: "game-b"))
    #expect(FeedPreviewPolicy.shouldRetirePrevious(activeGameID: nil, pendingGameID: "game-a", nextGameID: "game-b"))
    #expect(FeedPreviewPolicy.shouldRetirePrevious(activeGameID: "game-a", pendingGameID: "game-a", nextGameID: "game-b"))
    #expect(!FeedPreviewPolicy.shouldRetirePrevious(activeGameID: "game-b", pendingGameID: nil, nextGameID: "game-b"))
    #expect(!FeedPreviewPolicy.shouldRetirePrevious(activeGameID: nil, pendingGameID: "game-b", nextGameID: "game-b"))
    #expect(!FeedPreviewPolicy.shouldRetirePrevious(activeGameID: nil, pendingGameID: nil, nextGameID: "game-b"))
}

@Test func verifiedRunResultDecodesOutcomeAndRank() throws {
    let json = """
    {
      "runId": "run-1",
      "gameId": "game-1",
      "status": "verified",
      "result": {"won": true, "score": 420, "durationMs": 12800, "completedAt": "2026-10-26T23:59:12Z"},
      "rank": {"scope": "weekly", "position": 7, "total": 184}
    }
    """.data(using: .utf8)!
    let result = try JSONDecoder().decode(VerifiedRunResult.self, from: json)
    // Historical status-only scores remain decodable for diagnostics,
    // but must never appear as independently verified gameplay results.
    #expect(!result.isVerified)
    #expect(result.attested == nil)
    #expect(result.rankingScope == nil)
    #expect(result.evidenceStatus == nil)
    #expect(result.runID == "run-1")
    #expect(result.gameID == "game-1")
    #expect(result.result?.score == 420)
    #expect(result.result?.durationMS == 12_800)
    #expect(result.rank?.position == 7)
}

@Test func unverifiedRunResultCannotBePresented() throws {
    let json = """
    {"runId":"run-2","gameId":"game-1","status":"pending","result":null}
    """.data(using: .utf8)!
    let result = try JSONDecoder().decode(VerifiedRunResult.self, from: json)
    #expect(!result.isVerified)
}

@Test func verifiedRunRequiresIndependentServerAttestationProvenance() throws {
    let trusted: [String: Any] = [
        "runId": "run-provenance-1",
        "gameId": "published-game",
        "status": "verified",
        "result": ["won": true, "score": 12, "durationMs": 780],
        "attested": true,
        "rankingScope": "verified_only",
        "evidenceStatus": "verified"
    ]

    func accepted(_ raw: [String: Any]) -> Bool {
        guard let bytes = try? JSONSerialization.data(withJSONObject: raw),
              let payload = try? JSONDecoder().decode(
                  VerifiedRunResult.self, from: bytes
              ) else { return false }
        return payload.isVerified
    }

    // This is a future typed server contract, NOT evidence that any current
    // backend has issued an independently verified run.
    #expect(accepted(trusted))
    var legacy = trusted
    for field in ["attested", "rankingScope", "evidenceStatus"] {
        legacy.removeValue(forKey: field)
    }
    #expect(!accepted(legacy))
    for field in ["attested", "rankingScope", "evidenceStatus"] {
        var absent = trusted
        absent.removeValue(forKey: field)
        #expect(!accepted(absent))
        absent[field] = NSNull()
        #expect(!accepted(absent))
    }

    let denials: [(String, Any)] = [
        ("attested", false),
        ("attested", "true"),
        ("rankingScope", "provisional"),
        ("rankingScope", "all"),
        ("rankingScope", true),
        ("evidenceStatus", "legacy_unverified"),
        ("evidenceStatus", true),
        ("status", "unverified"),
        ("status", "pending")
    ]
    for (field, value) in denials {
        var changed = trusted
        changed[field] = value
        #expect(!accepted(changed))
    }
    var missing = trusted
    missing.removeValue(forKey: "result")
    #expect(!accepted(missing))
    missing["result"] = NSNull()
    #expect(!accepted(missing))

    // A browser's optimistic verified flag cannot override the backend
    // result model or synthesize missing attestation provenance.
    var spoofed = legacy
    spoofed["verified"] = true
    spoofed["rankingScope"] = "provisional"
    spoofed["attested"] = true
    spoofed["evidenceStatus"] = "verified"
    #expect(!accepted(spoofed))
}

@Test func appleSignInResponseDecodesSession() throws {
    let json = """
    {"access_token":"abc.def","token_type":"Bearer","expires_in":2592000,"subject":"apple:001"}
    """.data(using: .utf8)!
    let response = try JSONDecoder().decode(BackendAPI.AppleSignInResponse.self, from: json)
    #expect(response.access_token == "abc.def")
    #expect(response.token_type == "Bearer")
    #expect(response.expires_in == 2592000)
    #expect(response.subject == "apple:001")
}

@Test func deleteAccountResponseDecodes() throws {
    let json = """
    {"deleted":true,"subject":"apple:001"}
    """.data(using: .utf8)!
    let response = try JSONDecoder().decode(BackendAPI.DeleteAccountResponse.self, from: json)
    #expect(response.deleted)
    #expect(response.subject == "apple:001")
}


@Test func forYouPageLayoutUsesPortraitStageOnRegularWidth() {
    #expect(ForYouPageLayout.stageWidth(containerWidth: 390, containerHeight: 844, isRegular: false) == 390)
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1024, containerHeight: 768, isRegular: true) > 430)
    // iPad portrait should no longer be a narrow phone-sized strip:
    // screenshots showed a center card with mostly empty side gutters.
    #expect(ForYouPageLayout.stageWidth(containerWidth: 768, containerHeight: 1024, isRegular: true) > 640)
    // A portrait iPad has enough space for a wide, media-first stage; the
    // screenshot-derived 680pt cap wasted nearly a third of the viewport.
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1024, containerHeight: 1366, isRegular: true) == 820)
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1032, containerHeight: 1243, isRegular: true) > 780)
    // Non-landscape explicit orientation remains conservative; never exceed
    // portrait width/height caps just because a caller passes a wide canvas.
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1366, containerHeight: 1024, isRegular: true) <= 820)
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1024, containerHeight: 768, isRegular: true, isLandscape: true) == 1024)
    #expect(ForYouPageLayout.stageWidth(containerWidth: 1366, containerHeight: 1024, isRegular: true, isLandscape: true) == 1120)
    #expect(ForYouPageLayout.mediaAccessibilityLabel(title: "Rainbow") ==
            "Game artwork or preview for Rainbow. Use Play now to start.")
    #expect(!ForYouPageLayout.mediaAccessibilityLabel(title: "Penguin").contains("Recorded preview"))
    #expect(ForYouPageLayout.mediaAccessibilityLabel(title: "Bobo", hasPreviewMedia: false) ==
            "Gameplay preview not available for Bobo. Use Play now to start.")
    #expect(!ForYouPageLayout.mediaAccessibilityLabel(title: "Bobo", hasPreviewMedia: false)
        .contains("artwork or preview"))
    #expect(ForYouPageLayout.contentMaxWidth(isRegular: true) == 760)
    #expect(ForYouPageLayout.contentMaxWidth(isRegular: false).isInfinite)
}

@Test func forYouPagerShortFlickUsesVerticalMomentumWithoutStealingTaps() {
    // Short deliberate flicks must work even when the finger travels
    // less than the old fixed 80pt threshold.
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 3, height: -45),
        predictedEndTranslation: CGSize(width: 5, height: -160)) == 1)
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: -3, height: 42),
        predictedEndTranslation: CGSize(width: -10, height: 130)) == -1)
    // Slow deliberate drag still pages once.
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 2, height: -91),
        predictedEndTranslation: CGSize(width: 2, height: -94)) == 1)
    // Tap/short tug, diagonal and horizontal gestures cannot page.
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 1, height: -20),
        predictedEndTranslation: CGSize(width: 1, height: -220)) == 0)
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 88, height: -55),
        predictedEndTranslation: CGSize(width: 190, height: -150)) == 0)
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 45, height: -49),
        predictedEndTranslation: CGSize(width: 72, height: -140)) == 0)
    // A reversed or sideways prediction does not turn a tiny tug into a page.
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 2, height: -43),
        predictedEndTranslation: CGSize(width: 1, height: 180)) == 0)
    #expect(ForYouPageLayout.pageOffsetForSwipe(
        translation: CGSize(width: 2, height: -43),
        predictedEndTranslation: CGSize(width: 180, height: -180)) == 0)
}

@Test func socialFeedUsesImmersiveSwipePagerForEveryPopulatedScope() {
    // For You, Following and Friends are all full-screen vertical feeds.
    // Only explicit search uses the compact multi-result card layout.
    for scope in SocialFeedScope.allCases {
        #expect(ForYouPageLayout.shouldShowImmersivePager(
            searchText: "", hasGames: true), "pager unavailable for \(scope.rawValue)")
    }
    #expect(ForYouPageLayout.shouldShowImmersivePager(searchText: "   ", hasGames: true))
    #expect(!ForYouPageLayout.shouldShowImmersivePager(searchText: "penguin", hasGames: true))
    #expect(!ForYouPageLayout.shouldShowImmersivePager(searchText: "", hasGames: false))
}

@Test func failedCursorPagePreservesSwipeFeedAndRequiresExplicitRetry() {
    #expect(ForYouPageLayout.shouldAutoLoadNextPage(
        hasCursor: true, isLoading: false, isLoadingMore: false, hasPaginationError: false))
    #expect(!ForYouPageLayout.shouldAutoLoadNextPage(
        hasCursor: true, isLoading: false, isLoadingMore: false, hasPaginationError: true))
    #expect(!ForYouPageLayout.shouldAutoLoadNextPage(
        hasCursor: true, isLoading: true, isLoadingMore: false, hasPaginationError: false))
    #expect(!ForYouPageLayout.shouldAutoLoadNextPage(
        hasCursor: false, isLoading: false, isLoadingMore: false, hasPaginationError: false))
    #expect(!ForYouPageLayout.shouldAutoLoadNextPage(
        hasCursor: true, isLoading: false, isLoadingMore: true, hasPaginationError: false))
    // Existing cards are still immersive during an unsuccessful refresh.
    #expect(ForYouPageLayout.shouldShowImmersivePager(searchText: "", hasGames: true))
}

@Test func stalePaginationErrorsNeverLeakAcrossSocialFeedScopes() {
    for scope in SocialFeedScope.allCases {
        #expect(ForYouPageLayout.shouldApplyPaginationResult(
            requestedScope: scope, currentScope: scope,
            requestedGeneration: 4, currentGeneration: 4))
        #expect(!ForYouPageLayout.shouldApplyPaginationResult(
            requestedScope: scope, currentScope: scope,
            requestedGeneration: 3, currentGeneration: 4))
        for otherScope in SocialFeedScope.allCases where otherScope != scope {
            #expect(!ForYouPageLayout.shouldApplyPaginationResult(
                requestedScope: scope, currentScope: otherScope,
                requestedGeneration: 4, currentGeneration: 4))
        }
    }
}

@Test func playNextRetainsOriginatingSocialScopeInsteadOfOpeningForYou() {
    for scope in SocialFeedScope.allCases {
        let destination = ForYouPageLayout.contextAfterPlayingNext(
            currentScope: scope, nextGameID: "game-next")
        #expect(destination.scope == scope, "Play Next changed the originating \(scope.rawValue) feed")
        #expect(destination.searchText.isEmpty, "Play Next must reveal the target card")
        #expect(destination.selectedGameID == "game-next")
    }
}

@Test func forYouPagerSelectionReconcilesRefreshAndPaginationChanges() {
    #expect(ForYouPageLayout.reconciledSelection(currentID: "game-2", availableIDs: ["game-1", "game-2"]) == "game-2")
    #expect(ForYouPageLayout.reconciledSelection(currentID: "removed-game", availableIDs: ["game-3", "game-4"]) == "game-3")
    #expect(ForYouPageLayout.reconciledSelection(currentID: nil, availableIDs: ["game-5"]) == "game-5")
    #expect(ForYouPageLayout.reconciledSelection(currentID: "game-5", availableIDs: []) == nil)
}

@Test func forYouPagerTracksImpressionsOnlyAfterPageSettles() {
    #expect(ForYouPageLayout.impressionMinimumDwellMilliseconds == 700)
    #expect(!ForYouPageLayout.shouldTrackImpression(isSettled: false))
    #expect(!ForYouPageLayout.shouldTrackImpression(isSettled: false, dwellMilliseconds: 10_000))
    #expect(!ForYouPageLayout.shouldTrackImpression(isSettled: true, dwellMilliseconds: 699))
    #expect(ForYouPageLayout.shouldTrackImpression(isSettled: true, dwellMilliseconds: 700))
    #expect(ForYouPageLayout.shouldTrackImpression(isSettled: true, dwellMilliseconds: 1_500))
}



@Test func playerStageLayoutUsesFullWidthOnPhoneAndPortraitStageOnIPad() {
    #expect(PlayerStageLayout.width(containerWidth: 390, containerHeight: 844, isRegular: false) == 390)
    #expect(PlayerStageLayout.width(containerWidth: 1024, containerHeight: 768, isRegular: true) == 432)
    #expect(PlayerStageLayout.width(containerWidth: 768, containerHeight: 1024, isRegular: true) == 560)
}


@MainActor @Test func playerURLRejectsEmptyGameIDAndNormalizesUnsupportedQuality() {
    #expect(PlayerWebViewPool.playerURL(gameID: "   ") == nil)

    #expect(PlayerWebViewPool.playerURL(gameID: " game-1 ", quality: "ultra") == nil)
    let url = PlayerWebViewPool.playerURL(gameID: "game-1", quality: "ultra")
    #expect(url != nil)
    guard let url else { return }
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    let values = Dictionary(uniqueKeysWithValues: query.compactMap { item in
        item.value.map { (item.name, $0) }
    })
    #expect(values["game"] == "game-1")
    #expect(values["quality"] == "low" || values["quality"] == "high")
    #expect(values["quality"] != "ultra")
}


@MainActor @Test func canonicalPublishedGameIDsFencePlayerURLAndPrewarmLease() {
    let validIDs = ["game-1", "A_Z09", "_", "x" + String(repeating: "a", count: 127)]
    for id in validIDs {
        #expect(PlayerPublishedGameIDPolicy.valid(id))
        guard let url = PlayerWebViewPool.playerURL(gameID: id, quality: "low") else {
            Issue.record("Valid exact game ID did not form a native player URL")
            continue
        }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        #expect(components?.path == "/player")
        let gameItems = components?.queryItems?.filter({ $0.name == "game" }) ?? []
        #expect(gameItems.count == 1)
        #expect(gameItems.first?.value == id)
    }
    let hostileIDs = [
        "", " ", " game-1 ", ".", "..", "a/b", "a?b", "a%b", "a#b",
        "a+b", "a\\b", "tab\\t", "line\\n", "emoji🤖", "é",
        String(repeating: "x", count: 129),
        String(repeating: "x", count: 4_096)
    ]
    for id in hostileIDs {
        #expect(!PlayerPublishedGameIDPolicy.valid(id))
        #expect(PlayerWebViewPool.playerURL(gameID: id, quality: "high") == nil)
    }
    for attempt in 1...160 {
        let hostile = "game/" + String(attempt)
        #expect(!PlayerPublishedGameIDPolicy.valid(hostile))
        #expect(PlayerWebViewPool.playerURL(gameID: hostile) == nil)
    }
    let nonce = String(repeating: "a", count: 32)
    let legitimate = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "game-1",
        playerURL: URL(string: "https://games.example.test/player?game=game-1")!,
        documentNonce: nonce, credentialFingerprint: "scope-1",
        runtimeSessionID: "session-1"
    )
    let forged = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "bad/id",
        playerURL: URL(string: "https://games.example.test/player?game=bad%2Fid")!,
        documentNonce: nonce, credentialFingerprint: "scope-1",
        runtimeSessionID: "session-1"
    )
    #expect(legitimate.isValid)
    #expect(!forged.isValid)
    #expect(!PlayerLoadRetryPolicy.shouldOfferManualRetry(category: .invalidPackage))
}

@Test func playerLoadFailuresUseSafeActionableMessages() {
    let timeout = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
    let malformedPackage = NSError(domain: "GamePackage", code: 1)

    #expect(PlayerLoadFailure.category(for: timeout) == .network)
    #expect(PlayerLoadFailure.userMessage(for: timeout) == "Check your connection and try again.")
    #expect(PlayerLoadFailure.category(for: malformedPackage) == .unknown)
    #expect(PlayerLoadFailure.userMessage(for: malformedPackage) == "The player couldn't load this game.")
    #expect(!PlayerLoadFailure.userMessage(for: malformedPackage).contains("GamePackage"))
}


@Test func playerNavigationFailureIsReportedOnlyOncePerAttempt() {
    var gate = PlayerNavigationFailureGate()
    #expect(gate.shouldReportFailure())
    #expect(!gate.shouldReportFailure())

    gate.beginNavigation()
    #expect(gate.shouldReportFailure())
    #expect(!gate.shouldReportFailure())
}

@Test func playerPrewarmDoesNotCacheHTTPErrorPages() {
    #expect(PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: 200))
    #expect(PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: 304))
    #expect(!PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: 400))
    #expect(!PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: 404))
    #expect(!PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: 503))
}

/// #691: both genuine WKNavigationResponse delegates consume this single
/// pure status gate; Swift sample values are not synthetic published games.
@MainActor @Test func nativeMainDocumentRejectsNonfinalHTTPResponsesAtAllBoundaries() {
    for status in 100...599 {
        let expected = (200...299).contains(status) || status == 304
        #expect(PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: status) == expected)
        #expect(PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: status) == expected)
    }
    for status in [Int.min, -9999, -1, 0, 1, 99, 600, 999, Int.max] {
        #expect(!PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: status))
        #expect(!PlayerPrewarmResponsePolicy.shouldCacheResponse(statusCode: status))
    }
    for status in [200, 201, 204, 206, 299, 304] {
        #expect(PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: status))
    }
    for status in [100, 101, 103, 199, 300, 301, 302, 303, 305, 307, 308, 399, 401, 403, 404, 426, 503] {
        #expect(!PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: status))
    }
    // Additional 160 invalid negative/out-of-range values guard extensions.
    for delta in 0..<160 {
        #expect(!PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: -1 - delta))
        #expect(!PlayerMainDocumentHTTPPolicy.permitsMainDocument(statusCode: 600 + delta))
    }
}

@Test func playerHTTPFailuresDistinguishRetryableServerErrorsFromPermanentErrors() {
    for status in [408, 425, 429, 500, 502, 503, 504] {
        let error = PlayerLoadFailure.httpError(statusCode: status)
        #expect(PlayerLoadFailure.category(for: error) == .network)
        #expect(PlayerLoadFailure.userMessage(for: error) == "Check your connection and try again.")
    }
    #expect(PlayerLoadFailure.category(for: PlayerLoadFailure.httpError(statusCode: 404)) == .unavailable)
    #expect(PlayerLoadFailure.category(for: PlayerLoadFailure.httpError(statusCode: 426)) == .incompatible)
}

@Test func playerWebContentTerminationRecoveryIsBounded() {
    #expect(PlayerWebContentTerminationPolicy.shouldAutomaticallyReload(completedReloads: 0))
    #expect(PlayerWebContentTerminationPolicy.shouldAutomaticallyReload(completedReloads: 1))
    #expect(!PlayerWebContentTerminationPolicy.shouldAutomaticallyReload(completedReloads: 2))
    #expect(!PlayerWebContentTerminationPolicy.shouldAutomaticallyReload(completedReloads: 3))
    #expect(!PlayerWebContentTerminationPolicy.shouldAutomaticallyReload(completedReloads: -1))
    #expect(PlayerWebContentTerminationPolicy.repeatedTerminationMessage.contains("Close and reopen the game"))
}


@Test func playerHTTPErrorCategoryMatrixCoversRecoveryContracts() {
    let cases: [(status: Int, category: PlayerLoadFailure.Category, action: String)] = [
        (400, .invalidPackage, "resource limits"),
        (401, .accessDenied, "sign in again"),
        (403, .accessDenied, "sign in again"),
        (404, .unavailable, "Return to the feed"),
        (409, .invalidPackage, "resource limits"),
        (410, .unavailable, "Return to the feed"),
        (413, .invalidPackage, "resource limits"),
        (422, .invalidPackage, "resource limits"),
        (408, .network, "try again"),
        (425, .network, "try again"),
        (429, .network, "try again"),
        (500, .network, "try again"),
        (502, .network, "try again"),
        (503, .network, "try again"),
        (504, .network, "try again"),
        (426, .incompatible, "Update the app")
    ]

    for item in cases {
        let error = PlayerLoadFailure.httpError(statusCode: item.status)
        #expect(PlayerLoadFailure.category(for: error) == item.category)
        #expect(PlayerLoadFailure.userMessage(for: error).contains(item.action))
    }

    let unexpected = PlayerLoadFailure.httpError(statusCode: 418)
    #expect(PlayerLoadFailure.category(for: unexpected) == .unknown)
    #expect(PlayerLoadFailure.userMessage(for: unexpected) == "The player couldn't load this game.")
}


@Test func playableExpressionRejectsDuplicateClaimIdentifiersAcrossCategories() throws {
    let json = """
    {
      "schemaVersion":"1.0",
      "status":"draft",
      "source":{"type":"text","reference":"source-ref"},
      "creator":{"ownerId":"creator-1","consent":true,"visibility":"private"},
      "mode":"what_if",
      "generation":{"seed":1},
      "interpretation":{
        "preserved":[{"id":"same","text":"castle","confidence":0.9}],
        "invented":[{"id":"same","text":"moon","confidence":0.7}]
      }
    }
    """.data(using: .utf8)!
    let expression = try JSONDecoder().decode(PlayableExpression.self, from: json)
    #expect(expression.validationError() == "Interpretation claim identifiers must be unique.")
}


@Test func previewPlaybackFailureReturnsToPoster() {
    #expect(FeedPreviewPolicy.shouldStopOnFailure(.failed))
    #expect(!FeedPreviewPolicy.shouldStopOnFailure(.readyToPlay))
    #expect(!FeedPreviewPolicy.shouldStopOnFailure(.unknown))
}


@Test func sourceUploadRequiresAnImageAndExplicitCreatorConsent() {
    #expect(!PlayableExpression.canSubmitSource(hasImage: false, hasConsent: false))
    #expect(!PlayableExpression.canSubmitSource(hasImage: true, hasConsent: false))
    #expect(!PlayableExpression.canSubmitSource(hasImage: false, hasConsent: true))
    #expect(PlayableExpression.canSubmitSource(hasImage: true, hasConsent: true))
}


@Test func publicPublishingRequiresSeparateConsentAndRejectsDuplicateSubmission() {
    #expect(!PlayableExpression.canPublishPublicly(hasConsent: false, isPublishing: false))
    #expect(!PlayableExpression.canPublishPublicly(hasConsent: true, isPublishing: true))
    #expect(PlayableExpression.canPublishPublicly(hasConsent: true, isPublishing: false))
}

@Test func feedPreviewPathsResolveToBackendBeforeMediaLoading() throws {
    let data = """
    {"games":[{"game_id":"poster-game","title":"A drawing","preview_poster_url":"/v1/games/poster-game/previews/1/poster.png"}]}
    """.data(using: .utf8)!
    let response = try JSONDecoder().decode(FeedResponse.self, from: data)
    #expect(response.games[0].previewPosterURL == BackendConfig.baseURL.absoluteString + "/v1/games/poster-game/previews/1/poster.png")
    #expect(FeedGame.resolvePreviewURL("/v1/games/game/clip.mp4") == BackendConfig.baseURL.absoluteString + "/v1/games/game/clip.mp4")
    #expect(FeedGame.resolvePreviewURL("https://cdn.example.test/poster.png") == "https://cdn.example.test/poster.png")
    #expect(FeedGame.resolvePreviewURL("javascript:alert(1)") == nil)
    #expect(FeedGame.resolvePreviewURL("http://insecure.example.test/poster.png") == nil)
    #expect(FeedGame.resolvePreviewURL(nil) == nil)
}

@Test func feedOrientationIsCarriedThroughCardsAndCache() throws {
    let json = """
    {"games":[{"game_id":"penguin","title":"Penguin"}],"cards":[{"game_id":"penguin","title":"Penguin","orientation":"portrait","creator":{"id":"creator"},"preview":{},"viewer":{"liked":false,"saved":false,"following":false}}]}
    """.data(using: .utf8)!
    let response = try JSONDecoder().decode(FeedResponse.self, from: json)
    #expect(response.games[0].orientation == "portrait")
    #expect(response.games[0].orientationLabel == "Portrait game")
    let cached = try JSONDecoder().decode(FeedResponse.self, from: JSONEncoder().encode(response))
    #expect(cached.games[0].orientation == "portrait")
    let legacy = try JSONDecoder().decode(FeedGame.self, from: Data("{\"game_id\":\"old\",\"title\":\"Old\"}".utf8))
    #expect(legacy.orientationLabel == nil)
    let canonical = try JSONDecoder().decode(FeedGame.self, from: Data("{\"game_id\":\"old\",\"title\":\"Old\",\"game_ir\":{\"game\":{\"orientation\":\"landscape\"}}}".utf8))
    #expect(canonical.orientationLabel == "Landscape game")
}

@Test func nativeRuntimeRejectsUnboundedOrMalformedFirstRenderMetrics() {
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(0) == 0)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(16) == 16)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(3_600_000) == 3_600_000)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(-1) == nil)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(3_600_001) == nil)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS("16") == nil)
    #expect(PlayerRuntimeMetricPolicy.firstSceneRenderSubmitMS(nil) == nil)
}

@Test func playerPrewarmHandoffCannotLoseCompletionOrReviveDetachedGame() {
    // The handoff observer must be armed. Even then, only an active
    // sheet with completed loading and no terminal callback can reload.
    for isActive in [false, true] {
        for stillLoading in [false, true] {
            for hasObservedTerminalNavigation in [false, true] {
                for recoveryArmed in [false, true] {
                    let shouldRecover = PlayerPrewarmHandoffPolicy.shouldRecoverUnobservedFinish(
                        isActive: isActive,
                        stillLoading: stillLoading,
                        hasObservedTerminalNavigation: hasObservedTerminalNavigation,
                        recoveryArmed: recoveryArmed
                    )
                    #expect(shouldRecover == (
                        recoveryArmed && isActive && !stillLoading && !hasObservedTerminalNavigation
                    ))
                }
            }
        }
    }
}

@Test func nativeMainFrameNavigationAllowsOnlyOwnedGameDocument() {
    let expected = URL(string: "https://game.example.test/player?game=one&quality=low&presentation=play")!
    let otherGame = URL(string: "https://game.example.test/player?game=two&quality=low&presentation=play")!
    let otherQuality = URL(string: "https://game.example.test/player?game=one&quality=high&presentation=play")!
    let remote = URL(string: "https://attacker.example.test/player?game=one&quality=low&presentation=play")!
    let downgraded = URL(string: "http://game.example.test/player?game=one&quality=low&presentation=play")!
    let blank = URL(string: "about:blank")!

    func allows(_ url: URL?, expected target: URL? = expected,
                main: Bool = true, disposing: Bool = false) -> Bool {
        PlayerMainFrameNavigationPolicy.shouldAllow(
            requestURL: url, expectedURL: target,
            isMainFrame: main, isDisposing: disposing
        )
    }

    #expect(allows(expected))
    #expect(!allows(otherGame))
    #expect(!allows(otherQuality))
    #expect(!allows(remote))
    #expect(!allows(downgraded))
    #expect(!allows(nil))
    #expect(!allows(blank))
    #expect(!allows(expected, expected: nil))
    // A blank navigation is permitted only to tear down the pooled view.
    #expect(allows(blank, expected: nil, disposing: true))
    #expect(!allows(remote, expected: nil, disposing: true))
    // Images/iframes are governed by WebKit origin/CSP, not this main-frame gate.
    #expect(allows(remote, main: false))
}

@Test func firstAcceptedRuntimeInputStartsSessionExactlyOnce() {
    var gate = PlayerFirstInputGate()
    #expect(gate.accepted == false)
    // Swift Testing expectation macros wrap operands in immutable closures:
    // evaluate every mutating state-machine transition *before* #expect.
    let missing = gate.accept(milliseconds: nil)
    let negative = gate.accept(milliseconds: -1)
    let excessive = gate.accept(milliseconds: 86_400_001)
    #expect(missing == false)
    #expect(negative == false)
    #expect(excessive == false)
    let first = gate.accept(milliseconds: 0)
    #expect(first == true)
    #expect(gate.accepted == true)
    let duplicate = gate.accept(milliseconds: 16)
    let later = gate.accept(milliseconds: 86_400_000)
    #expect(duplicate == false)
    #expect(later == false)
}

@Test func firstInputGateAcceptsMaximumValidDuration() {
    var gate = PlayerFirstInputGate()
    let first = gate.accept(milliseconds: 86_400_000)
    let duplicate = gate.accept(milliseconds: 86_400_000)
    #expect(first == true)
    #expect(duplicate == false)
}

@Test func speculativePlayerPrewarmExpiresOnlyIfUnattachedAndNotSuperseded() {
    #expect(PlayerPrewarmBudgetPolicy.expiryNanoseconds == 15_000_000_000)
    #expect(PlayerPrewarmBudgetPolicy.shouldExpire(
        isAttached: false, scheduledEpoch: 8, currentEpoch: 8
    ))
    #expect(!PlayerPrewarmBudgetPolicy.shouldExpire(
        isAttached: true, scheduledEpoch: 8, currentEpoch: 8
    ))
    #expect(!PlayerPrewarmBudgetPolicy.shouldExpire(
        isAttached: false, scheduledEpoch: 8, currentEpoch: 9
    ))
    #expect(!PlayerPrewarmBudgetPolicy.shouldExpire(
        isAttached: true, scheduledEpoch: 8, currentEpoch: 9
    ))
}

@Test func playerAttachmentLeaseRejectsStaleCoordinatorDismantle() {
    func owns(_ pooled: Bool, _ attached: Bool,
              _ expected: UInt64, _ current: UInt64) -> Bool {
        PlayerAttachmentLeasePolicy.mayRecycle(
            isCurrentPooledView: pooled,
            isAttached: attached,
            expectedLease: expected,
            currentLease: current
        )
    }
    // Normal close of the currently attached game may recycle its WebView.
    #expect(owns(true, true, 1, 1))
    #expect(owns(true, true, 100, 100))
    // A retry may mount a new Coordinator before SwiftUI dismantles
    // the previous one, even when they temporarily share the SAME view.
    #expect(!owns(true, true, 1, 2))
    #expect(!owns(true, true, 2, 3))
    // A former lease must not remove a successor's script message handler
    // or blank its active WebKit navigation.
    #expect(!owns(false, true, 2, 2))
    #expect(!owns(true, false, 2, 2))
    #expect(!owns(true, true, 0, 0))
    #expect(!owns(true, true, 0, 1))
    #expect(!owns(true, true, 3, 2))
    // Account replacement/recycle invalidates the old pool owner.
    #expect(!owns(false, false, 1, 1))
}

@Test func prewarmCompletionCannotMarkOldOrSessionRevokedViewLoaded() {
    let original = URL(string: "https://example.test/player?game=sky&quality=high")!
    let same = URL(string: "https://example.test/player?game=sky&quality=high")!
    let alternateQuality = URL(string: "https://example.test/player?game=sky&quality=low")!
    let otherGame = URL(string: "https://example.test/player?game=other&quality=high")!
    func accepts(_ current: Bool, _ expected: URL?, _ actual: URL?) -> Bool {
        PlayerPrewarmCompletionPolicy.shouldRecordLoaded(
            isCurrentPooledView: current, expectedURL: expected, actualURL: actual
        )
    }
    // A canonical current WebView can finish prewarming or finish after its
    // delegate has transferred to the interactive player.
    #expect(accepts(true, original, same))
    // Credential rotation drops ownership even if the new game URL is
    // textually identical to the old view's URL.
    #expect(!accepts(false, original, same))
    #expect(!accepts(false, otherGame, otherGame))
    // A different quality/replaced game must not poison loadedURL.
    #expect(!accepts(true, original, alternateQuality))
    #expect(!accepts(true, original, otherGame))
    // Explicit recycle / invalidation sets currentURL=nil; not loaded.
    #expect(!accepts(true, nil, same))
    #expect(!accepts(true, original, nil))
    #expect(!accepts(false, nil, nil))
}

@Test func playerSessionCacheIsBoundToOneCredentialFingerprint() {
    #expect(!PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: nil, currentFingerprint: "anonymous"
    ))
    #expect(!PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "session-A", currentFingerprint: "session-A"
    ))
    #expect(PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "session-A", currentFingerprint: "session-B"
    ))
    #expect(PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "session-A", currentFingerprint: "anonymous"
    ))
    #expect(PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "anonymous", currentFingerprint: "session-B"
    ))
}

// Owner-project data is private; a changed credential invalidates in-flight
// results even when the server subject and UI owner ID have not changed.
@Test func creatorStudioRejectsStaleOwnerAndRotatedSessionResponses() {
    func allowed(_ originalOwner: String, _ currentOwner: String,
                 _ originalToken: String?, _ currentToken: String?,
                 _ originalRevision: Int = 5, _ currentRevision: Int = 5) -> Bool {
        CreatorStudioRequestPolicy.canApply(
            startedRevision: originalRevision, currentRevision: currentRevision,
            startedOwner: originalOwner, currentOwner: currentOwner,
            startedToken: originalToken, currentToken: currentToken)
    }
    #expect(allowed("owner-A", "owner-A", "token-A", "token-A"))
    #expect(!allowed("owner-A", "owner-A", "token-A", "token-B"))
    #expect(!allowed("owner-A", "owner-B", "token-A", "token-B"))
    #expect(!allowed("owner-A", "", "token-A", nil))
    #expect(!allowed("owner-A", "owner-A", "token-A", "token-A", 5, 6))
    #expect(!allowed("owner-A", "owner-A", nil, "token-A"))
    #expect(!allowed("", "", nil, nil))
}

@Test func playerNativeSheetRejectsStaleAndRevokedEpochCallbacks() {
    #expect(PlayerLaunchCallbackGate.accepts(
        expectedEpoch: 0, currentEpoch: 0, sessionRevoked: false
    ))
    #expect(PlayerLaunchCallbackGate.accepts(
        expectedEpoch: 3, currentEpoch: 3, sessionRevoked: false
    ))
    #expect(!PlayerLaunchCallbackGate.accepts(
        expectedEpoch: 2, currentEpoch: 3, sessionRevoked: false
    ))
    #expect(!PlayerLaunchCallbackGate.accepts(
        expectedEpoch: 4, currentEpoch: 3, sessionRevoked: false
    ))
    #expect(!PlayerLaunchCallbackGate.accepts(
        expectedEpoch: 3, currentEpoch: 3, sessionRevoked: true
    ))
    #expect(!PlayerLaunchCallbackGate.accepts(
        expectedEpoch: -1, currentEpoch: -1, sessionRevoked: false
    ))
}


@Test func delayedPosterAndLoadingHintCannotMutateRetiredPlayerAttempt() {
    let fade = PlayerTransientPresentationPolicy.mayFinishPosterFade
    let hint = PlayerTransientPresentationPolicy.mayShowSlowLoadHint
    // Fresh, successful navigation can finish its poster fade, not show a
    // loading hint; active loading has the inverse permissions.
    #expect(fade(4, 4, false, false, false))
    #expect(!hint(4, 4, false, false, false))
    #expect(hint(4, 4, false, true, false))
    #expect(!fade(4, 4, false, true, false))
    // Earlier scheduled timer, later retry (or identity switch) must never
    // touch the active sheet's poster or slow-hint state.
    for (expected, current, revoked, loading, hasError) in [
        (3, 4, false, false, false),
        (3, 4, false, true, false),
        (5, 4, false, false, false),
        (4, 4, true, false, false),
        (4, 4, true, true, false),
        (4, 4, false, true, true),
        (4, 4, false, false, true),
        (-1, 4, false, false, false),
    ] {
        #expect(!fade(expected, current, revoked, loading, hasError))
        #expect(!hint(expected, current, revoked, loading, hasError))
    }
}

@Test func runtimeMetricSequenceGateIsBoundedMonotonicAndKindAllowlisted() {
    var gate = PlayerRuntimeMetricSequenceGate()
    let firstRender = gate.accept(metric: "first_scene_render_submit", sequence: 1)
    let duplicateRender = gate.accept(metric: "first_scene_render_submit", sequence: 1)
    let newerRender = gate.accept(metric: "first_scene_render_submit", sequence: 5)
    let oldRender = gate.accept(metric: "first_scene_render_submit", sequence: 3)
    let independentInput = gate.accept(metric: "first_input", sequence: 2)
    let firstWindow = gate.accept(metric: "perf_window", sequence: 8)
    let invalidKind = gate.accept(metric: "unbounded_custom_metric", sequence: 10)
    let invalidLow = gate.accept(metric: "perf_window", sequence: -1)
    let invalidHigh = gate.accept(metric: "perf_window", sequence: 100_001)
    #expect(firstRender)
    #expect(!duplicateRender)
    #expect(newerRender)
    #expect(!oldRender)
    #expect(independentInput)
    #expect(firstWindow)
    #expect(!invalidKind)
    #expect(!invalidLow)
    #expect(!invalidHigh)
    #expect(gate.highestSequenceByMetric.count == 3)
    #expect(gate.highestSequenceByMetric["first_scene_render_submit"] == 5)
    #expect(gate.highestSequenceByMetric["first_input"] == 2)
    #expect(gate.highestSequenceByMetric["perf_window"] == 8)
    gate.reset()
    #expect(gate.highestSequenceByMetric.isEmpty)
    let freshSession = gate.accept(metric: "first_scene_render_submit", sequence: 1)
    #expect(freshSession)
}

@Test func firstSceneRenderSubmissionGateAcceptsOneValidMilestoneOnly() {
    var gate = PlayerFirstSceneRenderSubmissionGate()
    let missing = gate.accept(milliseconds: nil)
    let negative = gate.accept(milliseconds: -1)
    let excessive = gate.accept(milliseconds: 3_600_001)
    let first = gate.accept(milliseconds: 0)
    let repeatedNewSequence = gate.accept(milliseconds: 50)
    #expect(!missing)
    #expect(!negative)
    #expect(!excessive)
    #expect(first)
    #expect(!repeatedNewSequence)
    #expect(gate.accepted)

    var boundary = PlayerFirstSceneRenderSubmissionGate()
    let maximum = boundary.accept(milliseconds: 3_600_000)
    #expect(maximum)
    #expect(boundary.accepted)
}



@Test func playerMemoryPressureEvictsOnlyUnattachedSpeculativePrewarm() {
    // Delayed notification callbacks must observe current pool ownership.
    // An active game is never interrupted even if it reuses a warmed view.
    func mayEvict(_ attached: Bool, _ hasView: Bool) -> Bool {
        PlayerPrewarmMemoryPressurePolicy.shouldDiscard(
            isAttached: attached, hasPooledView: hasView
        )
    }
    #expect(mayEvict(false, true))
    #expect(!mayEvict(true, true))
    #expect(!mayEvict(false, false))
    #expect(!mayEvict(true, false))
}


@MainActor
@Test func playerWebKitSessionStoresAreNonPersistentAndDistinct() {
    // A player-only cold/warm game never uses the app's default disk store.
    // Different Keychain credential epochs allocate different data stores.
    let first = PlayerWebKitSessionStoragePolicy.newSessionStore()
    let second = PlayerWebKitSessionStoragePolicy.newSessionStore()
    #expect(!first.isPersistent)
    #expect(!second.isPersistent)
    #expect(first !== second)

    let process = WKProcessPool()
    let configuration = PlayerWebKitSessionStoragePolicy.configuration(
        processPool: process, dataStore: first
    )
    #expect(configuration.websiteDataStore === first)
    #expect(!configuration.websiteDataStore.isPersistent)
    #expect(configuration.processPool === process)
    #expect(PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "prior-user", currentFingerprint: "next-user"
    ))
    #expect(!PlayerSessionCachePolicy.shouldPurge(
        cachedFingerprint: "same-user", currentFingerprint: "same-user"
    ))
}

// Saved games are owner-private even when the UI also has on-device recent
// entries. No response from the old user or an old retry may restore titles.
@Test func arcadePulseLibrarySavedResponsesAreAccountBound() {
    func accepted(_ startedOwner: String, _ currentOwner: String,
                  _ startedToken: String?, _ currentToken: String?,
                  _ startedRevision: Int = 9, _ currentRevision: Int = 9) -> Bool {
        LibrarySavedRequestPolicy.canApply(
            startedRevision: startedRevision, currentRevision: currentRevision,
            startedOwner: startedOwner, currentOwner: currentOwner,
            startedToken: startedToken, currentToken: currentToken)
    }
    #expect(accepted("A", "A", "credential-A", "credential-A"))
    #expect(!accepted("A", "B", "credential-A", "credential-B"))
    #expect(!accepted("A", "", "credential-A", nil))
    #expect(!accepted("A", "A", "credential-A", "credential-new"))
    #expect(!accepted("A", "A", "credential-A", "credential-A", 9, 10))
    #expect(!accepted("", "", nil, nil))
    #expect(!accepted("A", "A", nil, nil))
    #expect(!accepted("A", "A", nil, "credential-A"))

    // Defensive render gate also protects views that were offscreen when
    // the account-switch notification was sent.
    let firstCredential = LibrarySavedRequestPolicy.digest("bearer-A")
    let rotatedCredential = LibrarySavedRequestPolicy.digest("bearer-rotated")
    let sameCredential = LibrarySavedRequestPolicy.digest("bearer-A")
    func visible(_ storedOwner: String?, _ currentOwner: String,
                 _ storedDigest: Data?, _ currentDigest: Data?) -> Bool {
        LibrarySavedRequestPolicy.canDisplay(
            loadedOwner: storedOwner, currentOwner: currentOwner,
            loadedSessionDigest: storedDigest, currentSessionDigest: currentDigest
        )
    }
    #expect(visible("A", "A", firstCredential, sameCredential))
    #expect(!visible("A", "B", firstCredential, sameCredential))
    #expect(!visible("A", "", firstCredential, sameCredential))
    #expect(!visible(nil, "A", firstCredential, sameCredential))
    #expect(!visible("A", "A", firstCredential, rotatedCredential))
    #expect(!visible("A", "A", nil, sameCredential))
    #expect(!visible("A", "A", firstCredential, nil))
    #expect(LibrarySavedRequestPolicy.digest(nil) == nil)
}


// Previously a single UserDefaults key persisted published and possibly
// restricted-scope feed titles across every account on the device. New
// storage keys are deterministic per subject, and the old unscoped list is
// discarded rather than migrated to whichever account logs in first.
@Test func arcadePulseRecentHistoryNeverLeaksAcrossAccounts() {
    let guest = RecentGames.storageKey(for: "")
    let ownerA = RecentGames.storageKey(for: "private-owner-A")
    let ownerB = RecentGames.storageKey(for: "private-owner-B")
    #expect(guest != ownerA)
    #expect(guest != ownerB)
    #expect(ownerA != ownerB)
    #expect(ownerA == RecentGames.storageKey(for: "private-owner-A"))
    #expect(!ownerA.contains("private-owner-A"))
    #expect(!ownerB.contains("private-owner-B"))
    #expect(ownerA != RecentGames.legacyKey)
    #expect(guest != RecentGames.legacyKey)

    let suite = "hephaestus.recent-history-privacy-tests"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create an isolated UserDefaults test suite")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let legacy = Data("previous account's private game title".utf8)
    defaults.set(legacy, forKey: RecentGames.legacyKey)
    let ownerAHistory = [RecentGame(gameID: "private-game-A", title: "Owner A's private title")]
    let ownerBHistory = [RecentGame(gameID: "public-game-B", title: "Owner B's recent game")]
    defaults.set(try? JSONEncoder().encode(ownerAHistory), forKey: ownerA)
    defaults.set(try? JSONEncoder().encode(ownerBHistory), forKey: ownerB)
    #expect(RecentGames.load(for: "private-owner-A", defaults: defaults).map(\.gameID) == ["private-game-A"])
    #expect(RecentGames.load(for: "private-owner-B", defaults: defaults).map(\.gameID) == ["public-game-B"])
    #expect(RecentGames.load(for: "", defaults: defaults).isEmpty)
    // The actual load path purges old unscoped history instead of gifting
    // its game title to the first account that opens Library after update.
    #expect(defaults.data(forKey: RecentGames.legacyKey) == nil)
    #expect(defaults.data(forKey: ownerA) != nil)
    #expect(defaults.data(forKey: ownerB) != nil)

    // A login/logout boundary also retires anonymous history, preserving
    // authenticated account shelves.
    defaults.set(try? JSONEncoder().encode(ownerBHistory), forKey: guest)
    #expect(RecentGames.load(for: "", defaults: defaults).count == 1)
    RecentGames.clearGuestHistory(defaults: defaults)
    #expect(RecentGames.load(for: "", defaults: defaults).isEmpty)
    #expect(RecentGames.load(for: "private-owner-A", defaults: defaults).count == 1)
    #expect(RecentGames.load(for: "private-owner-B", defaults: defaults).count == 1)
}

// A live HTTPS outage is a real error; it must produce a legible recovery
// explanation rather than raw TLS/certificate jargon or fabricated feed cards.
@Test func arcadePulsePaginationErrorCopyIsTruthfulAndPrivacySafe() {
    let internalError = NSError(
        domain: "https://private.service.internal/player?token=hidden",
        code: 503,
        userInfo: [
            NSLocalizedDescriptionKey:
                "https://private.service.internal/player?token=hidden bearer secret"
        ]
    )
    let generic = FeedErrorPresentation.paginationMessage(for: internalError)
    #expect(generic.hasPrefix("Couldn't load more games."))
    #expect(generic.localizedCaseInsensitiveContains("try again"))
    #expect(!generic.contains("private.service.internal"))
    #expect(!generic.contains("bearer"))
    #expect(!generic.contains("hidden"))
    #expect(!generic.contains("503"))

    let offline = FeedErrorPresentation.paginationMessage(
        for: URLError(.notConnectedToInternet))
    #expect(offline.localizedCaseInsensitiveContains("offline"))
    let tls = FeedErrorPresentation.paginationMessage(
        for: URLError(.secureConnectionFailed))
    #expect(tls.contains("secure connection"))
    #expect(!tls.localizedCaseInsensitiveContains("certificate"))
    let timeout = FeedErrorPresentation.paginationMessage(for: URLError(.timedOut))
    #expect(timeout.contains("taking too long"))
    #expect(timeout.localizedCaseInsensitiveContains("try again"))
}

@Test func arcadePulseFeedFailureCopyIsActionableAndTruthful() {
    let secure = FeedErrorPresentation.message(for: URLError(.secureConnectionFailed))
    #expect(secure.contains("secure connection"))
    #expect(!secure.localizedCaseInsensitiveContains("TLS"))
    #expect(!secure.localizedCaseInsensitiveContains("certificate"))
    #expect(FeedErrorPresentation.message(for: URLError(.serverCertificateUntrusted)) == secure)

    let offline = FeedErrorPresentation.message(for: URLError(.notConnectedToInternet))
    #expect(offline.localizedCaseInsensitiveContains("offline"))
    #expect(FeedErrorPresentation.message(for: URLError(.networkConnectionLost)) == offline)

    let timeout = FeedErrorPresentation.message(for: URLError(.timedOut))
    #expect(timeout.localizedCaseInsensitiveContains("try again"))

    let unexpected = FeedErrorPresentation.message(for: NSError(domain: "other", code: 500))
    #expect(unexpected.contains("isn't available"))
    #expect(!unexpected.localizedCaseInsensitiveContains("NSError"))
}

@Test func productionHostLifecycleTransitionsKeepMilestonesDistinct() {
    var lifecycle = PlayerHostLaunchReducer()
    #expect(lifecycle.phase == .navigating)
    #expect(lifecycle.isAttached)
    #expect(!lifecycle.observedTerminalNavigation)

    let htmlLoaded = lifecycle.navigationFinished()
    #expect(htmlLoaded)
    #expect(lifecycle.phase == .documentLoaded)
    #expect(lifecycle.observedTerminalNavigation)
    // Navigation finish is NOT proof of a rendered frame or interaction.
    let sceneSubmitted = lifecycle.sceneSubmitted()
    #expect(sceneSubmitted)
    #expect(lifecycle.phase == .sceneSubmitted)
    let inputAccepted = lifecycle.firstInput(milliseconds: 120)
    #expect(inputAccepted)
    #expect(lifecycle.phase == .interactive)
    let duplicateFinish = lifecycle.navigationFinished()
    let duplicateScene = lifecycle.sceneSubmitted()
    let duplicateInput = lifecycle.firstInput(milliseconds: 200)
    #expect(!duplicateFinish)
    #expect(!duplicateScene)
    #expect(!duplicateInput)
    #expect(lifecycle.phase == .interactive)
    lifecycle.detach()
    #expect(lifecycle.phase == .detached)
    #expect(!lifecycle.permitsRuntimeEvents)
    let staleFinish = lifecycle.navigationFinished()
    let staleInput = lifecycle.firstInput(milliseconds: 5)
    let staleScene = lifecycle.sceneSubmitted()
    let staleCrash = lifecycle.webProcessTerminated()
    #expect(!staleFinish)
    #expect(!staleInput)
    #expect(!staleScene)
    #expect(!staleCrash)
}

@Test func productionHostLifecyclePrewarmAndMetricsMayArriveOutOfOrder() {
    var lifecycle = PlayerHostLaunchReducer()
    // A prewarmed page may begin sending events before the new
    // Coordinator receives didFinish. Do not lie about HTML readiness.
    let firstInput = lifecycle.firstInput(milliseconds: 10)
    #expect(firstInput)
    #expect(lifecycle.phase == .interactive)
    let lateScene = lifecycle.sceneSubmitted()
    #expect(lateScene)
    #expect(lifecycle.phase == .interactive)
    let lateFinish = lifecycle.navigationFinished()
    #expect(lateFinish)
    #expect(lifecycle.phase == .interactive)
    #expect(lifecycle.observedTerminalNavigation)
    let duplicateScene = lifecycle.sceneSubmitted()
    #expect(!duplicateScene)
}

@Test func productionHostLifecycleFailedAndTerminatedSessionsStayTerminal() {
    var failed = PlayerHostLaunchReducer()
    let failure = failed.navigationFailed()
    #expect(failure)
    #expect(failed.phase == .navigationFailed)
    #expect(failed.observedTerminalNavigation)
    failed.navigationStarted()
    #expect(failed.phase == .navigationFailed)
    let lateFinish = failed.navigationFinished()
    let lateScene = failed.sceneSubmitted()
    let lateInput = failed.firstInput(milliseconds: 3)
    let repeatedFailure = failed.navigationFailed()
    #expect(!lateFinish)
    #expect(!lateScene)
    #expect(!lateInput)
    #expect(!repeatedFailure)
    let failCannotCrashAgain = failed.webProcessTerminated()
    #expect(!failCannotCrashAgain)
    #expect(failed.phase == .navigationFailed)

    var terminated = PlayerHostLaunchReducer()
    let ready = terminated.sceneSubmitted()
    #expect(ready)
    let processDied = terminated.webProcessTerminated()
    #expect(processDied)
    #expect(terminated.phase == .webProcessTerminated)
    terminated.navigationStarted()
    #expect(terminated.phase == .webProcessTerminated)
    let postMortemInput = terminated.firstInput(milliseconds: 5)
    let repeatedCrash = terminated.webProcessTerminated()
    #expect(!postMortemInput)
    #expect(!repeatedCrash)
}

@Test func productionHostLifecycleNavigationRestartResetsMilestonesOnlyWhileActive() {
    var lifecycle = PlayerHostLaunchReducer()
    let start = lifecycle.navigationFinished()
    let input = lifecycle.firstInput(milliseconds: 20)
    #expect(start && input)
    lifecycle.navigationStarted()
    #expect(lifecycle.phase == .navigating)
    #expect(!lifecycle.observedTerminalNavigation)
    let badInput = lifecycle.firstInput(milliseconds: -1)
    let freshScene = lifecycle.sceneSubmitted()
    let freshInput = lifecycle.firstInput(milliseconds: 50)
    #expect(!badInput)
    #expect(freshScene)
    #expect(freshInput)
    #expect(lifecycle.phase == .interactive)
}


@Test func hostRuntimeSessionBindingRejectsStaleWebKitMessagesAfterReload() {
    var gate = PlayerRuntimeSessionBindingGate()
    #expect(PlayerRuntimeSessionBindingGate.maximumRetiredSessions == 8)
    let empty = gate.bind("")
    let oversized = gate.bind(String(repeating: "x", count: 129))
    let first = gate.bind("old-session")
    let repeatedFirst = gate.bind("old-session")
    let conflictingLive = gate.bind("unexpected-live")
    #expect(!empty)
    #expect(!oversized)
    #expect(first)
    #expect(repeatedFirst)
    #expect(!conflictingLive)
    #expect(gate.activeSessionID == "old-session")

    gate.beginNavigation()
    #expect(gate.activeSessionID == nil)
    #expect(gate.retiredCount == 1)
    let oldCallback = gate.bind("old-session")
    let newDocument = gate.bind("new-session")
    let oldAfterNew = gate.bind("old-session")
    let conflictingNew = gate.bind("third-session")
    #expect(!oldCallback)
    #expect(newDocument)
    #expect(!oldAfterNew)
    #expect(!conflictingNew)
    #expect(gate.activeSessionID == "new-session")
    gate.clear()
    #expect(gate.retiredCount == 0)
    #expect(gate.activeSessionID == nil)
    let freshCoordinator = gate.bind("old-session")
    #expect(freshCoordinator)
}

@Test func hostRuntimeSessionBindingRetainsOnlyEightMostRecentDocuments() {
    var gate = PlayerRuntimeSessionBindingGate()
    var accepted = [Bool]()
    for i in 0..<16 {
        accepted.append(gate.bind("session-\(i)"))
        gate.beginNavigation()
        #expect(gate.retiredCount <= 8)
    }
    #expect(accepted.allSatisfy { $0 })
    #expect(gate.retiredCount == 8)
    for i in 8..<16 {
        let rejected = gate.bind("session-\(i)")
        #expect(!rejected)
    }
    let current = gate.bind("session-16")
    #expect(current)
    #expect(gate.activeSessionID == "session-16")
}

@Test func hostNavigationRestartsMetricEpochWithoutLyingAboutReadiness() {
    var lifecycle = PlayerHostLaunchReducer()
    var sequence = PlayerRuntimeMetricSequenceGate()
    var scene = PlayerFirstSceneRenderSubmissionGate()
    // Capture all mutating transition outcomes before Swift Testing macros:
    // #expect expands closure expressions with an immutable capture context.
    let firstSequence = sequence.accept(metric: "first_scene_render_submit", sequence: 1)
    let firstScene = scene.accept(milliseconds: 30)
    let firstSubmitted = lifecycle.sceneSubmitted()
    let firstInputSequence = sequence.accept(metric: "first_input", sequence: 2)
    let firstInput = lifecycle.firstInput(milliseconds: 70)
    let firstInteractive = lifecycle.phase == .interactive
    #expect(firstSequence && firstScene && firstSubmitted && firstInputSequence && firstInput)
    #expect(firstInteractive)

    // New WK document rotates session + metric gates on navigation start.
    lifecycle.navigationStarted()
    sequence.reset()
    scene = PlayerFirstSceneRenderSubmissionGate()
    let isNavigating = lifecycle.phase == .navigating
    let nextSequence = sequence.accept(metric: "first_scene_render_submit", sequence: 1)
    let nextScene = scene.accept(milliseconds: 20)
    let nextSubmitted = lifecycle.sceneSubmitted()
    let nextInputSequence = sequence.accept(metric: "first_input", sequence: 2)
    let nextInput = lifecycle.firstInput(milliseconds: 60)
    let nextInteractive = lifecycle.phase == .interactive
    let duplicateSequence = sequence.accept(metric: "first_input", sequence: 2)
    let duplicateScene = scene.accept(milliseconds: 50)
    #expect(isNavigating)
    #expect(nextSequence && nextScene && nextSubmitted && nextInputSequence && nextInput)
    #expect(nextInteractive)
    #expect(!duplicateSequence && !duplicateScene)
}

@Test func playerHostCallbacksRequireLiveAttachmentAcrossRapidRetries() {
    let current = PlayerHostLaunchReducer()
    let canDeliver = PlayerHostCallbackDeliveryPolicy.mayDeliver(
        ownsCurrentAttachment: true,
        acceptsRuntimeEvents: current.permitsRuntimeEvents
    )
    #expect(canDeliver)

    // Retired SwiftUI coordinators can survive a replacement sheet mount.
    // The same pooled WKWebView must reject the former lease even when
    // its session is bound and its launch lifecycle has not yet detached.
    for lease in 2...128 {
        let previousOwns = PlayerAttachmentLeasePolicy.mayRecycle(
            isCurrentPooledView: true,
            isAttached: true,
            expectedLease: UInt64(lease - 1),
            currentLease: UInt64(lease)
        )
        let staleCanDeliver = PlayerHostCallbackDeliveryPolicy.mayDeliver(
            ownsCurrentAttachment: previousOwns,
            acceptsRuntimeEvents: current.permitsRuntimeEvents
        )
        #expect(!staleCanDeliver)
    }
    var failed = PlayerHostLaunchReducer()
    let failureRecorded = failed.navigationFailed()
    let failedMayDeliver = PlayerHostCallbackDeliveryPolicy.mayDeliver(
        ownsCurrentAttachment: true,
        acceptsRuntimeEvents: failed.permitsRuntimeEvents
    )
    #expect(failureRecorded)
    #expect(!failedMayDeliver)

    var detached = PlayerHostLaunchReducer()
    detached.detach()
    let detachedMayDeliver = PlayerHostCallbackDeliveryPolicy.mayDeliver(
        ownsCurrentAttachment: true,
        acceptsRuntimeEvents: detached.permitsRuntimeEvents
    )
    #expect(!detachedMayDeliver)
}

@Test func verifiedRunNotificationGateKeepsNewestResultAndBoundedWorkAcrossRestarts() {
    var gate = PlayerVerifiedRunNotificationGate()
    // Swift Testing macro closures must not directly invoke mutating methods.
    let invalidEmpty = gate.offer("")
    let invalidLength = gate.offer(String(repeating: "r", count: 129))
    let first = gate.offer("run-0")
    let firstDuplicate = gate.offer("run-0")
    let second = gate.offer("run-1")
    #expect(invalidEmpty == nil)
    #expect(invalidLength == nil)
    #expect(first == "run-0")
    #expect(firstDuplicate == nil)
    #expect(second == "run-1")
    #expect(gate.pendingCount == 2)

    let deferred = gate.offer("run-2")  // Queued, not dropped.
    #expect(deferred == nil)
    #expect(gate.deferredCount == 1)
    #expect(!gate.isLatest("run-1"))
    #expect(gate.isLatest("run-2"))
    let duplicateDeferred = gate.offer("run-2")
    let supersededDeferred = gate.offer("run-3")
    #expect(duplicateDeferred == nil)
    #expect(supersededDeferred == nil)
    #expect(gate.isLatest("run-3"))
    #expect(gate.deferredCount == 1)

    let promoted = gate.complete("run-0")
    #expect(promoted == "run-3")
    #expect(gate.pendingCount == 2)
    #expect(gate.deferredCount == 0)
    let oldCompletion = gate.complete("run-1")
    #expect(oldCompletion == nil)
    #expect(gate.isLatest("run-3"))
    let latestCompletion = gate.complete("run-3")
    #expect(latestCompletion == nil)
    #expect(gate.pendingCount == 0)

    // Over 100 in-page replays cannot lock out new scores or retain
    // unbounded IDs, queued work, or stale fetch completions.
    for index in 4..<104 {
        let runID = "run-\(index)"
        let offered = gate.offer(runID)
        let completed = gate.complete(runID)
        #expect(offered == runID)
        #expect(completed == nil)
        #expect(gate.recentCount <= PlayerVerifiedRunNotificationGate.maximumRecentRunIDs)
        #expect(gate.pendingCount == 0)
        #expect(gate.deferredCount == 0)
    }
    #expect(gate.recentCount == PlayerVerifiedRunNotificationGate.maximumRecentRunIDs)
    let reaccepted = gate.offer("run-0") // Previously aged out.
    #expect(reaccepted == "run-0")
    gate.reset()
    let lateCompletion = gate.complete("run-0")
    #expect(lateCompletion == nil)
    #expect(gate.pendingCount == 0)
    #expect(gate.deferredCount == 0)
    #expect(gate.recentCount == 0)
    #expect(!gate.isLatest("run-0"))
    let newSession = gate.offer("run-103")
    #expect(newSession == "run-103")
}

@Test func nativeMetricPayloadValidationPrecedesSequenceAdmission() {
    var sequences = PlayerRuntimeMetricSequenceGate()

    func event(_ metric: String, _ sequence: Int, _ fields: [String: Any]) -> [String: Any] {
        var body: [String: Any] = [
            "schema": 1, "type": "player_metric",
            "sessionId": "test-session", "gameId": "test-game",
            "metric": metric, "sequence": sequence,
        ]
        for (key, value) in fields { body[key] = value }
        return body
    }

    func deliver(_ body: [String: Any], gate: inout PlayerRuntimeMetricSequenceGate) -> Bool {
        guard let payload = PlayerNativeMetricPayload.parse(body),
              let sequence = body["sequence"] as? Int else { return false }
        return gate.accept(metric: payload.metric, sequence: sequence)
    }

    // A malformed but maximum-valued sequence must not poison the gate.
    #expect(!deliver(event("first_scene_render_submit", 100_000, ["ms": -1]), gate: &sequences))
    #expect(sequences.highestSequenceByMetric.isEmpty)
    #expect(deliver(event("first_scene_render_submit", 2, ["ms": 24]), gate: &sequences))
    #expect(!deliver(event("first_scene_render_submit", 2, ["ms": 24]), gate: &sequences))
    #expect(!deliver(event("first_scene_render_submit", 1, ["ms": 24]), gate: &sequences))

    #expect(!deliver(event("first_input", 100_000, ["ms": -1]), gate: &sequences))
    #expect(deliver(event("first_input", 4, ["ms": 800]), gate: &sequences))
    #expect(!deliver(event("first_input", 3, ["ms": 800]), gate: &sequences))

    #expect(!deliver(event("perf_window", 100_000, [
        "frameTimeP95Ms": 20, "frameTimeAvgMs": 9, "frameCount": 0,
    ]), gate: &sequences))
    #expect(deliver(event("perf_window", 6, [
        "frameTimeP95Ms": 20, "frameTimeAvgMs": 9, "frameCount": 100,
    ]), gate: &sequences))
    #expect(sequences.highestSequenceByMetric["first_scene_render_submit"] == 2)
    #expect(sequences.highestSequenceByMetric["first_input"] == 4)
    #expect(sequences.highestSequenceByMetric["perf_window"] == 6)

    // The v1 emitter supplies one metric-specific field set; mixing payloads
    // or sneaking extra unexpected keys must not advance any sequence.
    #expect(!deliver(event("first_scene_render_submit", 90, [
        "ms": 10, "frameCount": 1,
    ]), gate: &sequences))
    #expect(!deliver(event("perf_window", 90, [
        "ms": 10, "frameTimeP95Ms": 20, "frameTimeAvgMs": 9, "frameCount": 2,
    ]), gate: &sequences))
    #expect(!deliver(event("unknown", 90, ["ms": 10]), gate: &sequences))
    #expect(!deliver(event("first_input", 90, ["ms": 86_400_001]), gate: &sequences))

    // A document replacement clears only the intended epoch's sequences.
    sequences.reset()
    #expect(sequences.highestSequenceByMetric.isEmpty)
    #expect(deliver(event("first_scene_render_submit", 1, ["ms": 12]), gate: &sequences))
}

@Test func nativeMetricPayloadPolicyRejectsMalformedVersionAndType() {
    let valid: [String: Any] = [
        "schema": 1, "type": "player_metric",
        "sessionId": "session", "gameId": "game",
        "metric": "first_scene_render_submit", "sequence": 1, "ms": 50,
    ]
    #expect(PlayerNativeMetricPayload.parse(valid) != nil)
    for (key, replacement) in [
        ("schema", 2 as Any),
        ("type", "verified_run_available" as Any),
        ("sequence", "1" as Any),
        ("ms", -1 as Any),
    ] {
        var altered = valid
        altered[key] = replacement
        #expect(PlayerNativeMetricPayload.parse(altered) == nil)
    }
    var missing = valid
    missing.removeValue(forKey: "ms")
    #expect(PlayerNativeMetricPayload.parse(missing) == nil)
    var unexpected = valid
    unexpected["debug"] = "unexpected"
    #expect(PlayerNativeMetricPayload.parse(unexpected) == nil)
}

@Test func nativeDocumentEpochV2RejectsHistoricalCallbacksAcross160Navigations() {
    var gate = PlayerNativeDocumentEpochGate()
    var previous: String?
    var seen = Set<String>()
    for _ in 0..<160 {
        let current = gate.prepareNavigation()
        let wellFormed = PlayerNativeDocumentEpochGate.isWellFormed(current)
        let beforeStart = gate.acceptsV2(current)
        let previouslyRejected = previous.map { !gate.acceptsV2($0) } ?? true
        let started = gate.didStartNavigation()
        let afterStart = gate.acceptsV2(current)
        #expect(current.utf8.count == 32)
        #expect(wellFormed)
        #expect(!beforeStart && started && afterStart)
        #expect(previouslyRejected)
        #expect(!seen.contains(current))
        seen.insert(current)
        previous = current
    }
    #expect(seen.count == 160)
    // Only the current nonce is retained; there is no eight-document
    // stale-ID window to overflow after repeated navigation.
    #expect(gate.currentNonce == previous)
    gate.invalidate()
    let stillAccepted = gate.acceptsV2(previous)
    #expect(!stillAccepted)
    #expect(gate.currentNonce == nil)
}

@Test func nativeDocumentEpochV2UnexpectedNavigationAndMalformedNonceFailClosed() {
    var gate = PlayerNativeDocumentEpochGate()
    let first = gate.prepareNavigation()
    let firstStarted = gate.didStartNavigation()
    let unexpectedStart = gate.didStartNavigation()
    let oldAccepted = gate.acceptsV2(first)
    #expect(firstStarted)
    #expect(!unexpectedStart)
    #expect(!oldAccepted)
    #expect(gate.currentNonce == nil)

    let fresh = gate.prepareNavigation()
    let nextStarted = gate.didStartNavigation()
    let newAccepted = gate.acceptsV2(fresh)
    let oldStillRejected = gate.acceptsV2(first)
    #expect(nextStarted && newAccepted && !oldStillRejected)
    for invalid in [
        "", "not-a-nonce", String(repeating: "a", count: 31),
        String(repeating: "a", count: 33),
        String(repeating: "A", count: 32),
        String(repeating: "g", count: 32)
    ] {
        #expect(!PlayerNativeDocumentEpochGate.isWellFormed(invalid))
        #expect(!gate.acceptsV2(invalid))
    }
    #expect(!PlayerNativeDocumentEpochGate.isWellFormed(nil))
    gate.invalidate()
}

@Test func nativeMetricV2RequiresExactVersionedDocumentNonceField() {
    let nonce = String(repeating: "f", count: 32)
    let base: [String: Any] = [
        "schema": 2, "type": "player_metric",
        "sessionId": "session", "gameId": "game", "documentNonce": nonce,
        "metric": "first_input", "sequence": 2, "ms": 120
    ]
    let parsed = PlayerNativeMetricPayload.parse(base)
    #expect(parsed?.metric == "first_input")
    for (field, value) in [
        ("schema", 1 as Any),
        ("documentNonce", String(repeating: "f", count: 31) as Any),
        ("type", "verified_run_available" as Any),
        ("ms", -1 as Any)
    ] {
        var modified = base
        modified[field] = value
        #expect(PlayerNativeMetricPayload.parse(modified) == nil)
    }
    var missing = base
    missing.removeValue(forKey: "documentNonce")
    #expect(PlayerNativeMetricPayload.parse(missing) == nil)
    var extra = base
    extra["untrustedField"] = "unexpected"
    #expect(PlayerNativeMetricPayload.parse(extra) == nil)

    // Legacy runtime messaging remains valid until the host negotiates
    // strict v2. A legacy message may not smuggle a document nonce.
    var legacy = base
    legacy["schema"] = 1
    legacy.removeValue(forKey: "documentNonce")
    #expect(PlayerNativeMetricPayload.parse(legacy)?.metric == "first_input")
}

@Test func nativeBridgeVersionV2RejectsLaterLegacyDowngradeUntilNavigationReset() {
    var gate = PlayerNativeBridgeVersionGate()
    #expect(gate.allows(1))
    #expect(gate.allows(2))
    #expect(!gate.allows(0))
    #expect(!gate.allows(3))
    #expect(!gate.acceptedV2)

    // An old generator may be used before a coordinated v2 rollout;
    // merely seeing schema 1 must not claim successful v2 negotiation.
    gate.didAccept(1)
    #expect(gate.allows(1))
    #expect(!gate.acceptedV2)

    // A validated first v2 message upgrades this document's contract.
    gate.didAccept(2)
    #expect(gate.acceptedV2)
    #expect(!gate.allows(1))
    #expect(gate.allows(2))

    // A *real new navigation* resets the policy alongside the nonce,
    // metric and session gates. A late old-document v1 callback still
    // requires live nonce/lease/frame checks in the shipping Coordinator.
    gate.reset()
    #expect(!gate.acceptedV2)
    #expect(gate.allows(1))
}

@Test func nativeDocumentBridgeStrictV2PolicyRejectsFirstAndSubsequentLegacyCallbacks() {
    // Rollout policy must be selected by installed native code, before any
    // JS runtime session or message has been observed. A stale v1 event must
    // never steal the new document's first runtime-session binding slot.
    var strict = PlayerNativeBridgeVersionGate(policy: .requireV2)
    #expect(!strict.allows(1))
    #expect(strict.allows(2))
    #expect(!strict.allows(0))
    #expect(!strict.allows(3))
    strict.didAccept(1) // Invalid admission cannot silently choose legacy.
    #expect(!strict.acceptedV2)
    strict.didAccept(2)
    #expect(strict.acceptedV2)
    #expect(!strict.allows(1))
    strict.reset()
    #expect(!strict.acceptedV2)
    #expect(!strict.allows(1)) // Strictness persists across navigation.

    // Native freshness and strict schema must BOTH pass for each real
    // document. Pure state policy table; actual WKWebView interleavings
    // remain a separate hardware/WebKit acceptance gate.
    var nonce = PlayerNativeDocumentEpochGate()
    var previous: String?
    for _ in 0..<160 {
        let current = nonce.prepareNavigation()
        let legacyBeforeStart = strict.allows(1)
        let v2BeforeStart = nonce.acceptsV2(current)
        let began = nonce.didStartNavigation()
        let currentAccepted = strict.allows(2) && nonce.acceptsV2(current)
        let oldNonceRejected = previous.map { !nonce.acceptsV2($0) } ?? true
        #expect(!legacyBeforeStart)
        #expect(!v2BeforeStart)
        #expect(began && currentAccepted && oldNonceRejected)
        strict.didAccept(2)
        strict.reset()
        previous = current
    }

    // Until trusted engine v2 is deployed, older native releases may choose
    // compatibility explicitly; they must still reject downgrade AFTER v2.
    var compatible = PlayerNativeBridgeVersionGate(policy: .legacyCompatible)
    #expect(compatible.allows(1))
    compatible.didAccept(2)
    #expect(!compatible.allows(1))
    compatible.reset()
    #expect(compatible.allows(1))
}


@Test func nativeMetricRejectsBooleanNSNumberFields() {
    // WebKit's NSNumber bridge can cast a CFBoolean(true) to Int(1).
    // Schema, sequence and millisecond fields must reject Boolean payloads
    // before a malformed high-sequence event advances any native metric gate.
    #expect(PlayerNativeMetricPayload.strictInt(NSNumber(value: true)) == nil)
    #expect(PlayerNativeMetricPayload.strictInt(NSNumber(value: false)) == nil)
    #expect(PlayerNativeMetricPayload.strictInt(NSNumber(value: 1)) == 1)
    #expect(PlayerNativeMetricPayload.strictInt(NSNumber(value: 1.0)) == 1)

    let scene: [String: Any] = [
        "schema": 1, "type": "player_metric",
        "sessionId": "test-session", "gameId": "game-1",
        "metric": "first_scene_render_submit", "sequence": 5, "ms": 12
    ]
    #expect(PlayerNativeMetricPayload.parse(scene) != nil)
    for field in ["schema", "sequence", "ms"] {
        var invalid = scene
        invalid[field] = NSNumber(value: true)
        #expect(PlayerNativeMetricPayload.parse(invalid) == nil)
    }

    var input = scene
    input["metric"] = "first_input"
    input["ms"] = NSNumber(value: true)
    #expect(PlayerNativeMetricPayload.parse(input) == nil)

    var perf = scene
    perf.removeValue(forKey: "ms")
    perf["metric"] = "perf_window"
    perf["frameTimeP95Ms"] = 16
    perf["frameTimeAvgMs"] = 10
    perf["frameCount"] = 60
    #expect(PlayerNativeMetricPayload.parse(perf) != nil)
    for field in ["frameTimeP95Ms", "frameTimeAvgMs", "frameCount"] {
        var invalid = perf
        invalid[field] = NSNumber(value: true)
        #expect(PlayerNativeMetricPayload.parse(invalid) == nil)
    }
}

 
// A genuine transport watchdog must retire its previous request before
// callback cancellation. A later user Retry keeps ownership of the screen.
@Test @MainActor func arcadePulseFeedWatchdogExpiresOnlyItsCurrentGeneration() {
    let coordinator = FeedRequestCoordinator()
    let old = coordinator.begin {
        try await Task.sleep(for: .seconds(30))
        throw URLError(.timedOut)
    }
    #expect(coordinator.isCurrent(old.generation))
    #expect(coordinator.expireIfCurrent(old.generation))
    #expect(!coordinator.isCurrent(old.generation))
    #expect(!coordinator.expireIfCurrent(old.generation))

    let fresh = coordinator.begin {
        try await Task.sleep(for: .seconds(30))
        throw URLError(.timedOut)
    }
    #expect(coordinator.isCurrent(fresh.generation))
    #expect(!coordinator.expireIfCurrent(old.generation))
    #expect(coordinator.isCurrent(fresh.generation))
    coordinator.finishIfCurrent(old.generation)
    #expect(coordinator.isCurrent(fresh.generation))
    fresh.request.cancel()
    coordinator.finishIfCurrent(fresh.generation)
}


@Test func prewarmV2SceneMetricGateAdmitsExactlyOneCurrentTrustedSceneSubmission() {
    let nonce = String(repeating: "a", count: 32)
    let valid: [String: Any] = [
        "schema": 2, "type": "player_metric",
        "sessionId": "trusted-current-session", "gameId": "published-game",
        "documentNonce": nonce, "metric": "first_scene_render_submit",
        "sequence": 3, "ms": 27,
    ]
    var gate = PlayerPrewarmV2SceneMetricGate()
    let admitted = gate.record(
        valid, expectedGameID: "published-game", currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(admitted)
    #expect(gate.firstMilliseconds == 27)
    #expect(gate.firstSequence == 3)
    #expect(gate.firstSessionID == "trusted-current-session")

    // Duplicate, later-sequence and stale same-document messages cannot
    // retroactively replace a previously accepted first-scene milestone.
    let duplicate = gate.record(
        valid, expectedGameID: "published-game", currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(!duplicate)
    var later = valid
    later["sequence"] = 100_000
    later["ms"] = 400
    let replaced = gate.record(
        later, expectedGameID: "published-game", currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(!replaced)
    #expect(gate.firstMilliseconds == 27)

    // A genuinely new document / credential epoch can clear this pure gate,
    // but callers must also use a newly prepared native document challenge.
    gate.reset()
    #expect(gate.firstMilliseconds == nil)
    #expect(gate.firstSequence == nil)
    #expect(gate.firstSessionID == nil)
    let freshNonce = String(repeating: "b", count: 32)
    later["documentNonce"] = freshNonce
    let fresh = gate.record(
        later, expectedGameID: "published-game", currentDocumentNonce: freshNonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(fresh)
    #expect(gate.firstMilliseconds == 400)
    #expect(gate.firstSequence == 100_000)
}

@Test func prewarmV2SceneMetricGateRejectsSpoofingBeforeConsumingFirstSequence() {
    let nonce = String(repeating: "a", count: 32)
    let valid: [String: Any] = [
        "schema": 2, "type": "player_metric",
        "sessionId": "session-one", "gameId": "published-game",
        "documentNonce": nonce, "metric": "first_scene_render_submit",
        "sequence": 1, "ms": 24,
    ]

    var malformed: [[String: Any]] = []
    func replaced(_ key: String, _ value: Any) -> [String: Any] {
        var body = valid
        body[key] = value
        return body
    }
    malformed.append(replaced("schema", 1)) // Legacy must not claim prewarm ownership.
    malformed.append(replaced("schema", true)) // NSNumber/CFBoolean integer alias.
    malformed.append(replaced("schema", "2"))
    malformed.append(replaced("documentNonce", String(repeating: "B", count: 32)))
    malformed.append(replaced("documentNonce", "old-epoch"))
    malformed.append(replaced("gameId", "foreign-game"))
    malformed.append(replaced("sessionId", ""))
    malformed.append(replaced("sessionId", String(repeating: "s", count: 129)))
    malformed.append(replaced("sessionId", 72))
    malformed.append(replaced("sequence", true))
    malformed.append(replaced("sequence", 100_001))
    malformed.append(replaced("sequence", "1"))
    malformed.append(replaced("ms", true))
    malformed.append(replaced("ms", -1))
    malformed.append(replaced("ms", 86_400_001))
    malformed.append(replaced("ms", "24"))
    malformed.append(replaced("metric", "first_input"))
    malformed.append(replaced("type", "verified_run_available"))
    malformed.append(replaced("ms", NSNull()))
    var extra = valid
    extra["privateDebug"] = "secret-field"
    malformed.append(extra)
    var missing = valid
    missing.removeValue(forKey: "documentNonce")
    malformed.append(missing)
    missing = valid
    missing.removeValue(forKey: "ms")
    malformed.append(missing)

    for body in malformed {
        var gate = PlayerPrewarmV2SceneMetricGate()
        let refused = gate.record(
            body, expectedGameID: "published-game", currentDocumentNonce: nonce,
            isTrustedMainFrame: true, isSameOrigin: true,
            navigationStarted: true, credentialScopeCurrent: true
        )
        #expect(!refused)
        #expect(gate.firstMilliseconds == nil)
        #expect(gate.firstSequence == nil)
        #expect(gate.firstSessionID == nil)
        // A malformed large-sequence payload must not poison the later
        // valid message, including cases with extra attacker-owned fields.
        let trusted = gate.record(
            valid, expectedGameID: "published-game", currentDocumentNonce: nonce,
            isTrustedMainFrame: true, isSameOrigin: true,
            navigationStarted: true, credentialScopeCurrent: true
        )
        #expect(trusted)
        #expect(gate.firstMilliseconds == 24)
    }

    // All provenance facts are native-controlled WKScriptMessage metadata or
    // pool lifecycle state; JavaScript must never supply these booleans.
    for (mainFrame, origin, navigation, credential) in [
        (false, true, true, true),
        (true, false, true, true),
        (true, true, false, true),
        (true, true, true, false),
    ] {
        var gate = PlayerPrewarmV2SceneMetricGate()
        let accepted = gate.record(
            valid, expectedGameID: "published-game", currentDocumentNonce: nonce,
            isTrustedMainFrame: mainFrame, isSameOrigin: origin,
            navigationStarted: navigation, credentialScopeCurrent: credential
        )
        #expect(!accepted)
        #expect(gate.firstMilliseconds == nil)
    }

    var gate = PlayerPrewarmV2SceneMetricGate()
    let staleDocument = gate.record(
        valid, expectedGameID: "published-game",
        currentDocumentNonce: String(repeating: "b", count: 32),
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(!staleDocument)
    let revoked = gate.record(
        valid, expectedGameID: "published-game", currentDocumentNonce: nil,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(!revoked)
    let foreignGame = gate.record(
        valid, expectedGameID: "different-published-game", currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true
    )
    #expect(!foreignGame)
    #expect(gate.firstMilliseconds == nil)
}

@Test func prewarmWebKitMessageOriginPolicyRejectsForeignHostViewAndNavigation() {
    let backend = URL(string: "https://games.example.test")!
    let expected = URL(string: "https://games.example.test/player?game=fixture&quality=high&presentation=play")!
    let changedGame = URL(string: "https://games.example.test/player?game=forged&quality=high&presentation=play")!
    let changedQuality = URL(string: "https://games.example.test/player?game=fixture&quality=low&presentation=play")!

    let accepted = PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: expected, actualURL: expected,
        isMainFrame: true, originScheme: "https",
        originHost: "games.example.test", originPort: 443,
        backendURL: backend
    )
    #expect(accepted)
    // WebKit's WKSecurityOrigin.port reports 0 for the default HTTPS port,
    // not necessarily 443. The valid current game must still be admitted.
    let implicitHTTPSDefault = PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: expected, actualURL: expected,
        isMainFrame: true, originScheme: "https",
        originHost: "games.example.test", originPort: 0,
        backendURL: backend
    )
    #expect(implicitHTTPSDefault)

    typealias Source = (Bool, Bool, URL?, URL?, Bool, String, String, Int, URL)
    let rejected: [Source] = [
        (false, false, expected, expected, true, "https", "games.example.test", 443, backend),
        (true, true, expected, expected, true, "https", "games.example.test", 443, backend),
        (true, false, expected, expected, false, "https", "games.example.test", 443, backend),
        (true, false, nil, expected, true, "https", "games.example.test", 443, backend),
        (true, false, expected, nil, true, "https", "games.example.test", 443, backend),
        (true, false, expected, changedGame, true, "https", "games.example.test", 443, backend),
        (true, false, expected, changedQuality, true, "https", "games.example.test", 443, backend),
        (true, false, expected, expected, true, "http", "games.example.test", 443, backend),
        (true, false, expected, expected, true, "https", "phish.example.test", 443, backend),
        (true, false, expected, expected, true, "https", "games.example.test", 8443, backend),
    ]
    for (sameView, attached, expectedURL, actualURL, mainFrame,
         scheme, host, port, backendURL) in rejected {
        let pass = PlayerPrewarmMessageOriginPolicy.allows(
            isCurrentPooledView: sameView, isAttached: attached,
            expectedURL: expectedURL, actualURL: actualURL,
            isMainFrame: mainFrame, originScheme: scheme,
            originHost: host, originPort: port, backendURL: backendURL
        )
        #expect(!pass)
    }

    // Explicit development backend port must not accidentally be compared
    // against the public HTTPS default; no alternate host is accepted.
    let localBackend = URL(string: "http://localhost:8123")!
    let localPlayer = URL(string: "http://localhost:8123/player?game=test")!
    let localAccepted = PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: localPlayer, actualURL: localPlayer,
        isMainFrame: true, originScheme: "http",
        originHost: "localhost", originPort: 8123,
        backendURL: localBackend
    )
    #expect(localAccepted)
    let wrongPort = PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: localPlayer, actualURL: localPlayer,
        isMainFrame: true, originScheme: "http",
        originHost: "localhost", originPort: 80,
        backendURL: localBackend
    )
    #expect(!wrongPort)
    #expect(!PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: localPlayer, actualURL: localPlayer,
        isMainFrame: true, originScheme: "http",
        originHost: "localhost", originPort: 0,
        backendURL: localBackend
    ))
    let implicitHTTPBackend = URL(string: "http://localhost")!
    let implicitHTTPPlayer = URL(string: "http://localhost/player?game=test")!
    #expect(PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: implicitHTTPPlayer, actualURL: implicitHTTPPlayer,
        isMainFrame: true, originScheme: "http",
        originHost: "localhost", originPort: 0,
        backendURL: implicitHTTPBackend
    ))
    let customHTTPSBackend = URL(string: "https://games.example.test:8443")!
    let customHTTPSPlayer = URL(string: "https://games.example.test:8443/player?game=test")!
    #expect(PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: customHTTPSPlayer, actualURL: customHTTPSPlayer,
        isMainFrame: true, originScheme: "https",
        originHost: "games.example.test", originPort: 8443,
        backendURL: customHTTPSBackend
    ))
    #expect(!PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: customHTTPSPlayer, actualURL: customHTTPSPlayer,
        isMainFrame: true, originScheme: "https",
        originHost: "games.example.test", originPort: 0,
        backendURL: customHTTPSBackend
    ))
}

@Test func nativeRuntimeIdentityPolicyRejectsOversizedUnicodeAndUnsafeRunSegments() {
    let session = PlayerNativeRuntimeIdentifierPolicy.validSessionID
    let run = PlayerNativeRuntimeIdentifierPolicy.validRunID
    #expect(PlayerNativeRuntimeIdentifierPolicy.maximumBytes == 128)

    #expect(session("runtime-session_01~"))
    #expect(session(String(repeating: "s", count: 128)))
    #expect(!session(""))
    #expect(!session(String(repeating: "s", count: 129)))
    #expect(!session(String(repeating: "😀", count: 128)))
    #expect(!session("e\u{301}"))
    #expect(!session(" Session"))
    #expect(!session("Session "))
    #expect(!session("session\nnext"))
    #expect(!session("session\u{0000}"))
    #expect(!session("A\u{200B}B"))
    #expect(session("runtime:session/with-visible-punctuation"))

    #expect(run("70ab831b-9e2e-4cd6-a07c-19e713b76901"))
    #expect(run("run_ABC-123.~"))
    #expect(run(String(repeating: "r", count: 128)))
    for bad in [
        "", ".", "..", " ", "run with space", "run/other",
        "run%2Fother", "run?limit=1", "run#fragment",
        "é", "😀", "e\u{301}", "run\n", "\u{0000}",
        String(repeating: "r", count: 129),
        String(repeating: "😀", count: 128),
    ] {
        #expect(!run(bad), "unexpectedly admitted run identifier")
    }
}

@Test func invalidWebKitRuntimeIdentitiesNeverClaimSessionOrFetchSlot() {
    var session = PlayerRuntimeSessionBindingGate()
    let badUnicode = String(repeating: "😀", count: 128)
    // Swift Testing #expect captures expressions in a nonmutating closure.
    // Invoke the real gate before the assertion, as other runtime tests do.
    let rejectedUnicode = session.bind(badUnicode)
    #expect(!rejectedUnicode)
    #expect(session.activeSessionID == nil)
    let rejectedWhitespace = session.bind("has space")
    #expect(!rejectedWhitespace)
    #expect(session.activeSessionID == nil)
    let first = session.bind("valid-native-session")
    #expect(first)
    #expect(session.activeSessionID == "valid-native-session")
    session.beginNavigation()
    let retiredUnicode = session.bind(badUnicode)
    let retiredPrior = session.bind("valid-native-session")
    let newSession = session.bind("next-valid-session")
    #expect(!retiredUnicode)
    #expect(!retiredPrior)
    #expect(newSession)

    var runs = PlayerVerifiedRunNotificationGate()
    let invalidTraversal = runs.offer("../other")
    let invalidUnicode = runs.offer(badUnicode)
    let invalidEncoding = runs.offer("run%2Fother")
    #expect(invalidTraversal == nil)
    #expect(invalidUnicode == nil)
    #expect(invalidEncoding == nil)
    #expect(runs.recentCount == 0)
    #expect(runs.pendingCount == 0)
    #expect(runs.deferredCount == 0)
    let validRun = runs.offer("valid-run-01")
    #expect(validRun == "valid-run-01")
    #expect(runs.recentCount == 1)
    #expect(runs.pendingCount == 1)
    #expect(PlayerNativeRuntimeIdentifierPolicy.matchesRequestedRunID(
        "run-01", response: "run-01"
    ))
    #expect(!PlayerNativeRuntimeIdentifierPolicy.matchesRequestedRunID(
        "run-01", response: "run-02"
    ))
    #expect(!PlayerNativeRuntimeIdentifierPolicy.matchesRequestedRunID(
        "run-01", response: "run/01"
    ))
    #expect(!PlayerNativeRuntimeIdentifierPolicy.matchesRequestedRunID(
        String(repeating: "😀", count: 128), response: String(repeating: "😀", count: 128)
    ))
}


@Test func purePrewarmRecipientSpeculativeLeaseAndAttachedDecisionMatrix() {
    typealias Policy = PlayerPrewarmMessageOwnershipPolicy
    #expect(Policy.recipient(
        isAttached: false, transferringLease: nil, currentLease: 9,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .speculative)
    // A message delivered after take() but before the Coordinator's lease
    // acknowledgement still reaches the strict pool-owned v2 collector.
    #expect(Policy.recipient(
        isAttached: true, transferringLease: 10, currentLease: 10,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .speculative)
    // A retired lease cannot turn into a message capture window.
    #expect(Policy.recipient(
        isAttached: true, transferringLease: 10, currentLease: 11,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .drop)
    // Once the Coordinator is installed, all later WKScriptMessage
    // callbacks use the same handler but arrive at the attached owner.
    #expect(Policy.recipient(
        isAttached: true, transferringLease: nil, currentLease: 10,
        hasAttachedReceiver: true, credentialScopeCurrent: true
    ) == .attached)
    #expect(Policy.recipient(
        isAttached: true, transferringLease: nil, currentLease: 10,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .drop)
    // A zero lease is never attached authorization. A detached owner
    // cannot keep an old Coordinator receiver or a transfer lease.
    #expect(Policy.recipient(
        isAttached: true, transferringLease: nil, currentLease: 0,
        hasAttachedReceiver: true, credentialScopeCurrent: true
    ) == .drop)
    #expect(Policy.recipient(
        isAttached: true, transferringLease: 0, currentLease: 0,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .drop)
    #expect(Policy.recipient(
        isAttached: false, transferringLease: nil, currentLease: 10,
        hasAttachedReceiver: true, credentialScopeCurrent: true
    ) == .drop)
    #expect(Policy.recipient(
        isAttached: false, transferringLease: 10, currentLease: 10,
        hasAttachedReceiver: false, credentialScopeCurrent: true
    ) == .drop)
    // Even a current lease and live receiver cannot bypass a credential
    // epoch that changed synchronously before the notification callback.
    #expect(Policy.recipient(
        isAttached: false, transferringLease: nil, currentLease: 10,
        hasAttachedReceiver: false, credentialScopeCurrent: false
    ) == .drop)
    #expect(Policy.recipient(
        isAttached: true, transferringLease: 10, currentLease: 10,
        hasAttachedReceiver: false, credentialScopeCurrent: false
    ) == .drop)
    #expect(Policy.recipient(
        isAttached: true, transferringLease: nil, currentLease: 10,
        hasAttachedReceiver: true, credentialScopeCurrent: false
    ) == .drop)
}

@Test func purePrewarmOwnershipRejectsRetiredAndForeignLeaseAcross160Transfers() {
    typealias Policy = PlayerPrewarmMessageOwnershipPolicy
    for lease in UInt64(1)...UInt64(160) {
        let stale = lease + 1
        #expect(Policy.recipient(
            isAttached: true, transferringLease: stale, currentLease: lease,
            hasAttachedReceiver: false, credentialScopeCurrent: true
        ) == .drop)
        #expect(Policy.recipient(
            isAttached: true, transferringLease: lease, currentLease: lease,
            hasAttachedReceiver: false, credentialScopeCurrent: true
        ) == .speculative)
        #expect(Policy.recipient(
            isAttached: true, transferringLease: nil, currentLease: lease,
            hasAttachedReceiver: true, credentialScopeCurrent: true
        ) == .attached)
        #expect(Policy.recipient(
            isAttached: true, transferringLease: nil, currentLease: lease,
            hasAttachedReceiver: true, credentialScopeCurrent: false
        ) == .drop)
    }
}

@Test func nativeBackgroundOnlyEvictsCurrentlyUnattachedSpeculativePrewarmAcross256Transitions() {
    // The UIApplication notification is delivered asynchronously. A prewarm
    // can become the active WKWebView between post and MainActor handling.
    // Every decision MUST read the current attachment and pooled view state,
    // using the same pure native reducer as the shipping memory-warning path.
    for epoch in 1...256 {
        let currentlyAttached = epoch % 2 == 0
        let currentlyPooled = epoch % 3 != 0
        let permitted = PlayerPrewarmMemoryPressurePolicy.shouldDiscard(
            isAttached: currentlyAttached, hasPooledView: currentlyPooled
        )
        #expect(permitted == (!currentlyAttached && currentlyPooled))
        if currentlyAttached {
            // An active interactive game is never a disposable prewarm,
            // including after a stale background notification fires.
            #expect(!permitted)
        }
        if !currentlyPooled {
            // Already-discarded/speculative view: no stale WebContent work.
            #expect(!permitted)
        }
    }

    // An event posted while still speculative must not evict the game
    // when the real player attaches before the MainActor callback runs.
    let stateAtNotification = (isAttached: false, hasPooledView: true)
    #expect(PlayerPrewarmMemoryPressurePolicy.shouldDiscard(
        isAttached: stateAtNotification.isAttached,
        hasPooledView: stateAtNotification.hasPooledView
    ))
    let stateAtDelivery = (isAttached: true, hasPooledView: true)
    #expect(!PlayerPrewarmMemoryPressurePolicy.shouldDiscard(
        isAttached: stateAtDelivery.isAttached,
        hasPooledView: stateAtDelivery.hasPooledView
    ))
    // Conversely, after an interactive view detaches, the pool must never
    // consider an absent view as a new speculative game.
    #expect(!PlayerPrewarmMemoryPressurePolicy.shouldDiscard(
        isAttached: false, hasPooledView: false
    ))
}

@Test func permanentPoolWebKitRoutingSeparatesSpeculativeHandoffAndAttachedAcross160Leases() {
    typealias Recipient = PlayerPrewarmMessageOwnershipPolicy
    let nativeBackend = URL(string: "https://games.example.test")!
    let gameURL = URL(string: "https://games.example.test/player?game=published-game&quality=low&presentation=play")!
    // A real schema-v2 first-scene payload: no generic native-control or
    // browser-owned run result is ever legal in the speculative collector.
    for n in 1...160 {
        let lease = UInt64(n)
        let nonce = String(format: "%032x", n)
        let valid: [String: Any] = [
            "schema": 2, "type": "player_metric",
            "sessionId": "current-credential-session",
            "gameId": "published-game", "documentNonce": nonce,
            "metric": "first_scene_render_submit",
            "sequence": 1, "ms": 24,
        ]
        let speculative = Recipient.recipient(
            isAttached: false, transferringLease: nil,
            currentLease: lease, hasAttachedReceiver: false,
            credentialScopeCurrent: true
        )
        let transferring = Recipient.recipient(
            isAttached: true, transferringLease: lease,
            currentLease: lease, hasAttachedReceiver: false,
            credentialScopeCurrent: true
        )
        let originDuringTransfer = PlayerPrewarmMessageOriginPolicy.allows(
            isCurrentPooledView: true,
            isAttached: false, // native pool still owns the exact transfer lease
            expectedURL: gameURL, actualURL: gameURL,
            isMainFrame: true, originScheme: "https",
            originHost: "games.example.test", originPort: 0,
            backendURL: nativeBackend
        )
        var scene = PlayerPrewarmV2SceneMetricGate()
        let first = scene.record(
            valid, expectedGameID: "published-game",
            currentDocumentNonce: nonce,
            isTrustedMainFrame: true, isSameOrigin: originDuringTransfer,
            navigationStarted: true, credentialScopeCurrent: true
        )
        let duplicate = scene.record(
            valid, expectedGameID: "published-game",
            currentDocumentNonce: nonce,
            isTrustedMainFrame: true, isSameOrigin: originDuringTransfer,
            navigationStarted: true, credentialScopeCurrent: true
        )
        #expect(speculative == .speculative)
        #expect(transferring == .speculative)
        #expect(originDuringTransfer)
        #expect(first && !duplicate && scene.firstMilliseconds == 24)

        // The pool stops collecting after acknowledging the current
        // Coordinator and forwards ONLY to the existing native bridge gate.
        let attached = Recipient.recipient(
            isAttached: true, transferringLease: nil,
            currentLease: lease, hasAttachedReceiver: true,
            credentialScopeCurrent: true
        )
        let noReceiver = Recipient.recipient(
            isAttached: true, transferringLease: nil,
            currentLease: lease, hasAttachedReceiver: false,
            credentialScopeCurrent: true
        )
        let oldLease = Recipient.recipient(
            isAttached: true, transferringLease: lease - 1,
            currentLease: lease, hasAttachedReceiver: false,
            credentialScopeCurrent: true
        )
        let rotatedCredential = Recipient.recipient(
            isAttached: true, transferringLease: nil,
            currentLease: lease, hasAttachedReceiver: true,
            credentialScopeCurrent: false
        )
        let retired = Recipient.recipient(
            isAttached: false, transferringLease: nil,
            currentLease: lease, hasAttachedReceiver: true,
            credentialScopeCurrent: true
        )
        #expect(attached == .attached)
        #expect(noReceiver == .drop)
        #expect(oldLease == .drop)
        #expect(rotatedCredential == .drop)
        #expect(retired == .drop)

        // A future navigation epoch must use a new nonce; stale input is
        // refused even if the sender reuses the same game ID and sequence.
        scene.reset()
        let oldDocumentAfterRetry = scene.record(
            valid, expectedGameID: "published-game",
            currentDocumentNonce: String(repeating: "f", count: 32),
            isTrustedMainFrame: true, isSameOrigin: true,
            navigationStarted: true, credentialScopeCurrent: true
        )
        #expect(!oldDocumentAfterRetry)
    }
}

@Test func staleRejectedWebKitHandoffNeverBlanksSuccessorAcross160LeaseRotations() {
    typealias Cleanup = PlayerRejectedHandoffCleanupPolicy
    for lease in UInt64(1)...UInt64(160) {
        // Old Coordinator has the SAME WKWebView instance but a retired
        // attachment lease: no view mutation, because a successor owns it.
        let oldOwns = PlayerAttachmentLeasePolicy.mayRecycle(
            isCurrentPooledView: true, isAttached: true,
            expectedLease: lease, currentLease: lease + 1
        )
        #expect(!oldOwns)
        #expect(!Cleanup.mayBlank(isCurrentPooledView: true))

        // Synchronous Keychain rotation invalidates/retire the old view;
        // only THEN can the already-retired instance be stopped and blanked.
        let oldViewStillPooled = false
        #expect(Cleanup.mayBlank(isCurrentPooledView: oldViewStillPooled))

        // A detached but still pooled view is neutralized by recycle()
        // itself, not by an old in-flight makeUIView rejection callback.
        #expect(!Cleanup.mayBlank(isCurrentPooledView: true))
    }
}

@Test func webKitOriginPolicyAdmitsOnlyExactBackendOriginAcrossDefaultAndCustomPorts() {
    let https = URL(string: "https://games.example.test")!
    let http = URL(string: "http://games.example.test")!
    let customHTTPS = URL(string: "https://games.example.test:8443")!
    let customHTTP = URL(string: "http://games.example.test:8123")!

    // An observed WebKit port 0 means the *standard scheme port* only;
    // it never grants a wildcard authorization for a custom backend.
    let cases: [(URL, String, String, Int, Bool)] = [
        (https, "https", "games.example.test", 0, true),
        (https, "https", "games.example.test", 443, true),
        (http, "http", "games.example.test", 0, true),
        (http, "http", "games.example.test", 80, true),
        (customHTTPS, "https", "games.example.test", 8443, true),
        (customHTTP, "http", "games.example.test", 8123, true),
        (customHTTPS, "https", "games.example.test", 0, false),
        (customHTTPS, "https", "games.example.test", 443, false),
        (customHTTP, "http", "games.example.test", 0, false),
        (customHTTP, "http", "games.example.test", 80, false),
        (https, "http", "games.example.test", 443, false),
        (https, "https", "evil.example.test", 443, false),
        (https, "https", "evil.example.test", 0, false),
        (https, "https", "games.example.test.evil.test", 0, false),
        (https, "https", "games.example.test", -1, false),
        (https, "https", "games.example.test", 65536, false),
        (customHTTPS, "https", "games.example.test", 8123, false),
        (URL(string: "file:///private/tmp/player")!, "file", "", 0, false),
        (URL(string: "https://user@games.example.test")!, "https", "games.example.test", 0, false),
        (URL(string: "https://games.example.test:0")!, "https", "games.example.test", 0, false),
    ]
    for (backend, scheme, host, port, expected) in cases {
        #expect(PlayerWebKitOriginPolicy.matches(
            backendURL: backend, originScheme: scheme,
            originHost: host, originPort: port
        ) == expected)
    }
    #expect(!PlayerWebKitOriginPolicy.matches(
        backendURL: https, originScheme: "https",
        originHost: "games.example.test", originPort: Int.max
    ))
}

@Test func speculativeAndAttachedOriginChecksShareDefaultPortRules() {
    let backend = URL(string: "https://games.example.test")!
    let url = URL(string: "https://games.example.test/player?game=fixture")!
    #expect(PlayerWebKitOriginPolicy.matches(
        backendURL: backend, originScheme: "https",
        originHost: "games.example.test", originPort: 0
    ))
    #expect(PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: url, actualURL: url, isMainFrame: true,
        originScheme: "https", originHost: "games.example.test",
        originPort: 0, backendURL: backend
    ))
    #expect(!PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: true,
        expectedURL: url, actualURL: url, isMainFrame: true,
        originScheme: "https", originHost: "games.example.test",
        originPort: 0, backendURL: backend
    ))
    #expect(!PlayerPrewarmMessageOriginPolicy.allows(
        isCurrentPooledView: true, isAttached: false,
        expectedURL: url, actualURL: url, isMainFrame: false,
        originScheme: "https", originHost: "games.example.test",
        originPort: 0, backendURL: backend
    ))
}


@Test func prewarmSceneLedgerRequiresCurrentDocumentIdentityAndLease() {
    let nonce = String(repeating: "a", count: 32)
    let url = URL(string: "https://games.example.test/player?game=sky&quality=low")!
    let expected = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: nonce,
        credentialFingerprint: "anonymous-session-digest",
        runtimeSessionID: "session-1"
    )
    var ledger = PlayerPrewarmSceneMilestoneLedger()
    #expect(expected.isValid)
    let observedLedgerTransition1 = !ledger.record(identity: expected, expected: expected, sequence: 1,
                           milliseconds: 20, isMainFrame: false, isSpeculative: true,
                           navigationStarted: true)
    #expect(observedLedgerTransition1)
    let observedLedgerTransition2 = !ledger.record(identity: expected, expected: expected, sequence: 1,
                           milliseconds: 20, isMainFrame: true, isSpeculative: false,
                           navigationStarted: true)
    #expect(observedLedgerTransition2)
    let observedLedgerTransition3 = !ledger.record(identity: expected, expected: expected, sequence: 1,
                           milliseconds: 20, isMainFrame: true, isSpeculative: true,
                           navigationStarted: false)
    #expect(observedLedgerTransition3)
    let observedLedgerTransition4 = !ledger.record(identity: expected, expected: expected, sequence: -1,
                           milliseconds: 20, isMainFrame: true, isSpeculative: true,
                           navigationStarted: true)
    #expect(observedLedgerTransition4)
    let observedLedgerTransition5 = !ledger.record(identity: expected, expected: expected, sequence: 1,
                           milliseconds: 3_600_001, isMainFrame: true, isSpeculative: true,
                           navigationStarted: true)
    #expect(observedLedgerTransition5)
    let observedLedgerTransition6 = ledger.record(identity: expected, expected: expected, sequence: 1,
                          milliseconds: 20, isMainFrame: true, isSpeculative: true,
                          navigationStarted: true)
    #expect(observedLedgerTransition6)
    let observedLedgerTransition7 = !ledger.record(identity: expected, expected: expected, sequence: 2,
                           milliseconds: 30, isMainFrame: true, isSpeculative: true,
                           navigationStarted: true)
    #expect(observedLedgerTransition7)
    #expect(ledger.candidate?.milliseconds == 20)

    let sameGameDifferentQuality = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky",
        playerURL: URL(string: "https://games.example.test/player?game=sky&quality=high")!,
        documentNonce: nonce, credentialFingerprint: "anonymous-session-digest",
        runtimeSessionID: "session-1"
    )
    let accountChanged = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: nonce,
        credentialFingerprint: "new-account-digest", runtimeSessionID: "session-1"
    )
    let otherGame = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "other", playerURL: url, documentNonce: nonce,
        credentialFingerprint: "anonymous-session-digest", runtimeSessionID: "session-1"
    )
    let otherNonce = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: String(repeating: "b", count: 32),
        credentialFingerprint: "anonymous-session-digest", runtimeSessionID: "session-1"
    )
    let otherSession = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: nonce,
        credentialFingerprint: "anonymous-session-digest", runtimeSessionID: "session-2"
    )
    for wrong in [sameGameDifferentQuality, accountChanged, otherGame, otherNonce, otherSession] {
        let observedLedgerTransition8 = ledger.consume(
            expected: wrong, offeredLease: 15, currentLease: 15,
            isCurrentPooledView: true, isAttached: true
        ) == nil
        #expect(observedLedgerTransition8)
    }
    let observedLedgerTransition9 = ledger.consume(
        expected: expected, offeredLease: 14, currentLease: 15,
        isCurrentPooledView: true, isAttached: true
    ) == nil
    #expect(observedLedgerTransition9)
    let observedLedgerTransition10 = ledger.consume(
        expected: expected, offeredLease: 0, currentLease: 0,
        isCurrentPooledView: true, isAttached: true
    ) == nil
    #expect(observedLedgerTransition10)
    let observedLedgerTransition11 = ledger.consume(
        expected: expected, offeredLease: 15, currentLease: 15,
        isCurrentPooledView: false, isAttached: true
    ) == nil
    #expect(observedLedgerTransition11)
    let observedLedgerTransition12 = ledger.consume(
        expected: expected, offeredLease: 15, currentLease: 15,
        isCurrentPooledView: true, isAttached: false
    ) == nil
    #expect(observedLedgerTransition12)
    #expect(ledger.candidate?.identity == expected)
    let accepted = ledger.consume(
        expected: expected, offeredLease: 15, currentLease: 15,
        isCurrentPooledView: true, isAttached: true
    )
    #expect(accepted?.sequence == 1)
    #expect(accepted?.milliseconds == 20)
    #expect(ledger.hasTransferred)
    #expect(ledger.candidate == nil)
    let observedLedgerTransition13 = ledger.consume(
        expected: expected, offeredLease: 15, currentLease: 15,
        isCurrentPooledView: true, isAttached: true
    ) == nil
    #expect(observedLedgerTransition13)
    let observedLedgerTransition14 = !ledger.record(identity: expected, expected: expected, sequence: 2,
                           milliseconds: 30, isMainFrame: true, isSpeculative: true,
                           navigationStarted: true)
    #expect(observedLedgerTransition14)
    ledger.invalidate()
    #expect(!ledger.hasTransferred && ledger.candidate == nil)
    let observedLedgerTransition15 = ledger.record(identity: expected, expected: expected, sequence: 0,
                          milliseconds: 0, isMainFrame: true, isSpeculative: true,
                          navigationStarted: true)
    #expect(observedLedgerTransition15)
}

@Test func prewarmSceneLedgerRejectsMalformedIdentityAndStaleNonceAcross160Navigations() {
    let url = URL(string: "https://games.example.test/player?game=sky")!
    var epoch = PlayerNativeDocumentEpochGate()
    var ledger = PlayerPrewarmSceneMilestoneLedger()
    var previousNonce: String?
    for sequence in 0..<160 {
        let nonce = epoch.prepareNavigation()
        let observedLedgerTransition16 = epoch.didStartNavigation()
        #expect(observedLedgerTransition16)
        let now = PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "sky", playerURL: url, documentNonce: nonce,
            credentialFingerprint: "credential-epoch-1", runtimeSessionID: "session-1"
        )
        if let oldNonce = previousNonce {
            let stale = PlayerPrewarmSceneMilestoneLedger.Identity(
                gameID: "sky", playerURL: url, documentNonce: oldNonce,
                credentialFingerprint: "credential-epoch-1", runtimeSessionID: "session-1"
            )
            let observedLedgerTransition17 = !ledger.record(identity: stale, expected: now, sequence: sequence,
                                   milliseconds: 1, isMainFrame: true, isSpeculative: true,
                                   navigationStarted: true)
            #expect(observedLedgerTransition17)
        }
        let observedLedgerTransition18 = ledger.record(identity: now, expected: now, sequence: sequence,
                              milliseconds: 1, isMainFrame: true, isSpeculative: true,
                              navigationStarted: true)
        #expect(observedLedgerTransition18)
        // A new navigation or credential epoch always drops the candidate.
        ledger.invalidate()
        #expect(ledger.candidate == nil)
        previousNonce = nonce
    }
    let invalidNonce = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: "invalid",
        credentialFingerprint: "credential-epoch-1", runtimeSessionID: "session-1"
    )
    let emptySession = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url, documentNonce: String(repeating: "c", count: 32),
        credentialFingerprint: "credential-epoch-1", runtimeSessionID: ""
    )
    let insecureURL = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: URL(string: "http://games.example.test/player")!,
        documentNonce: String(repeating: "c", count: 32),
        credentialFingerprint: "credential-epoch-1", runtimeSessionID: "session-1"
    )
    let malformedURLs = [
        "https://games.example.test/another?game=sky",
        "https://games.example.test/player?game=sky&game=sky",
        "https://games.example.test/player?game=foreign",
        "https://games.example.test/player?game=sky#fragment",
        "https://user:secret@games.example.test/player?game=sky"
    ]
    let forgedURLIdentities = malformedURLs.map { player in
        PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "sky", playerURL: URL(string: player)!,
            documentNonce: String(repeating: "c", count: 32),
            credentialFingerprint: "credential-epoch-1",
            runtimeSessionID: "session-1"
        )
    }
    let invalidSessionIdentities = [
        "contains space", String(repeating: "😀", count: 128),
        String(repeating: "s", count: 129),
        "e\u{301}"
    ].map { session in
        PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "sky", playerURL: url,
            documentNonce: String(repeating: "c", count: 32),
            credentialFingerprint: "credential-epoch-1",
            runtimeSessionID: session
        )
    }
    let overlongCredential = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky", playerURL: url,
        documentNonce: String(repeating: "c", count: 32),
        credentialFingerprint: String(repeating: "x", count: 257),
        runtimeSessionID: "session-1"
    )
    for invalid in [invalidNonce, emptySession, insecureURL, overlongCredential] +
        forgedURLIdentities + invalidSessionIdentities {
        #expect(!invalid.isValid)
        let observedLedgerTransition19 = !ledger.record(identity: invalid, expected: invalid,
                               sequence: 1, milliseconds: 1,
                               isMainFrame: true, isSpeculative: true,
                               navigationStarted: true)
        #expect(observedLedgerTransition19)
    }
}

@Test func prewarmSceneLedgerRequiresCanonicalGameBinding() {
    let nonce = String(repeating: "a", count: 32)
    let legitimate = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "sky",
        playerURL: URL(string: "https://games.example.test/player?game=sky&quality=low")!,
        documentNonce: nonce, credentialFingerprint: "digest",
        runtimeSessionID: "session"
    )
    #expect(legitimate.isValid)
    for rawURL in [
        "https://games.example.test/player?game=other",
        "https://games.example.test/player?quality=low",
        "https://games.example.test/player?game=sky&game=other",
        "https://games.example.test/player?game=sky#stale-document",
        "https://user:secret@games.example.test/player?game=sky",
    ] {
        let identity = PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "sky", playerURL: URL(string: rawURL)!,
            documentNonce: nonce, credentialFingerprint: "digest",
            runtimeSessionID: "session"
        )
        #expect(!identity.isValid)
        var ledger = PlayerPrewarmSceneMilestoneLedger()
        // Even if both observed and expected identities have the same
        // malformed URL, they must never be eligible for transfer.
        let accepted = ledger.record(
            identity: identity, expected: identity,
            sequence: 1, milliseconds: 20, isMainFrame: true,
            isSpeculative: true, navigationStarted: true
        )
        #expect(!accepted)
        #expect(ledger.candidate == nil)
    }
}


@Test func nativeLaunchReducerExhausts160OrderingAndRetirementSchedules() {
    for index in 0..<160 {
        var state = PlayerHostLaunchReducer()
        #expect(state.phase == .navigating)
        let inputMS = 10 + index
        switch index % 4 {
        case 0:
            let nav = state.navigationFinished()
            #expect(nav && state.phase == .documentLoaded)
            let scene = state.sceneSubmitted()
            #expect(scene && state.phase == .sceneSubmitted)
            let input = state.firstInput(milliseconds: inputMS)
            #expect(input && state.phase == .interactive)
        case 1:
            let input = state.firstInput(milliseconds: inputMS)
            #expect(input && state.phase == .interactive)
            let scene = state.sceneSubmitted()
            let nav = state.navigationFinished()
            #expect(scene && nav && state.phase == .interactive)
        case 2:
            let scene = state.sceneSubmitted()
            #expect(scene && state.phase == .sceneSubmitted)
            let nav = state.navigationFinished()
            #expect(nav && state.phase == .sceneSubmitted)
            let input = state.firstInput(milliseconds: inputMS)
            #expect(input && state.phase == .interactive)
        default:
            let scene = state.sceneSubmitted()
            let input = state.firstInput(milliseconds: inputMS)
            let nav = state.navigationFinished()
            #expect(scene && input && nav && state.phase == .interactive)
        }
        #expect(state.observedTerminalNavigation)
        let duplicateNav = state.navigationFinished()
        let duplicateScene = state.sceneSubmitted()
        let duplicateInput = state.firstInput(milliseconds: inputMS + 1)
        #expect(!duplicateNav && !duplicateScene && !duplicateInput)
        #expect(state.phase == .interactive)
        if index.isMultiple(of: 3) {
            state.navigationStarted()
            #expect(state.phase == .navigating)
            #expect(!state.observedTerminalNavigation)
            let freshScene = state.sceneSubmitted()
            let freshInput = state.firstInput(milliseconds: inputMS)
            #expect(freshScene && freshInput && state.phase == .interactive)
        }
        if index.isMultiple(of: 2) {
            let terminated = state.webProcessTerminated()
            #expect(terminated && state.phase == .webProcessTerminated)
        } else {
            state.detach()
            #expect(state.phase == .detached)
        }
        let terminalPhase = state.phase
        #expect(!state.permitsRuntimeEvents)
        state.navigationStarted()
        let staleNav = state.navigationFinished()
        let staleScene = state.sceneSubmitted()
        let staleInput = state.firstInput(milliseconds: inputMS + 3)
        let repeatCrash = state.webProcessTerminated()
        #expect(!staleNav && !staleScene && !staleInput && !repeatCrash)
        #expect(state.phase == terminalPhase)
        #expect(!PlayerHostCallbackDeliveryPolicy.mayDeliver(
            ownsCurrentAttachment: true,
            acceptsRuntimeEvents: state.permitsRuntimeEvents
        ))
    }
}
@Test func nativeLaunchReducerRejects160FatalNavigationAfterEarlyRuntimeSignals() {
    // WebKit may deliver an authenticated renderer or input event before
    // didFinish. A later fatal main-frame failure must still retire the
    // attachment and refuse every subsequent stale runtime callback.
    for index in 0..<160 {
        var state = PlayerHostLaunchReducer()
        if index.isMultiple(of: 2) {
            let scene = state.sceneSubmitted()
            #expect(scene && state.phase == .sceneSubmitted)
        } else {
            let input = state.firstInput(milliseconds: index)
            #expect(input && state.phase == .interactive)
        }
        #expect(!state.observedTerminalNavigation)
        let failure = state.navigationFailed()
        #expect(failure && state.phase == .navigationFailed)
        #expect(state.observedTerminalNavigation)
        #expect(!state.permitsRuntimeEvents)
        let nav = state.navigationFinished()
        let scene = state.sceneSubmitted()
        let input = state.firstInput(milliseconds: index + 1)
        let crash = state.webProcessTerminated()
        #expect(!nav && !scene && !input && !crash)
        state.navigationStarted()
        #expect(state.phase == .navigationFailed)
    }
}

@Test func nativeLaunchReducerRejects160FatalNavigationResurrections() {
    for index in 0..<160 {
        var state = PlayerHostLaunchReducer()
        let failed = state.navigationFailed()
        #expect(failed && state.phase == .navigationFailed)
        state.navigationStarted()
        let nav = state.navigationFinished()
        let scene = state.sceneSubmitted()
        let input = state.firstInput(milliseconds: index)
        let crash = state.webProcessTerminated()
        #expect(!nav && !scene && !input && !crash)
        #expect(state.phase == .navigationFailed)
        #expect(!state.permitsRuntimeEvents)
    }
}

@Test func nativeVerifiedOnlyLeaderboardRejectsProvisionalRankAndForgedPackage() {
    let digest = String(repeating: "a", count: 64)
    let shortDigest = String(repeating: "a", count: 12)
    let payload = """
    {"gameId":"real_game","irHash":"\(shortDigest)","irSha256":"\(digest)",
     "window":"week","metric":"score","order":"desc",
     "rankingScope":"verified_only","attestationAvailable":false,"entries":[]}
    """
    let decoder = JSONDecoder()
    let valid = try? decoder.decode(
        VerifiedOnlyLeaderboardUnavailable.self, from: Data(payload.utf8)
    )
    #expect(valid != nil)
    #expect(valid?.gameID == "real_game")
    #expect(valid?.irSHA256 == digest)
    #expect(valid?.matchesRequest(gameID: "real_game", window: .week) == true)
    #expect(valid?.matchesRequest(gameID: "real_game", window: .all) == false)
    #expect(valid?.matchesRequest(gameID: "another", window: .week) == false)

    // A legacy provisional board or browser-controlled rank cannot be
    // promoted to verified simply by adding a convincing-looking field.
    let malformed = [
        payload.replacingOccurrences(
            of: "\"rankingScope\":\"verified_only\"",
            with: "\"rankingScope\":\"provisional\""),
        payload.replacingOccurrences(
            of: "\"attestationAvailable\":false",
            with: "\"attestationAvailable\":true"),
        payload.replacingOccurrences(
            of: "\"attestationAvailable\":false",
            with: "\"attestationAvailable\":\"false\""),
        payload.replacingOccurrences(
            of: "\"entries\":[]",
            with: "\"entries\":[{\"position\":1,\"score\":999999}]"),
        payload.replacingOccurrences(
            of: "\"entries\":[]", with: "\"entries\":{\"position\":1}"),
        payload.replacingOccurrences(
            of: "\"entries\":[]", with: ""),
        payload.replacingOccurrences(
            of: "\"entries\":[]", with: "\"entries\":[],\"rank\":1"),
        payload.replacingOccurrences(
            of: "\"irHash\":\"\(shortDigest)\"",
            with: "\"irHash\":\"bbbbbbbbbbbb\""),
        payload.replacingOccurrences(
            of: "\"irSha256\":\"\(digest)\"",
            with: "\"irSha256\":\"\(digest.prefix(12))\""),
        payload.replacingOccurrences(
            of: "\"irSha256\":\"\(digest)\"",
            with: "\"irSha256\":\"\(digest.uppercased())\""),
        payload.replacingOccurrences(
            of: "\"gameId\":\"real_game\"",
            with: "\"gameId\":\"../../private\""),
        payload.replacingOccurrences(
            of: "\"window\":\"week\"",
            with: "\"window\":\"last_year\"")
    ]
    for (caseIndex, json) in malformed.enumerated() {
        let decoded = try? decoder.decode(
            VerifiedOnlyLeaderboardUnavailable.self, from: Data(json.utf8)
        )
        #expect(decoded == nil, "malformed board case \(caseIndex) must fail closed")
    }

    for invalid in ["", ".", "..", "bad/path", "bad?window=all",
                    "bad%2Fpath", "emoji💰", String(repeating: "x", count: 129)] {
        #expect(!VerifiedLeaderboardGameIDPolicy.valid(invalid))
    }
    for allowed in ["published-game", "owner_game", "G1"] {
        #expect(VerifiedLeaderboardGameIDPolicy.valid(allowed))
    }
}
@Test func speculativePrewarmSceneRecordCommitsOnlyStrictTrustedV2Document() {
    typealias Capture = PlayerPrewarmSceneLedgerCapturePolicy
    let nonce = String(repeating: "a", count: 32)
    let identity = PlayerPrewarmSceneMilestoneLedger.Identity(
        gameID: "real-game",
        playerURL: URL(string: "https://games.example.test/player?game=real-game&quality=low&presentation=play")!,
        documentNonce: nonce, credentialFingerprint: "native-scope-hash",
        runtimeSessionID: "strict-session-1"
    )
    let valid: [String: Any] = [
        "schema": 2, "type": "player_metric",
        "sessionId": "strict-session-1", "gameId": "real-game",
        "documentNonce": nonce, "metric": "first_scene_render_submit",
        "sequence": 1, "ms": 42
    ]
    var scene = PlayerPrewarmV2SceneMetricGate()
    var ledger = PlayerPrewarmSceneMilestoneLedger()
    #expect(identity.isValid)

    // A rejected untrusted callback must not burn either one-shot slot.
    for mutation in 0..<14 {
        var body = valid
        var trustedFrame = true
        var sameOrigin = true
        var beganNavigation = true
        var credentialCurrent = true
        let speculative = true
        switch mutation {
        case 0: body["schema"] = 1
        case 1: body["documentNonce"] = String(repeating: "b", count: 32)
        case 2: body["gameId"] = "another-game"
        case 3: body["sessionId"] = "foreign-session"
        case 4: body["metric"] = "first_input"
        case 5: body["ms"] = true
        case 6: body["sequence"] = true
        case 7: body["type"] = "verified_run_available"
        case 8: trustedFrame = false
        case 9: sameOrigin = false
        case 10: beganNavigation = false
        case 11: credentialCurrent = false
        case 12: body["sequence"] = 100_001 // malformed high mark never poisons either gate
        default: body["ms"] = 3_600_001 // a too-late scene cannot become readiness
        }
        let accepted = Capture.capture(
            body, identity: identity, currentDocumentNonce: nonce,
            isTrustedMainFrame: trustedFrame, isSameOrigin: sameOrigin,
            navigationStarted: beganNavigation,
            credentialScopeCurrent: credentialCurrent,
            isSpeculative: speculative,
            gate: &scene, ledger: &ledger
        )
        #expect(!accepted)
        #expect(scene.firstMilliseconds == nil)
        #expect(ledger.candidate == nil)
    }
    let notPrewarm = Capture.capture(
        valid, identity: identity, currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true,
        isSpeculative: false, gate: &scene, ledger: &ledger
    )
    #expect(!notPrewarm)
    #expect(scene.firstMilliseconds == nil)
    #expect(ledger.candidate == nil)

    let accepted = Capture.capture(
        valid, identity: identity, currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true,
        isSpeculative: true, gate: &scene, ledger: &ledger
    )
    #expect(accepted)
    #expect(scene.firstMilliseconds == 42)
    #expect(scene.firstSequence == 1)
    #expect(scene.firstSessionID == "strict-session-1")
    #expect(ledger.candidate?.identity == identity)
    let duplicate = Capture.capture(
        valid, identity: identity, currentDocumentNonce: nonce,
        isTrustedMainFrame: true, isSameOrigin: true,
        navigationStarted: true, credentialScopeCurrent: true,
        isSpeculative: true, gate: &scene, ledger: &ledger
    )
    #expect(!duplicate)
    #expect(ledger.candidate?.milliseconds == 42)
}

@Test func speculativePrewarmSceneRecordRejectsStaleDocumentsAcross160Nonces() {
    typealias Capture = PlayerPrewarmSceneLedgerCapturePolicy
    var epoch = PlayerNativeDocumentEpochGate()
    var scene = PlayerPrewarmV2SceneMetricGate()
    var ledger = PlayerPrewarmSceneMilestoneLedger()
    var previousNonce: String?
    for iteration in 1...160 {
        let nonce = epoch.prepareNavigation()
        let began = epoch.didStartNavigation()
        #expect(began)
        scene.reset()
        ledger.invalidate()
        let identity = PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "real-game",
            playerURL: URL(string: "https://games.example.test/player?game=real-game")!,
            documentNonce: nonce, credentialFingerprint: "native-scope",
            runtimeSessionID: "session-1"
        )
        let body: [String: Any] = [
            "schema": 2, "type": "player_metric",
            "sessionId": "session-1", "gameId": "real-game",
            "documentNonce": nonce, "metric": "first_scene_render_submit",
            "sequence": iteration, "ms": 0
        ]
        if let old = previousNonce {
            var staleBody = body
            staleBody["documentNonce"] = old
            let staleAccepted = Capture.capture(
                staleBody, identity: identity, currentDocumentNonce: nonce,
                isTrustedMainFrame: true, isSameOrigin: true,
                navigationStarted: true, credentialScopeCurrent: true,
                isSpeculative: true, gate: &scene, ledger: &ledger
            )
            #expect(!staleAccepted)
            #expect(ledger.candidate == nil)
        }
        let accepted = Capture.capture(
            body, identity: identity, currentDocumentNonce: nonce,
            isTrustedMainFrame: true, isSameOrigin: true,
            navigationStarted: true, credentialScopeCurrent: true,
            isSpeculative: true, gate: &scene, ledger: &ledger
        )
        #expect(accepted)
        #expect(ledger.candidate?.identity.documentNonce == nonce)
        previousNonce = nonce
    }
}

@Test func strictPrewarmAttachedIdentityMatchesOnlyCurrentNativeLeaseAcross160Transfers() {
    typealias Policy = PlayerPrewarmAttachedSceneIdentityPolicy
    let url = URL(string: "https://games.example.test/player?game=sky&quality=low")!
    var ledger = PlayerPrewarmSceneMilestoneLedger()
    for iteration in 1...160 {
        ledger.invalidate()
        let nonce = String(format: "%032x", iteration)
        let identity = PlayerPrewarmSceneMilestoneLedger.Identity(
            gameID: "sky", playerURL: url, documentNonce: nonce,
            credentialFingerprint: "credential-epoch-1",
            runtimeSessionID: "current-session"
        )
        let recorded = ledger.record(
            identity: identity, expected: identity,
            sequence: iteration, milliseconds: 20,
            isMainFrame: true, isSpeculative: true, navigationStarted: true
        )
        #expect(recorded)
        guard let submission = ledger.candidate else {
            Issue.record("Expected one speculative scene candidate")
            continue
        }
        let lease = UInt64(iteration)
        let valid = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        #expect(valid)
        let oldLease = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease + 1,
            isCurrentPooledView: true, isAttached: true
        )
        let otherGame = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "other", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        let otherNonce = Policy.matches(
            submission, currentURL: url,
            currentDocumentNonce: String(repeating: "f", count: 32),
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        let rotatedAuth = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-2",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        let newURL = Policy.matches(
            submission,
            currentURL: URL(string: "https://games.example.test/player?game=sky&quality=high"),
            currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        let unattached = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: false
        )
        let oldView = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: false, isAttached: true
        )
        let missingCredential = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: nil,
            expectedGameID: "sky", offeredLease: lease, currentLease: lease,
            isCurrentPooledView: true, isAttached: true
        )
        let noLease = Policy.matches(
            submission, currentURL: url, currentDocumentNonce: nonce,
            currentCredentialFingerprint: "credential-epoch-1",
            expectedGameID: "sky", offeredLease: 0, currentLease: 0,
            isCurrentPooledView: true, isAttached: true
        )
        #expect(!oldLease && !otherGame && !otherNonce && !rotatedAuth)
        #expect(!newURL && !unattached && !oldView && !missingCredential && !noLease)
        #expect(ledger.candidate == submission) // negatives never consume
        let consumed = ledger.consume(
            expected: identity, offeredLease: lease,
            currentLease: lease, isCurrentPooledView: true, isAttached: true
        )
        #expect(consumed == submission)
        let duplicate = ledger.consume(
            expected: identity, offeredLease: lease,
            currentLease: lease, isCurrentPooledView: true, isAttached: true
        )
        #expect(duplicate == nil)
        #expect(ledger.hasTransferred && ledger.candidate == nil)
    }
}

