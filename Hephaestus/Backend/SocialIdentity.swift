import Combine
import Foundation

// MARK: - Your profile

/// GET/PUT /v1/users/me/profile. The server returns an empty name until
/// the creator chooses one.
struct MyProfile: Decodable, Equatable {
    var user_id: String
    var display_name: String?
    var avatar_url: String?

    var chosenName: String? {
        DisplayNamePolicy.normalized(display_name ?? "")
    }
}

struct MyProfileBody: Encodable {
    var display_name: String
    var avatar_url: String
}

/// The backend accepts 1 to 50 characters after trimming. Control
/// characters are refused here so a name can never break a label.
enum DisplayNamePolicy {
    static let maximumCharacters = 50
    static let invalidMessage = "Use 1 to 50 letters, numbers or symbols."

    static func normalized(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maximumCharacters,
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { return nil }
        return name
    }

    static func canSave(draft: String, current: String?, isSaving: Bool) -> Bool {
        guard !isSaving, let name = normalized(draft) else { return false }
        return name != current
    }

    static func saveErrorMessage(for error: Error) -> String {
        if let api = error as? APIError {
            switch api {
            case .invalidInput: return invalidMessage
            case .badStatus(400): return invalidMessage
            case .badStatus(401): return "Your session has expired. Sign out and sign in again."
            case .badStatus(429): return "Too many changes. Try again in a little while."
            default: break
            }
        }
        if let network = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost].contains(network.code) {
            return "You're offline. Reconnect and try again."
        }
        return "Your name couldn't be saved. Try again."
    }
}

// MARK: - Names on comments and creators

/// Who wrote a comment, in words. The viewer's own comments read "You";
/// others show their chosen name, or a neutral "Player" label with a short
/// tag from the real account id so two unnamed players stay distinct.
enum CommentAuthorLabelPolicy {
    static func label(userID: String, viewerID: String, displayName: String?) -> String {
        let id = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !viewerID.isEmpty, id == viewerID { return "You" }
        if let name = DisplayNamePolicy.normalized(displayName ?? "") { return name }
        return unnamedLabel(userID: id)
    }

    static func unnamedLabel(userID: String) -> String {
        let scalars: [Unicode.Scalar] = userID.unicodeScalars.filter {
            $0.isASCII && CharacterSet.alphanumerics.contains($0)
        }
        let tag = String(String.UnicodeScalarView(scalars.suffix(4)))
        return tag.isEmpty ? "Player" : "Player \(tag.uppercased())"
    }

    /// A creator header shows the chosen name, then the real account id.
    static func creatorTitle(creatorID: String, displayName: String?) -> String {
        DisplayNamePolicy.normalized(displayName ?? "") ?? creatorID
    }
}

/// Looks up chosen names for account ids that appear without one (comment
/// authors). Results are cached for the session; a failed lookup is left
/// unnamed rather than retried in a loop.
@MainActor
final class CreatorNameDirectory: ObservableObject {
    static let shared = CreatorNameDirectory()

    /// id -> chosen name, or "" when the account has none.
    @Published private(set) var names: [String: String] = [:]
    private var inFlight = Set<String>()
    /// Bound the lookups one sheet can start.
    static let maximumLookupsPerRequest = 12

    func displayName(for userID: String) -> String? {
        guard let name = names[userID], !name.isEmpty else { return nil }
        return name
    }

    func remember(userID: String, displayName: String?) {
        guard !userID.isEmpty else { return }
        names[userID] = DisplayNamePolicy.normalized(displayName ?? "") ?? ""
    }

    func forgetAll() {
        names = [:]
    }

    static func idsToLookUp(_ ids: [String], known: Set<String>, inFlight: Set<String>,
                            viewerID: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in ids {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id != viewerID, !known.contains(id),
                  !inFlight.contains(id), seen.insert(id).inserted,
                  BackendAPICreatorPathSegmentPolicy.encoded(id) != nil else { continue }
            result.append(id)
            if result.count == maximumLookupsPerRequest { break }
        }
        return result
    }

    func resolve(_ ids: [String]) async {
        let pending = Self.idsToLookUp(ids, known: Set(names.keys), inFlight: inFlight,
                                       viewerID: BackendConfig.currentUserID)
        guard !pending.isEmpty else { return }
        inFlight.formUnion(pending)
        defer { inFlight.subtract(pending) }
        for id in pending {
            guard !Task.isCancelled else { return }
            if let profile = try? await BackendAPI.shared.fetchCreatorProfile(id: id) {
                remember(userID: id, displayName: profile.display_name)
            }
        }
    }
}

// MARK: - Remix

struct RemixEligibility: Decodable, Equatable {
    var eligible: Bool
    var reason: String?
    var game_id: String?
}

/// POST /v1/games with a parent. Elements and gameplay come from the
/// parent on the server; the remix builds straight through.
struct RemixGameBody: Encodable {
    var parent_game_id: String
    var auto_confirm = true
    /// A new way to play for a remix of a game that kept its recipe.
    /// Omitted when nil, so the remix plays like its parent.
    var genre: String? = nil
    var recipe_changes: RecipeChanges? = nil
    /// As in `CreateGameBody`.
    var post: BackendAPI.PostPlan? = nil
    var request_id: String? = nil

    init(parent_game_id: String, genre: String? = nil, recipe_changes: RecipeChanges? = nil,
         post: BackendAPI.PostPlan? = nil) {
        self.parent_game_id = parent_game_id
        self.genre = genre
        self.recipe_changes = recipe_changes
        self.post = post
    }
}

/// What the Remix action may offer for a post.
enum RemixOfferPolicy {
    enum Offer: Equatable {
        case signIn
        case check
    }

    static func offer(viewerID: String) -> Offer {
        viewerID.isEmpty ? .signIn : .check
    }

    /// The server's eligibility reason is plain text written for people,
    /// but keep it short and single-line before showing it.
    static func ineligibleMessage(_ reason: String?) -> String {
        let fallback = "This creator hasn't allowed remixes of this game."
        guard let reason else { return fallback }
        let line = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, line.count <= 160,
              !line.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { return fallback }
        return line
    }

    static func errorMessage(for error: Error) -> String {
        if let api = error as? APIError, case let .badStatus(status) = api {
            switch status {
            case 401: return "Your session has expired. Sign in again from Profile."
            case 403: return "This creator hasn't allowed remixes of this game."
            case 404: return "This game isn't available any more."
            case 400: return "Those gameplay changes don't make a playable game. Try different ones."
            case 409: return "This game can't be remixed yet."
            case 429: return "Too many requests. Try again in a little while."
            default: break
            }
        }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You're offline. Reconnect and try again."
            case .timedOut:
                return "The game service is taking too long. Try again."
            default: break
            }
        }
        return "Remixing isn't available right now. Try again."
    }
}
