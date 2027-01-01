import Combine
import Foundation

enum BackendAPIError: LocalizedError {
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let message): message
        }
    }
}

// MARK: - Models (mirror the backend JSON; see docs/API.md)

/// One thing the backend found in a drawing. Mirrors the backend
/// `model.Element` wire shape (`id`, `label`, `kind`, optional `box`), which
/// is sent back unchanged on create so sprites can be cut from the drawing.
struct Element: Codable, Identifiable {
    var id: String
    var label: String
    var kind: String
    var description: String?
    var box: [Double]?
    var confidence: Double?

    var name: String { label }
    var role: String { kind }
}

struct FeedExpressionClaim: Codable, Equatable {
    var text: String
    var confidence: Double
}

struct FeedPlayableExpression: Codable, Equatable {
    var source_type: String
    var source_visibility: String
    var intent: String?
    var chosen_interpretation: String?
    var preserved: [FeedExpressionClaim]?
    var invented: [FeedExpressionClaim]?
    var uncertain: [FeedExpressionClaim]?
    var parent_game_id: String?
    var parent_version: Int?
}

struct FeedGame: Codable, Identifiable {
    var id: String
    var title: String
    var orientation: String?
    var ownerID: String?
    var caption: String?
    /// The creator's one-line idea, shown on the card when they kept it.
    var idea: String?
    var topics: [String]?
    var publishedAt: String?
    var publishedVersion: Int?
    var remixParentID: String?
    var moderationStatus: String?
    var createdAt: String?
    var creatorDisplayName: String?
    var creatorAvatarURL: String?
    var previewPosterURL: String?
    var previewClipURL: String?
    var previewAspect: Double?
    var previewDurationMS: Int?
    var previewDominantColor: String?
    var previewStatus: String?
    var likeCount: Int?
    /// Missing when there are none, or when the backend doesn't count them.
    var commentCount: Int?
    var playStarts: Int?
    var completions: Int?
    var replays: Int?
    var shares: Int?
    var viewerLiked: Bool?
    var viewerSaved: Bool?
    var viewerFollowing: Bool?
    var playableExpression: FeedPlayableExpression?
    /// How the game plays (from its Game IR), shown on the feed card.
    var howItPlays: HowItPlays?
    /// The recipe the game was compiled from, when the backend kept it; a
    /// remix of the game can then change how it plays.
    var recipe: GameRecipe?
    /// The publish-time browser play check, when one ran.
    var playCheck: PlayCheckResult?
    /// The game this one was remixed from, while that can still be opened.
    var remixOf: RemixOrigin?
    /// The comic that tells its story, on a backend that makes them. Only a
    /// feed card carries it.
    var comic: GameComic?

    enum CodingKeys: String, CodingKey {
        case id, game_id, title, orientation, owner_id, caption, idea, topics, published_at, published_version, remix_parent_id, moderation_status, created_at
        case creatorDisplayName = "creator_display_name", creatorAvatarURL = "creator_avatar_url"
        case previewPosterURL = "preview_poster_url", previewClipURL = "preview_clip_url", previewAspect = "preview_aspect"
        case previewDurationMS = "preview_duration_ms", previewDominantColor = "preview_dominant_color", previewStatus = "preview_status"
        case commentCount = "comment_count", remixOf = "remix_of"
        case likeCount = "like_count", playStarts = "play_starts", completions, replays, shares
        case playableExpression = "playable_expression"
        case gameIR = "game_ir"
        case viewerLiked = "viewer_liked", viewerSaved = "viewer_saved", viewerFollowing = "viewer_following"
        case howItPlays = "how_it_plays", recipe, playCheck = "play_check"
        case preview
    }

    /// Game objects (creator profile posts, saved games) carry their preview
    /// as a nested object rather than the feed card's flat fields.
    private struct NestedPreview: Decodable {
        var poster_url: String?
        var clip_url: String?
        var aspect: Double?
        var dominant_color: String?
        var status: String?
    }

