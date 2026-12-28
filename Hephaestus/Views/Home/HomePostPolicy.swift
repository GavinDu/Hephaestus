import Foundation

/// Pure rules for what stands around a comic in Discover: a creator header, an
/// action row, a likes line, a caption and a comments link. Only real backend values are shown; a
/// missing count or poster is left out rather than invented.
enum HomePostPolicy {
    /// "1 like", "12 likes", "1,204 likes", or nothing for zero/unknown.
    static func likesLine(_ count: Int?) -> String? {
        guard let count, count > 0 else { return nil }
        return count == 1 ? "1 like" : "\(grouped(count)) likes"
    }

    /// "View 1 comment", "View all 1,204 comments", or a plain "View
    /// comments" when there are none or the backend gave no count.
    static func commentsLine(_ count: Int?) -> String {
        guard let count, count > 0 else { return "View comments" }
        return count == 1 ? "View 1 comment" : "View all \(grouped(count)) comments"
    }

    /// The count after comments the viewer added or deleted here since the
    /// feed was loaded. Never below zero. With no count from the backend
    /// there is nothing to add to: it may not count comments at all.
    static func commentCount(served: Int?, change: Int) -> Int? {
        served.map { max(0, $0 + change) }
    }

    /// "Remixed from Bunny's Carrot Catch by Mika Draws". The name is left
    /// out when the creator hasn't chosen one.
    static func remixLine(_ origin: RemixOrigin?) -> String? {
        guard let origin else { return nil }
        let title = origin.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        guard let name = DisplayNamePolicy.normalized(origin.creator.display_name ?? "") else {
            return "Remixed from \(title)"
        }
        return "Remixed from \(title) by \(name)"
    }

    private static func grouped(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: count)) ?? String(count)
    }

    /// The count after the viewer's own like or unlike, so the line moves
    /// with the heart without waiting for a feed reload. Never below zero.
    static func likeCount(served: Int?, servedLiked: Bool, nowLiked: Bool) -> Int? {
        let base = served ?? 0
        let adjusted: Int
        switch (servedLiked, nowLiked) {
        case (false, true): adjusted = base + 1
        case (true, false): adjusted = base - 1
        default: adjusted = base
        }
        if served == nil && adjusted <= 0 { return nil }
        return max(0, adjusted)
    }

    /// The name in the post header: the creator's chosen name, else their
    /// account id; a game with no owner shows a plain label that is not a
    /// profile link.
    static func creatorName(ownerID: String?, displayName: String?) -> String {
        guard let ownerID = ownerID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !ownerID.isEmpty else { return "Mini game" }
        return CommentAuthorLabelPolicy.creatorTitle(creatorID: ownerID, displayName: displayName)
    }

    /// Up to two letters for the avatar circle when the creator has no
    /// approved avatar image.
    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
            .filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// What VoiceOver reads for a loaded server-made poster.
    static func posterLabel(title: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Game poster" : "Poster for \(name)"
    }

    /// A profile grid tile's value: whether its real poster is on screen.
    static func posterValue(shown: Bool) -> String {
        shown ? "Poster displayed" : "No poster"
    }

    /// "now", "5m", "3h", "2d", "4w" since publishing, like Instagram's
    /// header; nil when the date is missing, unreadable or in the future.
    static func age(publishedAt: String?, now: Date = Date()) -> String? {
        guard let raw = publishedAt, let date = parseDate(raw) else { return nil }
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 0 else { return nil }
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        case ..<604_800: return "\(Int(seconds / 86_400))d"
        default: return "\(Int(seconds / 604_800))w"
        }
    }

    static func parseDate(_ raw: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    /// The caption line under the likes: the creator's caption, else their
    /// one-line idea. Blank text shows nothing.
    static func caption(caption: String?, idea: String?) -> String? {
        if let text = caption?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        return FeedGame.ideaLine(idea)
    }

    struct CreatorBubble: Equatable, Identifiable {
        let id: String
        let name: String
        let avatarURL: String?
    }

    /// The row of creator circles at the top of Discover, in feed order, one
    /// per creator, leaving out the viewer and games with no owner.
    static func creatorBubbles(_ games: [FeedGame], viewerID: String, limit: Int = 12) -> [CreatorBubble] {
        var seen = Set<String>()
        var result: [CreatorBubble] = []
        for game in games {
            guard let owner = game.ownerID?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !owner.isEmpty, owner != viewerID, seen.insert(owner).inserted else { continue }
            result.append(CreatorBubble(
                id: owner,
                name: creatorName(ownerID: owner, displayName: game.creatorDisplayName),
                avatarURL: game.creatorAvatarURL))
            if result.count == limit { break }
        }
        return result
    }

    /// Follow shows in a post header only for a signed-in viewer looking at
    /// someone else's game they don't follow yet.
    static func offersFollow(viewerID: String, ownerID: String?, isFollowing: Bool) -> Bool {
        guard !viewerID.isEmpty, let ownerID, !ownerID.isEmpty, ownerID != viewerID else { return false }
        return !isFollowing
    }

    /// The scopes Discover offers. Following and Friends need an account.
    static func scopes(signedIn: Bool) -> [SocialFeedScope] {
        signedIn ? [.forYou, .following, .friends] : [.forYou]
    }

    /// Whether a game's title, creator or topics hold what someone searches
    /// for. "#cats" finds the topic too; an empty search matches every game.
    static func matches(_ game: FeedGame, query: String) -> Bool {
        var words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.hasPrefix("#") { words.removeFirst() }
        guard !words.isEmpty else { return true }
        return ([game.title, game.creatorDisplayName ?? ""] + (game.topics ?? []))
            .contains { $0.localizedStandardContains(words) }
    }

    static func emptyWords(scope: SocialFeedScope, isSearching: Bool) -> (title: String, hint: String) {
        if isSearching { return ("No games found", "Try another title, creator or topic.") }
        return switch scope {
        case .forYou: ("No games yet", "New games will show up here.")
        case .following: ("No posts from people you follow", "Follow creators from For You to see their games here.")
        case .friends: ("No posts from friends yet", "Friends are creators you follow who follow you back.")
        }
    }

    /// The game to offer after this one: the next on the wall, from the top
    /// again after the last. Nil when there is no other.
    static func game(after id: String, in games: [FeedGame]) -> FeedGame? {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return games.first }
        let next = games[(index + 1) % games.count]
        return next.id == id ? nil : next
    }
}
