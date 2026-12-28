import Foundation
import SwiftUI

/// Independently tested creator-game row layout. Keep actual published
/// titles, provenance and Play actions readable without inventing content.
enum CreatorGameRowLayout {
    static func prefersStacked(
        isIPad: Bool,
        isRegularWidth: Bool,
        isEnlargedText: Bool,
        isAccessibilityText: Bool
    ) -> Bool {
        // Accessibility text always needs the full card width. Enlarged
        // non-accessibility text stacks on iPhone and narrow iPad columns.
        isAccessibilityText || (isEnlargedText && (!isIPad || !isRegularWidth))
    }
}

/// Social write errors are separate from the feed-transport recovery state.
/// Display the actual authorization situation without leaking internal API
/// error descriptions, account identifiers or transport hostnames.
enum FeedSocialErrorPresentation {
    static func message(action: String, error: Error?, signedIn: Bool) -> String {
        guard signedIn else {
            return "Sign in from Profile to use social actions. Your game is still available."
        }
        if let apiError = error as? APIError,
           case let .badStatus(status) = apiError {
            if status == 401 {
                return "Your session has expired. Sign in again from Profile."
            }
            if status == 403 {
                return "This action isn't allowed for this account."
            }
        }
        return "\(action) couldn't be confirmed. Your displayed status has not changed. Check your connection and try again."
    }
}

/// Rules the gallery and the creator screens share.
enum ForYouPageLayout {
    /// A missing, empty or whitespace-only owner is not a creator profile.
    /// In that case a "View profile" button would be a dead accessibility
    /// action because the app has no creator ID to navigate to.
    /// Use this same policy for both visible identity and Follow actions.
    static func hasNavigableCreator(ownerID: String?) -> Bool {
        guard let ownerID else { return false }
        let candidate = ownerID.trimmingCharacters(in: .whitespacesAndNewlines)
        return !candidate.isEmpty &&
            !candidate.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0)
            })
    }

    /// Never offer a destructive Block action against the signed-in
    /// publisher's own identity. The backend still authorizes writes.
    static func canOfferCreatorBlock(ownerID: String?, viewerID: String) -> Bool {
        guard hasNavigableCreator(ownerID: ownerID), let ownerID else { return false }
        let viewer = viewerID.trimmingCharacters(in: .whitespacesAndNewlines)
        return viewer.isEmpty ||
            ownerID.trimmingCharacters(in: .whitespacesAndNewlines) != viewer
    }

    /// A stable per-game palette slot for truthful fallback artwork when no
    /// approved poster/clip exists. Hash through a larger prime first: reducing
    /// modulo a five-color palette inside the loop makes 31 ≡ 1 (mod 5)
    /// and reintroduces the same anagram/same-sum collisions as before.
    static func fallbackPaletteIndex(gameID: String, paletteCount: Int) -> Int {
        guard paletteCount > 0 else { return 0 }
        let hash = gameID.utf8.reduce(0) { partial, byte in
            (partial * 31 + Int(byte)) % 101
        }
        return hash % paletteCount
    }
}