    // The backend has used both "id" and "game_id" for games; accept either.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(String.self, forKey: .id), !v.isEmpty {
            id = v
        } else {
            id = try c.decode(String.self, forKey: .game_id)
        }
        title = (try? c.decode(String.self, forKey: .title)) ?? "Untitled Game"
        struct OrientationIR: Decodable { struct Game: Decodable { var orientation: String }; var game: Game }
        orientation = (try? c.decode(String.self, forKey: .orientation))
            ?? (try? c.decode(OrientationIR.self, forKey: .gameIR).game.orientation)
        ownerID = try? c.decode(String.self, forKey: .owner_id)
        caption = try? c.decode(String.self, forKey: .caption)
        idea = Self.ideaLine(try? c.decode(String.self, forKey: .idea))
        topics = try? c.decode([String].self, forKey: .topics)
        publishedAt = try? c.decode(String.self, forKey: .published_at)
        publishedVersion = try? c.decode(Int.self, forKey: .published_version)
        remixParentID = try? c.decode(String.self, forKey: .remix_parent_id)
        moderationStatus = try? c.decode(String.self, forKey: .moderation_status)
        createdAt = try? c.decode(String.self, forKey: .created_at)
        creatorDisplayName = try? c.decode(String.self, forKey: .creatorDisplayName)
        creatorAvatarURL = try? c.decode(String.self, forKey: .creatorAvatarURL)
        previewPosterURL = Self.resolvePreviewURL(try? c.decode(String.self, forKey: .previewPosterURL))
        previewClipURL = Self.resolvePreviewURL(try? c.decode(String.self, forKey: .previewClipURL))
        previewAspect = try? c.decode(Double.self, forKey: .previewAspect)
        previewDurationMS = try? c.decode(Int.self, forKey: .previewDurationMS)
        previewDominantColor = try? c.decode(String.self, forKey: .previewDominantColor)
        previewStatus = try? c.decode(String.self, forKey: .previewStatus)
        if previewPosterURL == nil, previewClipURL == nil,
           let nested = try? c.decode(NestedPreview.self, forKey: .preview) {
            previewPosterURL = Self.resolvePreviewURL(nested.poster_url)
            previewClipURL = Self.resolvePreviewURL(nested.clip_url)
            previewAspect = previewAspect ?? nested.aspect
            previewDominantColor = previewDominantColor ?? nested.dominant_color
            previewStatus = previewStatus ?? nested.status
        }
        likeCount = try? c.decode(Int.self, forKey: .likeCount)
        commentCount = try? c.decode(Int.self, forKey: .commentCount)
        remixOf = try? c.decode(RemixOrigin.self, forKey: .remixOf)
        playStarts = try? c.decode(Int.self, forKey: .playStarts)
        completions = try? c.decode(Int.self, forKey: .completions)
        replays = try? c.decode(Int.self, forKey: .replays)
        shares = try? c.decode(Int.self, forKey: .shares)
        viewerLiked = try? c.decode(Bool.self, forKey: .viewerLiked)
        viewerSaved = try? c.decode(Bool.self, forKey: .viewerSaved)
        viewerFollowing = try? c.decode(Bool.self, forKey: .viewerFollowing)
        playableExpression = try? c.decode(FeedPlayableExpression.self, forKey: .playableExpression)
        howItPlays = (try? c.decode(HowItPlays.self, forKey: .howItPlays))
            ?? (try? c.decode(HowItPlays.GameIRView.self, forKey: .gameIR)).flatMap(HowItPlays.init(gameIR:))
        recipe = try? c.decode(GameRecipe.self, forKey: .recipe)
        playCheck = try? c.decode(PlayCheckResult.self, forKey: .playCheck)
    }

    /// The feed serves same-origin relative asset paths. Resolve those before
    /// handing them to AsyncImage/AVPlayer; accept only HTTPS media URLs.
    static func resolvePreviewURL(_ value: String?) -> String? {
        guard let value, !value.isEmpty,
              let url = URL(string: value, relativeTo: BackendConfig.baseURL)?.absoluteURL,
              url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url.absoluteString
    }

    /// Folds the idea to one trimmed line; blank means no idea line.
    static func ideaLine(_ value: String?) -> String? {
        guard let value else { return nil }
        let line = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    var orientationLabel: String? {
        switch orientation {
        case "portrait": "Portrait game"
        case "landscape": "Landscape game"
        case "any": "Play in either orientation"
        default: nil
        }
    }

    mutating func apply(card: FeedCard) {
        orientation = card.orientation ?? orientation
        ownerID = card.creator.id.isEmpty ? ownerID : card.creator.id
        caption = card.caption ?? caption
        idea = Self.ideaLine(card.idea) ?? idea
        topics = card.topics ?? topics
        creatorDisplayName = card.creator.display_name
        creatorAvatarURL = card.creator.avatar_url
        previewPosterURL = Self.resolvePreviewURL(card.preview.poster_url)
        previewClipURL = Self.resolvePreviewURL(card.preview.clip_url)
        previewAspect = card.preview.aspect
        previewDurationMS = card.preview.duration_ms
        previewDominantColor = card.preview.dominant_color
        previewStatus = card.preview.status
        likeCount = card.stats?.likes
        commentCount = card.stats?.comments
        remixOf = card.remix_of
        comic = card.comic
        playStarts = card.stats?.play_starts
        completions = card.stats?.completions
        replays = card.stats?.replays
        shares = card.stats?.shares
        viewerLiked = card.viewer.liked
        viewerSaved = card.viewer.saved
        viewerFollowing = card.viewer.following
        playableExpression = card.playable_expression ?? playableExpression
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .game_id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(orientation, forKey: .orientation)
        try c.encodeIfPresent(ownerID, forKey: .owner_id)
        try c.encodeIfPresent(caption, forKey: .caption)
        try c.encodeIfPresent(idea, forKey: .idea)
        try c.encodeIfPresent(topics, forKey: .topics)
        try c.encodeIfPresent(publishedAt, forKey: .published_at)
        try c.encodeIfPresent(publishedVersion, forKey: .published_version)
        try c.encodeIfPresent(remixParentID, forKey: .remix_parent_id)
        try c.encodeIfPresent(moderationStatus, forKey: .moderation_status)
        try c.encodeIfPresent(createdAt, forKey: .created_at)
        try c.encodeIfPresent(creatorDisplayName, forKey: .creatorDisplayName)
        try c.encodeIfPresent(creatorAvatarURL, forKey: .creatorAvatarURL)
        try c.encodeIfPresent(previewPosterURL, forKey: .previewPosterURL)
        try c.encodeIfPresent(previewClipURL, forKey: .previewClipURL)
        try c.encodeIfPresent(previewAspect, forKey: .previewAspect)
        try c.encodeIfPresent(previewDurationMS, forKey: .previewDurationMS)
        try c.encodeIfPresent(previewDominantColor, forKey: .previewDominantColor)
        try c.encodeIfPresent(previewStatus, forKey: .previewStatus)
        try c.encodeIfPresent(likeCount, forKey: .likeCount)
        try c.encodeIfPresent(commentCount, forKey: .commentCount)
        try c.encodeIfPresent(remixOf, forKey: .remixOf)
        try c.encodeIfPresent(playStarts, forKey: .playStarts)
        try c.encodeIfPresent(completions, forKey: .completions)
        try c.encodeIfPresent(replays, forKey: .replays)
        try c.encodeIfPresent(shares, forKey: .shares)
        try c.encodeIfPresent(viewerLiked, forKey: .viewerLiked)
        try c.encodeIfPresent(viewerSaved, forKey: .viewerSaved)
        try c.encodeIfPresent(viewerFollowing, forKey: .viewerFollowing)
        try c.encodeIfPresent(playableExpression, forKey: .playableExpression)
        try c.encodeIfPresent(howItPlays, forKey: .howItPlays)
        try c.encodeIfPresent(recipe, forKey: .recipe)
        try c.encodeIfPresent(playCheck, forKey: .playCheck)
    }
}

struct FeedCard: Decodable {
    struct Creator: Decodable { var id: String; var display_name: String?; var avatar_url: String? }
    struct Preview: Decodable {
        var poster_url: String?; var clip_url: String?; var aspect: Double?; var duration_ms: Int?
        var dominant_color: String?; var status: String?
    }
    struct Stats: Decodable { var likes: Int?; var comments: Int?; var play_starts: Int?; var completions: Int?; var replays: Int?; var shares: Int? }
    struct Viewer: Decodable { var liked: Bool; var saved: Bool; var following: Bool }
    var game_id: String
    var title: String
    var orientation: String?
    var caption: String?
    var idea: String?
    var topics: [String]?
    var creator: Creator
    var preview: Preview
    var stats: Stats?
    var viewer: Viewer
    var playable_expression: FeedPlayableExpression?
    var remix_of: RemixOrigin?
    var comic: GameComic?
}

struct FeedResponse: Codable {
    var games: [FeedGame]
    var next_cursor: String?

