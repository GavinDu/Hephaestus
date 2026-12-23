import Foundation

// MARK: - Remix credit

/// The game a post was remixed from, as the feed card gives it. The backend
/// leaves it out once that game can't be opened any more.
struct RemixOrigin: Codable, Equatable {
    struct Creator: Codable, Equatable {
        var id: String
        var display_name: String?
        var avatar_url: String?
    }

    var game_id: String
    var title: String
    var creator: Creator
}

// MARK: - Activity

/// One row of GET /v1/users/me/activity: who did what to one of the
/// creator's games, or to their profile.
struct ActivityItem: Decodable, Identifiable {
    enum Kind: String, Decodable {
        case like, comment, follow, remix
    }

    struct Actor: Decodable, Equatable {
        var id: String
        var display_name: String?
        var avatar_url: String?
    }

    struct Comment: Decodable, Equatable {
        var id: String
        var body: String
    }

    var id: String
    var kind: Kind
    var actor: Actor
    /// The creator's own game; missing for a follow.
    var game: FeedGame?
    var reaction: String?
    var comment: Comment?
    /// The new game somebody made from `game`.
    var remix: FeedGame?
    /// Missing for likes and follows made before the backend kept times.
    var created_at: String?
    var unread: Bool
}

struct ActivityResponse: Decodable {
    var activity: [ActivityItem]
    var unread_count: Int
    var next_cursor: String?

    private enum CodingKeys: String, CodingKey { case activity, unread_count, next_cursor }

    /// A row this version can't read (a newer kind, say) is skipped instead
    /// of hiding the whole inbox.
    private struct Lossy: Decodable {
        var item: ActivityItem?
        init(from decoder: Decoder) throws { item = try? ActivityItem(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activity = try c.decode([Lossy].self, forKey: .activity).compactMap(\.item)
        unread_count = try c.decode(Int.self, forKey: .unread_count)
        next_cursor = try? c.decode(String.self, forKey: .next_cursor)
    }
}

struct ActivitySeenBody: Encodable { var seen_through: String }

struct ActivitySeenResponse: Decodable { var unread_count: Int }

/// Pure rules for the activity inbox.
enum ActivityInboxPolicy {
    /// What a tap on a row opens.
    enum Destination {
        case creator(String)
        case comments(FeedGame)
        case play(FeedGame)
    }

    static func destination(_ item: ActivityItem) -> Destination {
        switch item.kind {
        case .comment:
            if let game = item.game { return .comments(game) }
        case .like:
            if let game = item.game { return .play(game) }
        case .remix:
            if let remix = item.remix { return .play(remix) }
        case .follow:
            break
        }
        return .creator(item.actor.id)
    }

    static func actorName(_ item: ActivityItem) -> String {
        CommentAuthorLabelPolicy.label(userID: item.actor.id, viewerID: "",
                                       displayName: item.actor.display_name)
    }

    /// The rest of the sentence after the person's name.
    static func sentence(_ item: ActivityItem) -> String {
        let title = item.game?.title ?? "Untitled Game"
        switch item.kind {
        case .like:
            switch item.reaction {
            case nil, "like": return "liked your game \(title)."
            case "love": return "loved your game \(title)."
            default: return "reacted to your game \(title)."
            }
        case .comment:
            let body = (item.comment?.body ?? "")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return body.isEmpty ? "commented on \(title)." : "commented on \(title): \(body)"
        case .follow:
            return "started following you."
        case .remix:
            return "remixed your game \(title)."
        }
    }

    /// The game whose poster the row shows: the remix itself for a remix.
    static func pictured(_ item: ActivityItem) -> FeedGame? {
        item.kind == .remix ? (item.remix ?? item.game) : item.game
    }

    static func spokenLabel(_ item: ActivityItem, now: Date = Date()) -> String {
        let age = HomePostPolicy.age(publishedAt: item.created_at, now: now).map { " \($0)" } ?? ""
        return (item.unread ? "New. " : "") + "\(actorName(item)) \(sentence(item))\(age)"
    }

    /// The number on the Home button; nothing when all is read.
    static func badge(_ unread: Int) -> String? {
        guard unread > 0 else { return nil }
        return unread > 99 ? "99+" : String(unread)
    }

    static func spokenBadge(_ unread: Int) -> String {
        unread > 0 ? "\(unread) new" : "Nothing new"
    }

    /// The time to send as "seen": the newest row's own time, exactly as the
    /// backend wrote it. Rows arrive newest first; rows without a time come
    /// last and are never unread.
    static func seenThrough(_ items: [ActivityItem]) -> String? {
        items.lazy.compactMap(\.created_at).first
    }

    /// Whether the error means this backend has no inbox at all. Older
    /// deployments answer an unknown address with their web page, which is
    /// not readable as activity; anything else may be a passing failure.
    static func meansUnsupported(_ error: Error) -> Bool {
        guard let api = error as? APIError else { return false }
        switch api {
        case .decoding, .badStatus(404): return true
        default: return false
        }
    }

    static func errorMessage(for error: Error) -> String {
        if let api = error as? APIError, case .badStatus(401) = api {
            return "Your session has expired. Sign in again from Profile."
        }
        if let network = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost].contains(network.code) {
            return "You're offline. Reconnect and try again."
        }
        return "Your activity isn't available right now. Try again in a moment."
    }
}
