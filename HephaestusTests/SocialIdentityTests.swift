import Foundation
import Testing
@testable import Hephaestus

/// Pure rules for names, comment authors and remix offers. These never
/// write to the public backend.
@MainActor
struct SocialIdentityTests {
    // MARK: Display names

    @Test func displayNameIsTrimmed() {
        #expect(DisplayNamePolicy.normalized("  Gavin  ") == "Gavin")
    }

    @Test func displayNameRejectsEmptyLongAndControlCharacters() {
        #expect(DisplayNamePolicy.normalized("   ") == nil)
        #expect(DisplayNamePolicy.normalized(String(repeating: "a", count: 51)) == nil)
        #expect(DisplayNamePolicy.normalized(String(repeating: "a", count: 50)) != nil)
        #expect(DisplayNamePolicy.normalized("Ga\u{0007}vin") == nil)
        #expect(DisplayNamePolicy.normalized("Ga\nvin") == nil)
    }

    @Test func saveNeedsAChangedValidName() {
        #expect(DisplayNamePolicy.canSave(draft: "Nova", current: nil, isSaving: false))
        #expect(!DisplayNamePolicy.canSave(draft: " Nova ", current: "Nova", isSaving: false))
        #expect(!DisplayNamePolicy.canSave(draft: "Nova", current: nil, isSaving: true))
        #expect(!DisplayNamePolicy.canSave(draft: "", current: "Nova", isSaving: false))
    }

    @Test func saveErrorsAreReadable() {
        #expect(DisplayNamePolicy.saveErrorMessage(for: APIError.badStatus(400))
                == DisplayNamePolicy.invalidMessage)
        #expect(DisplayNamePolicy.saveErrorMessage(for: APIError.badStatus(401))
                .contains("expired"))
        #expect(DisplayNamePolicy.saveErrorMessage(for: URLError(.notConnectedToInternet))
                .contains("offline"))
    }

    // MARK: Comment authors

    @Test func viewerSeesYou() {
        #expect(CommentAuthorLabelPolicy.label(
            userID: "user-abc123", viewerID: "user-abc123", displayName: "Nova") == "You")
    }

    @Test func chosenNameWinsOverId() {
        #expect(CommentAuthorLabelPolicy.label(
            userID: "user-abc123", viewerID: "", displayName: "Nova") == "Nova")
    }

    @Test func unnamedAuthorGetsShortTagNotRawId() {
        let label = CommentAuthorLabelPolicy.label(
            userID: "apple:001234.abcd", viewerID: "", displayName: "  ")
        #expect(label == "Player ABCD")
        #expect(CommentAuthorLabelPolicy.unnamedLabel(userID: "") == "Player")
        #expect(CommentAuthorLabelPolicy.unnamedLabel(userID: "--") == "Player")
    }

    @Test func creatorTitleFallsBackToId() {
        #expect(CommentAuthorLabelPolicy.creatorTitle(creatorID: "c1", displayName: nil) == "c1")
        #expect(CommentAuthorLabelPolicy.creatorTitle(creatorID: "c1", displayName: "Nova") == "Nova")
    }

    // MARK: Name lookups

    @Test func lookupsSkipKnownViewerDuplicatesAndInFlight() {
        let ids = CreatorNameDirectory.idsToLookUp(
            ["a", "b", "a", "me", "known", "busy", " ", "c"],
            known: ["known"], inFlight: ["busy"], viewerID: "me")
        #expect(ids == ["a", "b", "c"])
    }

    @Test func lookupsAreBounded() {
        let ids = (0..<40).map { "user\($0)" }
        let picked = CreatorNameDirectory.idsToLookUp(ids, known: [], inFlight: [], viewerID: "")
        #expect(picked.count == CreatorNameDirectory.maximumLookupsPerRequest)
    }

    // MARK: Remix

    @Test func signedOutViewerIsAskedToSignIn() {
        #expect(RemixOfferPolicy.offer(viewerID: "") == .signIn)
        #expect(RemixOfferPolicy.offer(viewerID: "u1") == .check)
    }

    @Test func ineligibleReasonIsShownWhenReadable() {
        #expect(RemixOfferPolicy.ineligibleMessage("remixes are disabled for this game")
                == "remixes are disabled for this game")
        let fallback = RemixOfferPolicy.ineligibleMessage(nil)
        #expect(RemixOfferPolicy.ineligibleMessage("  ") == fallback)
        #expect(RemixOfferPolicy.ineligibleMessage(String(repeating: "x", count: 200)) == fallback)
    }

    @Test func remixErrorsAreReadable() {
        #expect(RemixOfferPolicy.errorMessage(for: APIError.badStatus(403)).contains("allowed"))
        #expect(RemixOfferPolicy.errorMessage(for: URLError(.timedOut)).contains("too long"))
    }

    @Test func remixTitleMatchesServerNaming() {
        #expect(RemixProgressPolicy.remixTitle(parentTitle: "Cat Dash") == "Remix: Cat Dash")
        #expect(RemixProgressPolicy.remixTitle(parentTitle: " ") == "Remix")
    }

    // MARK: Decoding

    @Test func decodesRemixEligibilityAndProfile() throws {
        let eligibility = try JSONDecoder().decode(
            RemixEligibility.self,
            from: Data(#"{"eligible":false,"reason":"not allowed","game_id":"g1"}"#.utf8))
        #expect(!eligibility.eligible)
        #expect(eligibility.reason == "not allowed")

        let profile = try JSONDecoder().decode(
            MyProfile.self,
            from: Data(#"{"user_id":"u1","display_name":"","avatar_url":"","updated_at":"2026-12-15T00:00:00Z"}"#.utf8))
        #expect(profile.chosenName == nil)
    }

    @Test func remixBodyAsksForAutoConfirm() throws {
        let data = try JSONEncoder().encode(RemixGameBody(parent_game_id: "g1"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["parent_game_id"] as? String == "g1")
        #expect(object?["auto_confirm"] as? Bool == true)
    }
}