    enum CodingKeys: String, CodingKey { case games, cards, next_cursor }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var loaded = try c.decodeIfPresent([FeedGame].self, forKey: .games) ?? []
        let cards = (try? c.decode([FeedCard].self, forKey: .cards)) ?? []
        let byID = Dictionary(cards.map { ($0.game_id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in loaded.indices {
            if let card = byID[loaded[index].id] { loaded[index].apply(card: card) }
        }
        games = loaded
        next_cursor = try? c.decode(String.self, forKey: .next_cursor)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(games, forKey: .games)
        try c.encodeIfPresent(next_cursor, forKey: .next_cursor)
    }
}

enum SocialFeedScope: String, CaseIterable, Identifiable {
    case forYou = "for_you"
    case following
    case friends
    var id: String { rawValue }
    var title: String {
        switch self { case .forYou: "For You"; case .following: "Following"; case .friends: "Friends" }
    }
}

struct SocialComment: Decodable, Identifiable {
    var id: String
    var game_id: String
    var user_id: String
    var body: String
    var created_at: String
}

struct CreatorProfile: Decodable {
    var creator_id: String
    /// Name the creator chose (PUT /v1/users/me/profile). Empty or missing
    /// until they set one; callers fall back to an honest generic label.
    var display_name: String?
    var avatar_url: String?
    var posts: [FeedGame]
    var post_count: Int
    var follower_count: Int
    var following_count: Int
    var is_following: Bool
    var is_friend: Bool

    private enum CodingKeys: String, CodingKey {
        case creator_id, display_name, avatar_url, posts, post_count
        case follower_count, following_count, is_following, is_friend
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        creator_id = try c.decode(String.self, forKey: .creator_id)
        display_name = try c.decodeIfPresent(String.self, forKey: .display_name)
        avatar_url = try c.decodeIfPresent(String.self, forKey: .avatar_url)
        // The backend sends null, not an empty list, before a first post.
        posts = try c.decodeIfPresent([FeedGame].self, forKey: .posts) ?? []
        post_count = try c.decode(Int.self, forKey: .post_count)
        follower_count = try c.decode(Int.self, forKey: .follower_count)
        following_count = try c.decode(Int.self, forKey: .following_count)
        is_following = try c.decode(Bool.self, forKey: .is_following)
        is_friend = try c.decode(Bool.self, forKey: .is_friend)
    }
}

// Authenticated Creator Studio data only. Never substitute public creator posts
// for the owner's private draft/project list.
struct CreatorProject: Decodable, Identifiable {
    let gameID: String
    let title: String
    let status: String
    let visibility: String
    let moderationStatus: String?
    let jobStatus: String?
    let createdAt: String
    let updatedAt: String
    let remixParentID: String?
    let publishedVersion: Int?
    let previewPosterURL: String?
    /// Still being made, and posted by itself after that.
    let postsWhenReady: Bool?

    var id: String { gameID }

    /// Owner-project metadata uses the same versioned, often relative poster
    /// routes as the public feed. AsyncImage requires an absolute HTTPS URL.
    /// This does not turn a missing/unapproved preview into a playable clip.
    var resolvedPosterURL: URL? {
        guard let absolute = FeedGame.resolvePreviewURL(previewPosterURL) else { return nil }
        return URL(string: absolute)
    }

    enum CodingKeys: String, CodingKey {
        case gameID = "game_id", title, status, visibility
        case moderationStatus = "moderation_status"
        case jobStatus = "job_status"
        case createdAt = "created_at", updatedAt = "updated_at"
        case remixParentID = "remix_parent_id"
        case publishedVersion = "published_version"
        case previewPosterURL = "preview_poster_url"
        case postsWhenReady = "posts_when_ready"
    }

    /// Where a finished one stands with everyone else.
    var standing: GameStanding {
        GameStanding(isPosted: (publishedVersion ?? 0) > 0, visibility: visibility, moderation: moderationStatus)
    }

    /// Its own creator can play it whoever else can see it.
    var isPlayable: Bool { status == "ready" && moderationStatus != "quarantined" }

    var displayStatus: String {
        if moderationStatus == "pending" { return "Waiting for a check" }
        if moderationStatus == "rejected" { return "Taken down" }
        if moderationStatus == "quarantined" { return "Restricted" }
        switch status {
        case "draft": return "Draft"
        case "generating":
            if postsWhenReady == true { return "Being made, then posted" }
            return jobStatus == "awaiting_confirm" ? "Review design" : "Generating"
        case "ready":
            return visibility == "public" && moderationStatus == "approved"
                ? "Published" : "Ready · private"
        case "failed": return "Failed"
        default: return "Status unavailable"
        }
    }

    var isPubliclyPlayable: Bool {
        status == "ready" && visibility == "public" &&
        moderationStatus == "approved" && (publishedVersion ?? 0) > 0
    }
}

struct CreatorProjectsResponse: Decodable {
    let projects: [CreatorProject]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case projects
        case nextCursor = "next_cursor"
    }
}

struct CreatorDiscoveryEntry: Decodable, Identifiable {
    var creator_id: String
    var post_count: Int
    var topics: [String]
    var id: String { creator_id }
}

struct CreatorDiscoveryResponse: Decodable {
    var creators: [CreatorDiscoveryEntry]
    var next_cursor: String?
}

/// One canonical, validated game-id REST path segment; the backend's
/// published-game IDs are ASCII letters, numbers, '-' and '_', max 128 bytes.
/// Do not interpolate a network/client supplied path into URL() unchecked.
/// One allocation-bounded public GamePackage identifier contract for
/// native player launch, prewarm, Share and verified-only leaderboard reads.
/// Syntax is not authorization, publication status, or replay attestation.
/// Backend/Go ID conformance must remain checked independently.
enum PublishedGameIDPolicy {
    static let maximumUTF8Bytes = 128

    static func valid(_ gameID: String) -> Bool {
        var bytes = 0
        for byte in gameID.utf8 {
            bytes += 1
            guard bytes <= maximumUTF8Bytes,
                  (0x41...0x5a).contains(byte) ||
                  (0x61...0x7a).contains(byte) ||
                  (0x30...0x39).contains(byte) ||
                  byte == 0x2d || byte == 0x5f
            else { return false }
        }
        return bytes > 0
    }
}

/// Source-compatible façade for existing leaderboard-only call sites/tests.
/// The grammar is now owned by PublishedGameIDPolicy, not duplicated here.
enum VerifiedLeaderboardGameIDPolicy {
    static func valid(_ value: String) -> Bool {
        PublishedGameIDPolicy.valid(value)
    }
}

enum VerifiedLeaderboardWindow: String {
    case week
    case all
}

/// Current shipping backend #441 contract is a deliberately EMPTY verified
/// board until an independently authorized server replay worker exists.
/// This model fails closed if the backend/client ever attempts to show an
/// unverified or allegedly attested rank through the empty-board read seam.
/// Future nonempty verified leaderboards require a separately reviewed v2 API.
struct VerifiedOnlyLeaderboardUnavailable: Decodable {
    let gameID: String
    let irSHA256: String
    let window: String
    let metric: String
    let order: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case gameID = "gameId"
        case irHash, irSHA256 = "irSha256", window, metric, order
        case rankingScope, attestationAvailable, entries
    }

    private struct AnyKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let allKeys = try decoder.container(keyedBy: AnyKey.self)
        let exactKeys = Set(CodingKeys.allCases.map(\.stringValue))
        guard Set(allKeys.allKeys.map(\.stringValue)) == exactKeys else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Unknown or missing verified leaderboard fields"
            ))
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let gameID = try c.decode(String.self, forKey: .gameID)
        let irSHA256 = try c.decode(String.self, forKey: .irSHA256)
        let shortHash = try c.decode(String.self, forKey: .irHash)
        let window = try c.decode(String.self, forKey: .window)
        let metric = try c.decode(String.self, forKey: .metric)
        let order = try c.decode(String.self, forKey: .order)
        let scope = try c.decode(String.self, forKey: .rankingScope)
        let available = try c.decode(Bool.self, forKey: .attestationAvailable)
        let entries = try c.nestedUnkeyedContainer(forKey: .entries)
        let hashBytes = Array(irSHA256.utf8)
        let validHash = hashBytes.count == 64 && hashBytes.allSatisfy { byte in
            (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte)
        }
        let metricBytes = Array(metric.utf8)
        let validMetric = (1...32).contains(metricBytes.count) &&
            metricBytes.allSatisfy { byte in
                (0x61...0x7a).contains(byte) ||
                (0x30...0x39).contains(byte) || byte == 0x5f
            }
        guard VerifiedLeaderboardGameIDPolicy.valid(gameID),
              validHash, shortHash == String(irSHA256.prefix(12)),
              window == VerifiedLeaderboardWindow.week.rawValue ||
                  window == VerifiedLeaderboardWindow.all.rawValue,
              validMetric, order == "asc" || order == "desc",
              scope == "verified_only", !available, entries.isAtEnd
        else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Untrusted or unavailable verified-only leaderboard contract"
            ))
        }
        self.gameID = gameID
        self.irSHA256 = irSHA256
        self.window = window
        self.metric = metric
        self.order = order
    }

    func matchesRequest(gameID requestedID: String, window requestedWindow: VerifiedLeaderboardWindow) -> Bool {
        VerifiedLeaderboardGameIDPolicy.valid(requestedID) &&
            gameID == requestedID && window == requestedWindow.rawValue
    }
}

struct VerifiedRunResult: Decodable, Identifiable {
    let runID: String
    let gameID: String
    let status: String
    let result: Outcome?
    let rank: Rank?
    // These fields may only come from the authenticated server result API.
    // Historical browser-provided status/score records omit these fields.
    let attested: Bool?
    let rankingScope: String?
    let evidenceStatus: String?

    var id: String { runID }

    struct Outcome: Decodable {
        let won: Bool
        let score: Int
        let durationMS: Int
        let completedAt: String?

        enum CodingKeys: String, CodingKey {
            case won, score
            case durationMS = "durationMs"
            case completedAt
        }
    }

    struct Rank: Decodable {
        let scope: String
        let position: Int
        let total: Int?
    }

    enum CodingKeys: String, CodingKey {
        case runID = "runId"
        case gameID = "gameId"
        case status, result, rank, attested, rankingScope, evidenceStatus
    }

    // Browser-controlled status, score and ranking hints are not proof of
    // independent semantic replay. Fail closed until the backend has a
    // genuinely server-issued attestation with matching provenance.
    var isVerified: Bool {
        status == "verified" &&
        result != nil &&
        attested == true &&
        rankingScope == "verified_only" &&
        evidenceStatus == "verified"
    }
}

struct IngestResult: Codable {
    var ingest_id: String
    var elements: [Element]
    var guessed_intent: String?
}

struct DesignDoc: Codable {
    var title: String
    var plot: String?
    var mechanics: String?
    var controls: [String]?
    var win_condition: String?
    var lose_condition: String?
    var music_mood: String?
}

struct JobStatus: Codable {
    var job_id: String
    var game_id: String
    var status: String // queued | running | awaiting_confirm | done | failed
    var design_doc: DesignDoc?
    var error: String?
}

struct GameDetail: Codable {
    var game_id: String
    var title: String?
    var status: String?
    var job_id: String?
    /// The publish-time browser play check, on a backend that runs one.
    var play_check: PlayCheckResult?
    var visibility: String?
    var moderation_status: String?
    var published_at: String?
    var idea: String?
    var caption: String?
    var topics: [String]?
    var remix_allowed: Bool?

    var standing: GameStanding {
        GameStanding(isPosted: published_at != nil, visibility: visibility, moderation: moderation_status)
    }
}

struct CreateGameResponse: Codable {
    var game: GameDetail
    var job: JobStatus
}

// MARK: - API client

/// A refused request whose fixed error code the UI explains.
protocol BackendRejection: Error {}
extension ContentKitRejection: BackendRejection {}

enum APIError: Error, LocalizedError {
    case badStatus(Int)
    case decoding(Error)
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "Backend returned HTTP \(code)."
        case .decoding: return "Couldn't read the backend reply. Please try again."
        case .invalidInput(let message): return message
        }
    }
}

/// Opaque creator IDs are a *single* URL path component, never URL syntax.
/// Syntactic admission only: server authorization and revocation are separate.
/// Namespaced account IDs (e.g. "auth0|subject") retain their exact bytes,
/// but their reserved separators are percent-encoded on the wire.
enum BackendAPICreatorPathSegmentPolicy {
    private static let upperHex = Array("0123456789ABCDEF".utf8)

    static func encoded(_ creatorID: String) -> String? {
        // The real Apple-signed backend accepts opaque Unicode subjects and
        // prefixes them with "apple:". Never silently collapse them to ASCII
        // or normalize owner identity. Bound bytes BEFORE any transformation.
        var byteCount = 0
        for _ in creatorID.utf8 {
            guard byteCount < 128 else { return nil }
            byteCount += 1
        }
        guard byteCount > 0, creatorID != ".", creatorID != ".." else {
            return nil
        }
        // Raw delimiters can be double-unescaped by proxies or alter a
        // resource path. Whitespace/control IDs also disagree with Go's
        // creator handler (which trims PathValue); decline them explicitly.
        for scalar in creatorID.unicodeScalars {
            guard !CharacterSet.controlCharacters.contains(scalar),
                  !CharacterSet.whitespacesAndNewlines.contains(scalar),
                  scalar != "/", scalar != "\\", scalar != "%",
                  scalar != "?", scalar != "#" else { return nil }
        }
        // Encode UTF-8 bytes directly as RFC3986 path-segment data. The only
        // unescaped bytes are [A-Za-z0-9._~-]; output is <=384 ASCII bytes.
        // This is syntactic admission, never creator authorization.
        var pathBytes: [UInt8] = []
        pathBytes.reserveCapacity(byteCount * 3)
        for byte in creatorID.utf8 {
            switch byte {
            case 48...57, 65...90, 97...122, 45, 46, 95, 126:
                pathBytes.append(byte)
            default:
                pathBytes.append(37) // %
                pathBytes.append(upperHex[Int(byte >> 4)])
                pathBytes.append(upperHex[Int(byte & 0x0F)])
            }
        }
        return String(bytes: pathBytes, encoding: .utf8)
    }
}

/// Fixed, privacy-safe classification for shared API request logs.
///
/// A published game ID, creator ID, replay ID, bearer token, query string,
/// URL host, NSError domain or localized error must never enter DevLog text.
/// This controls diagnostics only; it never changes URLSession behavior.
enum BackendAPIDiagnosticPolicy {
    enum TransportFailure: String {
        case timeout
        case offline
        case cancelled
        case interrupted
        case other
    }

    enum Outcome {
        case success(status: Int, bytes: Int)
        case rejected(status: Int)
        case decoding
        case transport(TransportFailure)
    }

    static func transportFailure(for error: Error) -> TransportFailure {
        guard let network = error as? URLError else { return .other }
        switch network.code {
        case .timedOut:
            return .timeout
        case .notConnectedToInternet:
            return .offline
        case .cancelled:
            return .cancelled
        case .networkConnectionLost, .cannotConnectToHost, .cannotFindHost:
            return .interrupted
        default:
            return .other
        }
    }

    static func routeBucket(for endpoint: URL?) -> String {
        guard let path = endpoint?.path else { return "other" }
        if path == "/healthz" || path == "/health" { return "health" }
        if path == "/v1/feed" || path.hasPrefix("/v1/feed/") { return "feed" }
        if path.hasPrefix("/v1/runs/") { return "run" }
        if path.hasPrefix("/v1/games/") || path == "/v1/games" { return "game" }
        if path.hasPrefix("/v1/users/") { return "account" }
        if path.hasPrefix("/v1/creators/") { return "creator" }
        if path.hasPrefix("/v1/jobs/") { return "job" }
        if path == "/v1/ingest" { return "ingest" }
        if path.hasPrefix("/v1/") { return "api" }
        return "other"
    }

    static func message(
        httpMethod: String?, endpoint: URL?,
        elapsedMilliseconds: Int, outcome: Outcome
    ) -> String {
        // Do not uppercase/interpolate arbitrary caller-owned method text.
        let method: String
        switch httpMethod {
        case "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD":
            method = httpMethod!
        default:
            method = "OTHER"
        }
        let duration = min(max(0, elapsedMilliseconds), 600_000)
        let base = "\(method) \(routeBucket(for: endpoint))"
        switch outcome {
        case .success(let status, let bytes):
            let safeStatus = min(max(-1, status), 999)
            let safeBytes = min(max(0, bytes), 100_000_000)
            return "\(base) -> \(safeStatus) (\(duration)ms, \(safeBytes) B)"
        case .rejected(let status):
            return "\(base) -> \(min(max(-1, status), 999)) (\(duration)ms)"
        case .decoding:
            return "\(base) decode_failed (\(duration)ms)"
        case .transport(let category):
            return "\(base) transport_\(category.rawValue) (\(duration)ms)"
        }
    }
}

/// Thin async client for the DoodleQuest backend. One shared instance.
/// Identity is derived from a Keychain-backed bearer token. The legacy
/// X-User-ID header is disabled unless a developer explicitly opts in.
@MainActor
final class BackendAPI: ObservableObject {
    static let shared = BackendAPI()

    @Published private(set) var isHealthy = false

    private let session = URLSession.shared
    // A public feed must leave loading with an actionable retry even when a
    // connection stays open without completing. Do not apply these budgets to
    // creator uploads or generation requests.
    private let feedSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    #if DEBUG
    // Long enough for a server that is waking up, but always an end: a stalled
    // connection must not leave the sign-in button spinning.
    private let signInSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()
    #endif

    private func url(_ path: String) -> URL {
        URL(string: BackendConfig.baseURL.absoluteString + "/" + path)!
    }

    private func makeRequest(_ path: String, method: String = "GET", body: Encodable? = nil) throws -> URLRequest {
        var req = URLRequest(url: url(path))
        req.httpMethod = method
        BackendConfig.applyAuthentication(to: &req)
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }
        return req
    }

    /// `rejection` may turn a refused request into a typed error, for the
    /// few endpoints whose fixed error codes the UI explains.
    private func send<T: Decodable>(
        _ type: T.Type, _ req: URLRequest, using transport: URLSession? = nil,
        rejection: ((Int, Data) -> (any BackendRejection)?)? = nil
    ) async throws -> T {
        let started = Date()
        do {
            let (data, resp) = try await (transport ?? session).data(for: req)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                DevLog.error(.api, BackendAPIDiagnosticPolicy.message(
                    httpMethod: req.httpMethod, endpoint: req.url,
                    elapsedMilliseconds: ms, outcome: .rejected(status: status)
                ))
                if let refused = rejection?(status, data) { throw refused }
                throw APIError.badStatus(status)
            }
            DevLog.info(.api, BackendAPIDiagnosticPolicy.message(
                httpMethod: req.httpMethod, endpoint: req.url,
                elapsedMilliseconds: ms, outcome: .success(status: status, bytes: data.count)
            ))
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                DevLog.error(.api, BackendAPIDiagnosticPolicy.message(
                    httpMethod: req.httpMethod, endpoint: req.url,
                    elapsedMilliseconds: ms, outcome: .decoding
                ))
                throw APIError.decoding(error)
            }
        } catch let err as APIError {
            throw err
        } catch let err as any BackendRejection {
            throw err
        } catch {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DevLog.error(.api, BackendAPIDiagnosticPolicy.message(
                httpMethod: req.httpMethod, endpoint: req.url,
                elapsedMilliseconds: ms,
                outcome: .transport(BackendAPIDiagnosticPolicy.transportFailure(for: error))
            ))
            throw error
        }
    }

    // MARK: - Endpoints

    func checkHealth() async {
        do {
            let req = try makeRequest("healthz")
            let (data, _) = try await session.data(for: req)
            isHealthy = (try? JSONDecoder().decode([String: String].self, from: data))?["status"] == "ok"
            DevLog.info(.api, "healthz -> \(isHealthy ? "ok" : "unexpected body")")
        } catch {
            isHealthy = false
            DevLog.warn(.api, "healthz transport_\(BackendAPIDiagnosticPolicy.transportFailure(for: error).rawValue)")
        }
    }

    private struct ActionResponse: Decodable {
        var following: Bool?
        var saved: Bool?
        var accepted: Bool?
        var report_id: String?
        var status: String?
    }
    private struct CommentsResponse: Decodable { var comments: [SocialComment] }
    private struct CommentResponse: Decodable { var comment: SocialComment }
    private struct PostResponse: Decodable { var post: FeedGame }
    struct PublishBody: Encodable {
        var caption: String
        var topics: [String]
        var remix_parent_id: String?
        var allow_remixes: Bool = false
        /// The creator's one-line idea, shown on the game's card. Omitted
        /// when they leave it off.
        var idea: String? = nil
        /// The backend makes the comic of the creator's pictures and story.
        /// They can change it afterwards.
        var default_comic = true
    }
    private struct PostEditBody: Encodable {
        var idea: String
        var caption: String
        var topics: [String]
        var allow_remixes: Bool
    }
    private struct EditedPostResponse: Decodable { var post: GameDetail }
    private struct VisibilityBody: Encodable {
        var visibility: String
        var group_ids: [String] = []
    }
    private struct ReactionBody: Encodable { var reaction: String }
    private struct CommentBody: Encodable { var body: String }
    private struct ReportBody: Encodable { var reason: String }
    private struct FeedbackBody: Encodable { var kind: String }
    private struct TopicPreferencesBody: Encodable { var muted_topics: [String] }
    private struct TopicPreferencesResponse: Decodable { var muted_topics: [String] }
    struct FeedPreferences: Decodable { var muted_topics: [String]; var not_interested_game_ids: [String] }
    struct ModerationAppealResponse: Decodable {
        var appeal_id: String
        var status: String
        var message: String
    }
    struct ModerationContactResponse: Decodable {
        var contact_url: String
        var contact_email: String
        var appeals_endpoint: String
        var external_contact_configured: Bool
    }
    private struct ModerationAppealBody: Encodable { var reason: String }
    private struct EventBody: Encodable { var event_id: String; var game_id: String; var kind: String; var duration_ms: Int; var expected_duration_ms: Int; var preview_dwell_ms: Int = 0; var time_to_interactive_ms: Int = 0; var time_to_first_input_ms: Int = 0; var frame_time_p95_ms: Int = 0; var frame_time_avg_ms: Int = 0; var frame_count: Int = 0 }

    // MARK: - Sign in with Apple (#10)

    struct AppleSignInResponse: Decodable {
        var access_token: String
        var token_type: String
        var expires_in: Int
        var subject: String
    }
    struct DeleteAccountResponse: Decodable {
        var deleted: Bool
        var subject: String
    }
    private struct AppleSignInBody: Encodable { var identity_token: String }

    /// Exchanges a verified Apple identity token for a backend session
    /// token. The server verifies the token against Apple's keys; this
    /// method never invents an identity. The caller stores the returned
    /// access token in Keychain via BackendConfig.
    func signInWithApple(identityToken: String) async throws -> AppleSignInResponse {
        let req = try makeRequest("v1/auth/apple", method: "POST", body: AppleSignInBody(identity_token: identityToken))
        return try await send(AppleSignInResponse.self, req)
    }

    #if DEBUG
    // MARK: - Access code sign-in (test builds only)

    struct AccessCodeSignInResponse: Decodable {
        var access_token: String
        var expires_in: Int
        var subject: String
    }
    private struct AccessCodeSignInBody: Encodable { var access_code: String; var device_key: String }

    /// Trades the server's access code for the same kind of session as Apple
    /// sign-in. The account comes from `deviceKey`; see AccessCodeSignIn.
    func signInWithAccessCode(_ code: String, deviceKey: String) async throws -> AccessCodeSignInResponse {
        let req = try makeRequest("v1/auth/web", method: "POST",
                                  body: AccessCodeSignInBody(access_code: code, device_key: deviceKey))
        return try await send(AccessCodeSignInResponse.self, req, using: signInSession) { status, data in
            AccessCodeRejection.from(status: status, body: data)
        }
    }
    #endif

    /// Deletes the signed-in account server-side (social data purged,
    /// subject tombstoned). The caller clears the local session after.
    func deleteAccount() async throws -> DeleteAccountResponse {
        let req = try makeRequest("v1/users/me", method: "DELETE")
        return try await send(DeleteAccountResponse.self, req)
    }

    func fetchFeed(scope: SocialFeedScope = .forYou, cursor: String? = nil) async throws -> FeedResponse {
        var path = "v1/feed?scope=\(scope.rawValue)&limit=20"
        if let cursor, !cursor.isEmpty { path += "&cursor=\(cursor)" }
        let req = try makeRequest(path)
        do {
            return try await send(FeedResponse.self, req, using: feedSession)
        } catch {
            // The public feed sometimes takes longer than the transport budget
            // while a cold production worker starts. Retry only transient
            // network failures, never invalid responses, HTTP errors or a
            // cancelled request. The UI remains actionable if retry fails.
            guard let urlError = error as? URLError,
                  [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(urlError.code) else {
                throw error
            }
            try Task.checkCancellation()
            try await Task.sleep(for: .seconds(1))
            return try await send(FeedResponse.self, req, using: feedSession)
        }
    }

    /// Read only the backend's truthful EMPTY verified-only board. Never
    /// silently substitute the legacy provisional (browser-claimed) board.
    /// This method intentionally exposes no numeric rank or attested score.
    func fetchUnavailableVerifiedLeaderboard(
        gameID: String, expectedIRSHA256: String,
        window: VerifiedLeaderboardWindow = .week
    ) async throws -> VerifiedOnlyLeaderboardUnavailable {
        guard VerifiedLeaderboardGameIDPolicy.valid(gameID),
              expectedIRSHA256.utf8.count == 64,
              expectedIRSHA256.utf8.allSatisfy({ byte in
                  (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte)
              })
        else {
            throw APIError.invalidInput("Invalid game or published IR identity.")
        }
        let req = try makeRequest(
            "v1/games/\(gameID)/leaderboard/verified?window=\(window.rawValue)"
        )
        let response = try await send(VerifiedOnlyLeaderboardUnavailable.self, req)
        guard response.matchesRequest(gameID: gameID, window: window),
              response.irSHA256 == expectedIRSHA256 else {
            throw APIError.invalidInput("Verified leaderboard package identity mismatch.")
        }
        return response
    }

    func fetchVerifiedRunResult(runID: String) async throws -> VerifiedRunResult {
        // The direct caller also validates: a Unicode/oversized or dot-segment
        // identifier must never become a browser-controlled URL path.
        guard PlayerNativeRuntimeIdentifierPolicy.validRunID(runID) else {
            throw APIError.invalidInput("Invalid run identifier.")
        }
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encodedRunID = runID.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw APIError.invalidInput("Invalid run identifier.")
        }
        let req = try makeRequest("v1/runs/\(encodedRunID)/result")
        return try await send(VerifiedRunResult.self, req)
    }

    func setFollowing(_ creatorID: String, following: Bool) async throws {
        guard let segment = BackendAPICreatorPathSegmentPolicy.encoded(creatorID) else {
            throw APIError.invalidInput("Invalid creator identifier.")
        }
        let method = following ? "POST" : "DELETE"
        let req = try makeRequest("v1/users/\(segment)/follow", method: method)
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func fetchSavedGames() async throws -> [FeedGame] {
        let req = try makeRequest("v1/users/me/saved")
        return try await send(FeedResponse.self, req).games
    }

    func fetchMyProjects(status: String = "all", cursor: String? = nil) async throws -> CreatorProjectsResponse {
        var components = URLComponents(
            url: url("v1/users/me/projects"), resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "status", value: status)
        ]
        if let cursor, !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        components.queryItems = items
        guard let endpoint = components.url else {
            throw APIError.invalidInput("Invalid projects URL.")
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        BackendConfig.applyAuthentication(to: &request)
        return try await send(CreatorProjectsResponse.self, request)
    }

    func setSaved(_ gameID: String, saved: Bool) async throws {
        let method = saved ? "POST" : "DELETE"
        let req = try makeRequest("v1/games/\(gameID)/save", method: method)
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func setReaction(_ gameID: String, reaction: String?) async throws {
        let req: URLRequest
        if let reaction {
            req = try makeRequest("v1/games/\(gameID)/reactions", method: "POST", body: ReactionBody(reaction: reaction))
        } else {
            req = try makeRequest("v1/games/\(gameID)/reactions", method: "DELETE")
        }
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func fetchComments(gameID: String) async throws -> [SocialComment] {
        let req = try makeRequest("v1/games/\(gameID)/comments")
        return try await send(CommentsResponse.self, req).comments
    }

    func addComment(gameID: String, body: String, idempotencyKey: String) async throws -> SocialComment {
        var req = try makeRequest("v1/games/\(gameID)/comments", method: "POST", body: CommentBody(body: body))
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        return try await send(CommentResponse.self, req).comment
    }

    func deleteComment(gameID: String, commentID: String) async throws {
        let req = try makeRequest("v1/games/\(gameID)/comments/\(commentID)", method: "DELETE")
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func reportGame(gameID: String, reason: String) async throws {
        let req = try makeRequest("v1/games/\(gameID)/report", method: "POST", body: ReportBody(reason: reason))
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    /// Submit an appeal for a creator-owned game that has been rejected or quarantined.
    /// The backend queues the appeal for moderator review; this does not restore publication.
    func submitModerationAppeal(gameID: String, reason: String) async throws -> ModerationAppealResponse {
        let boundedReason = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(1000))
        guard !boundedReason.isEmpty else {
            throw BackendAPIError.invalidInput("Appeal reason is required.")
        }
        let req = try makeRequest(
            "v1/games/\(gameID)/moderation-appeals",
            method: "POST",
            body: ModerationAppealBody(reason: boundedReason)
        )
        return try await send(ModerationAppealResponse.self, req)
    }

    func fetchModerationContact() async throws -> ModerationContactResponse {
        let req = try makeRequest("v1/moderation/contact")
        return try await send(ModerationContactResponse.self, req)
    }

    func blockCreator(_ creatorID: String, blocked: Bool) async throws {
        guard let segment = BackendAPICreatorPathSegmentPolicy.encoded(creatorID) else {
            throw APIError.invalidInput("Invalid creator identifier.")
        }
        let method = blocked ? "POST" : "DELETE"
        let req = try makeRequest("v1/users/\(segment)/block", method: method)
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func markNotInterested(gameID: String) async throws {
        let req = try makeRequest("v1/games/\(gameID)/feedback", method: "POST", body: FeedbackBody(kind: "not_interested"))
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func fetchFeedPreferences() async throws -> FeedPreferences {
        let req = try makeRequest("v1/users/me/preferences")
        return try await send(FeedPreferences.self, req)
    }

    func setMutedTopics(_ topics: [String]) async throws {
        let req = try makeRequest("v1/users/me/preferences/topics", method: "PUT",
                                  body: TopicPreferencesBody(muted_topics: topics))
        let _: TopicPreferencesResponse = try await send(TopicPreferencesResponse.self, req)
    }

    func resetFeedPreferences() async throws {
        let req = try makeRequest("v1/users/me/preferences", method: "DELETE")
        let _: ActionResponse = try await send(ActionResponse.self, req)
    }

    func trackSocialEvent(gameID: String, kind: String, durationMS: Int = 0, expectedMS: Int = 0, previewDwellMS: Int = 0, timeToInteractiveMS: Int = 0, timeToFirstInputMS: Int = 0, frameTimeP95MS: Int = 0, frameTimeAvgMS: Int = 0, frameCount: Int = 0, eventID: String = UUID().uuidString, expectedMetricCredentialFingerprint: String? = nil) async {
        // Native WKWebView metric tasks can be revoked at any suspension
        // boundary. A cancelled client request is NOT server event deletion.
        guard !Task<Never, Never>.isCancelled,
              let req = try? makeRequest("v1/telemetry/social-event", method: "POST",
                                         body: EventBody(event_id: eventID, game_id: gameID, kind: kind, duration_ms: durationMS, expected_duration_ms: expectedMS, preview_dwell_ms: previewDwellMS, time_to_interactive_ms: timeToInteractiveMS, time_to_first_input_ms: timeToFirstInputMS, frame_time_p95_ms: frameTimeP95MS, frame_time_avg_ms: frameTimeAvgMS, frame_count: frameCount)) else { return }
        if let expectedMetricCredentialFingerprint {
            guard BackendConfig.metricCredentialMatches(
                expected: expectedMetricCredentialFingerprint, request: req,
                current: BackendConfig.currentSessionFingerprint()
            ) else { return }
        }
        guard !Task<Never, Never>.isCancelled else { return }
        // URLSession.data(for:) cooperatively observes Swift Task.cancel().
        _ = try? await session.data(for: req)
    }

    func fetchCreatorProfile(id: String) async throws -> CreatorProfile {
        guard let segment = BackendAPICreatorPathSegmentPolicy.encoded(id) else {
            throw APIError.invalidInput("Invalid creator identifier.")
        }
        let req = try makeRequest("v1/users/\(segment)")
        return try await send(CreatorProfile.self, req)
    }

    func fetchCreators(query: String = "", topic: String = "", cursor: String? = nil) async throws -> CreatorDiscoveryResponse {
        guard let components = URLComponents(url: url("v1/creators"), resolvingAgainstBaseURL: false) else {
            throw APIError.badStatus(-1)
        }
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "20")]
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty { items.append(URLQueryItem(name: "q", value: trimmedQuery)) }
        if !trimmedTopic.isEmpty { items.append(URLQueryItem(name: "topic", value: trimmedTopic)) }
        if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        var requestComponents = components
        requestComponents.queryItems = items
        guard let requestURL = requestComponents.url else { throw APIError.badStatus(-1) }
        var request = URLRequest(url: requestURL)
        request.httpMethod = "GET"
        BackendConfig.applyAuthentication(to: &request)
        return try await send(CreatorDiscoveryResponse.self, request)
    }

    /// Posts a finished private game with the comic the backend makes for it.
    func publishPost(gameID: String, remixParentID: String? = nil, idea: String? = nil) async throws {
        let body = PublishBody(caption: "", topics: [], remix_parent_id: remixParentID, allow_remixes: true, idea: idea)
        let req = try makeRequest("v1/games/\(gameID)/publish", method: "POST", body: body)
        _ = try await send(PostResponse.self, req)
    }

    /// Changes the words of the creator's own post.
    func editPost(gameID: String, idea: String, caption: String, topics: [String],
                  allowRemixes: Bool) async throws -> GameDetail {
        guard PublishedGameIDPolicy.valid(gameID) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        let body = PostEditBody(idea: idea, caption: caption, topics: topics, allow_remixes: allowRemixes)
        let req = try makeRequest("v1/games/\(gameID)/post", method: "PUT", body: body)
        return try await send(EditedPostResponse.self, req).post
    }

    /// Takes the creator's own post out of sight, or puts it back as it was.
    func setVisibility(gameID: String, isPublic: Bool) async throws {
        guard PublishedGameIDPolicy.valid(gameID) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        let req = try makeRequest("v1/games/\(gameID)/visibility", method: "POST",
                                  body: VisibilityBody(visibility: isPublic ? "public" : "private"))
        _ = try await send(GameDetail.self, req)
    }

    // MARK: - Comics

    private struct ComicStatusReply: Decodable { var status: String }

    private func comicPath(_ gameID: String) throws -> String {
        guard PublishedGameIDPolicy.valid(gameID) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        return "v1/games/\(gameID)/comic"
    }

    /// Everything the creator could put in a game's comic, laid out. A
    /// backend without comics answers 404, and the choice is not offered.
    func fetchComicDraft(gameID: String) async throws -> ComicDraft {
        let req = try makeRequest(comicPath(gameID) + "/draft")
        return ComicDraft(try await send(ComicDraftReply.self, req))
    }

    /// Changes the comic of a posted game and answers where it stands: it
    /// usually shows only once reviewed.
    func saveComic(gameID: String, comic: ComicChoice) async throws -> String {
        let req = try makeRequest(comicPath(gameID), method: "PUT", body: comic)
        return try await send(ComicStatusReply.self, req, rejection: { status, data in
            ComicRejection.from(status: status, body: data)
        }).status
    }

    /// Takes the creator's comic down at once.
    func removeComic(gameID: String) async throws {
        let req = try makeRequest(comicPath(gameID), method: "DELETE")
        _ = try await send(ComicStatusReply.self, req)
    }

    // MARK: - Player telemetry + incidents (detect-and-fix flow)

    /// One telemetry report, mirroring the web runtime's beacon payload
    /// so the backend files web and native player events in one store.
    struct PlayerTelemetryReport: Encodable {
        var gameId: String
        var runtimeVersion: String
        var kind: String
        var name: String
        var message: String
        var stack: String = ""
        var logTail: [String] = []
        /// Test-feedback correlation id (docs/TESTING_FRAMEWORK.md §6);
        /// nil for ordinary sessions. Lets backend incidents be filtered
        /// to one simulator/physical run.
        var runId: String?

        /// Defense in depth: even a future caller constructing a report
        /// with raw DevLog lines cannot put those lines on the wire.
        /// This is a transport privacy invariant, not an error-redaction
        /// policy for the separately audited typed message field.
        func sanitizedForTransport() -> Self {
            var redacted = self
            redacted.logTail = []
            return redacted
        }
    }

    /// Fire-and-forget: telemetry must never fail the user, so errors
    /// are swallowed by design (the dev log keeps the local record).
    func postPlayerTelemetry(_ report: PlayerTelemetryReport) async {
        guard let req = try? makeRequest(
            "v1/telemetry/runtime-error", method: "POST",
            body: report.sanitizedForTransport()
        ) else { return }
        _ = try? await session.data(for: req)
    }

    struct IngestBody: Encodable {
        var images: [[String: String]]
        var keywords: [String]
    }

    /// Analyze a drawing photo. `imageData` should be JPEG/PNG bytes.
    func ingest(imageData: Data, keywords: [String]) async throws -> IngestResult {
        let dataURL = "data:image/jpeg;base64," + imageData.base64EncodedString()
        let body = IngestBody(images: [["data_url": dataURL]], keywords: keywords)
        let req = try makeRequest("v1/ingest", method: "POST", body: body)
        return try await send(IngestResult.self, req)
    }

    struct CreateGameBody: Encodable {
        /// Omitted for a game made from a typed idea with no picture; the
        /// backend then reads the hero, goodie and hazard from `intent`.
        var ingest_id: String?
        var elements: [Element]
        var intent: String
        /// Build straight to a playable game with no design confirmation.
        var auto_confirm = true
        /// The creator's genre (how it plays) and style (how it looks).
        /// Omitted when nil, so the backend picks as before.
        var genre: String? = nil
        var style: String? = nil
        /// The creator's own pictures, notes and story beats. Replaces
        /// `ingest_id` and `elements`; omitted when nil.
        var content: ContentKit? = nil
        /// The creator's answers to the short questions; omitted when nil.
        var template: TemplatePick? = nil
        /// How the backend posts the game, with its comic, once it is ready.
        /// Omitted, the game stays private.
        var post: PostPlan? = nil
        /// The same for a request that is sent again (`CreateRequestName`).
        var request_id: String? = nil
    }

    /// The words a new game is posted with. The backend adds its comic.
    struct PostPlan: Encodable, Equatable {
        /// The creator's own idea line, or nil when they wrote none.
        var idea: String?
        var allow_remixes = true
    }

    /// One answer as plain text, as every backend takes it, and several as a
    /// list.
    struct OneOrMore: Encodable, Equatable, ExpressibleByStringLiteral {
        var ids: [String]

        init(ids: [String]) { self.ids = ids }
        init(stringLiteral value: String) { ids = [value] }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            if ids.count == 1 { try container.encode(ids[0]) } else { try container.encode(ids) }
        }
    }

    /// Answers from `TemplateCatalog`. They go with any game; a world with
    /// nothing of the creator's own is a whole ready-made game.
    struct TemplatePick: Encodable, Equatable {
        var play: String? = nil
        var pack: String? = nil
        var title: String? = nil
        var hero: String? = nil
        var `catch`: [String]? = nil
        var dodge: OneOrMore? = nil
        /// Which kind of adventure ("treasure").
        var adventure: String? = nil
        /// An adventure's places, in order, and who is met on the way.
        var trail: [String]? = nil
        var meet: [String]? = nil
        var level: String? = nil
        var length: String? = nil
        var surprise: String? = nil
        var progress: String? = nil
        /// What the hero is and where a picture was taken, as subjects of
        /// the catalog ("cat" for a cat called Mochi), so the story fits.
        var heroKind: String? = nil
        var placeKind: String? = nil

        enum CodingKeys: String, CodingKey {
            case play, pack, title, adventure, hero, `catch`, dodge, trail, meet, level, length, surprise, progress
            case heroKind = "hero_kind", placeKind = "place_kind"
        }

        /// The creator's answers beyond the world, look and name. What they
        /// did not answer is left out: the backend has the same defaults.
        init(play: String? = nil, pack: String? = nil, title: String? = nil,
             answers: (String) -> [String] = { _ in [] }) {
            self.play = play
            self.pack = pack
            self.title = title
            hero = answers("hero").first
            func several(_ id: String) -> [String]? {
                let picked = answers(id)
                return picked.isEmpty ? nil : picked
            }
            `catch` = several("catch")
            trail = several("trail")
            meet = several("meet")
            dodge = several("dodge").map(OneOrMore.init(ids:))
            adventure = answers("adventure").first
            level = answers("level").first
            length = answers("length").first
            surprise = answers("surprise").first
            progress = answers("progress").first
        }
    }

    /// A creator's own material for a game. Whatever is in it is kept, and
    /// generation fills only what is left open.
    struct ContentKit: Encodable {
        var assets: [ContentAsset]
        /// Plot beats, in order, kept word for word.
        var story: [String]? = nil
        var title: String? = nil
        var mood: String? = nil
        /// "suggested" for lines the app wrote and the creator let stand.
        var story_from: String? = nil
    }

    /// A picture (with an optional caption) or a note, never both.
    struct ContentAsset: Encodable {
        struct Image: Encodable {
            var data_url: String

            init(jpeg: Data) {
                data_url = "data:image/jpeg;base64," + jpeg.base64EncodedString()
            }

            /// A subject already cut out, see-through around it.
            init(cutout png: Data) {
                data_url = "data:image/png;base64," + png.base64EncodedString()
            }
        }

        var image: Image? = nil
        var text: String? = nil
        var caption: String? = nil
        var role: String? = nil
        /// How much of a cut-off person shows (`CreateFigure`).
        var figure: String? = nil
        /// "end" for a friend who is found last.
        var at: String? = nil
    }

    /// Makes a game. With `post` in the request the backend posts it too,
    /// whether or not the app is still open.
    func createGame(_ body: CreateGameBody) async throws -> CreateGameResponse {
        let req = try makeRequest("v1/games", method: "POST", body: body)
        return try await send(CreateGameResponse.self, req, rejection: { status, data in
            ContentKitRejection.from(status: status, body: data)
        })
    }

    /// The genre and style catalog. A backend without one answers 404,
    /// and the remix sheet then simply hides the looks.
    func fetchGenres() async throws -> GenreCatalog {
        let req = try makeRequest("v1/genres")
        return try await send(GenreCatalog.self, req, using: feedSession)
    }

    /// The guided questions and everything Create needs to recommend a
    /// game. A backend without them answers with an error or its web page,
    /// neither of which decodes, and Create then takes pictures and an
    /// idea alone.
    func fetchTemplates() async throws -> TemplateCatalog {
        let req = try makeRequest("v1/templates")
        return try await send(TemplateCatalog.self, req, using: feedSession)
    }

    /// GET /v1/games/{id}: the creator's own game, including its play check.
    func fetchGameDetail(id: String) async throws -> GameDetail {
        guard PublishedGameIDPolicy.valid(id) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        let req = try makeRequest("v1/games/\(id)")
        return try await send(GameDetail.self, req)
    }

    func fetchJob(id: String) async throws -> JobStatus {
        let req = try makeRequest("v1/jobs/\(id)")
        return try await send(JobStatus.self, req)
    }

    struct EmptyBody: Encodable {}

    // MARK: - Your profile and remix

    /// The signed-in creator's own name. The server answers with an empty
    /// name until one is set.
    func fetchMyProfile() async throws -> MyProfile {
        let req = try makeRequest("v1/users/me/profile")
        return try await send(MyProfile.self, req)
    }

    /// Sets the public name shown on the creator's games and comments.
    func updateMyProfile(displayName: String) async throws -> MyProfile {
        guard let name = DisplayNamePolicy.normalized(displayName) else {
            throw APIError.invalidInput(DisplayNamePolicy.invalidMessage)
        }
        // PUT replaces both fields; keep an avatar set elsewhere.
        let avatar = (try? await fetchMyProfile())?.avatar_url ?? ""
        let req = try makeRequest("v1/users/me/profile", method: "PUT",
                                  body: MyProfileBody(display_name: name, avatar_url: avatar))
        return try await send(MyProfile.self, req)
    }

    /// The signed-in creator's inbox, newest first. A backend without one
    /// fails in a way `ActivityInboxPolicy.meansUnsupported` recognizes.
    func fetchActivity(limit: Int = 20, cursor: String? = nil) async throws -> ActivityResponse {
        var path = "v1/users/me/activity?limit=\(limit)"
        if let cursor, !cursor.isEmpty { path += "&cursor=\(cursor)" }
        let req = try makeRequest(path)
        return try await send(ActivityResponse.self, req, using: feedSession)
    }

    /// Marks everything up to and including `through` (a row's `created_at`)
    /// as seen and returns how many rows are still unread.
    func markActivitySeen(through: String) async throws -> Int {
        let req = try makeRequest("v1/users/me/activity/seen", method: "POST",
                                  body: ActivitySeenBody(seen_through: through))
        return try await send(ActivitySeenResponse.self, req).unread_count
    }

    /// Advisory preflight; POST /v1/games checks the same policy again.
    func fetchRemixEligibility(gameID: String) async throws -> RemixEligibility {
        guard PublishedGameIDPolicy.valid(gameID) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        let req = try makeRequest("v1/games/\(gameID)/remix-eligibility")
        return try await send(RemixEligibility.self, req)
    }

    /// Starts a remix of a published game. The backend keeps the parent's
    /// gameplay, records the lineage, and posts it when `post` says so.
    func createRemix(_ body: RemixGameBody) async throws -> CreateGameResponse {
        guard PublishedGameIDPolicy.valid(body.parent_game_id) else {
            throw APIError.invalidInput("Invalid game identifier.")
        }
        let req = try makeRequest("v1/games", method: "POST", body: body)
        return try await send(CreateGameResponse.self, req)
    }

    /// Confirm the design doc; generation resumes afterwards.
    func confirmGame(id: String) async throws {
        let req = try makeRequest("v1/games/\(id)/confirm", method: "POST", body: EmptyBody())
        let _: JobStatus = try await send(JobStatus.self, req)
    }
}
