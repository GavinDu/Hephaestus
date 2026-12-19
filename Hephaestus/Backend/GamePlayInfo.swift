import Foundation

// How a generated game plays, its recipe and its play check, as the Go
// backend reports them. Kept as plain data and pure policy so the feed card,
// the remix sheet, the Create screen and the tests agree.

/// How a game plays, read from its Game IR: the `genre:` and `mechanic:`
/// tags the recipe compiler writes, and the controls hint the player shows.
struct HowItPlays: Codable, Equatable {
    var genre: String?
    var mechanic: String?
    var hint: String?

    /// Decodes the parts of a Game IR document this needs; anything missing
    /// is nil, and a game with no tags or hint has no HowItPlays at all.
    struct GameIRView: Decodable {
        struct Metadata: Decodable { var tags: [String]? }
        struct Experience: Decodable {
            struct Controls: Decodable { var hint: String? }
            var controls: Controls?
        }
        var metadata: Metadata?
        var experience: Experience?
    }

    init(genre: String?, mechanic: String?, hint: String?) {
        self.genre = genre
        self.mechanic = mechanic
        self.hint = hint
    }

    init?(gameIR: GameIRView) {
        let tags = gameIR.metadata?.tags ?? []
        func tag(_ prefix: String) -> String? {
            tags.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        let hint = gameIR.experience?.controls?.hint?
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        genre = tag("genre:")
        mechanic = tag("mechanic:")
        self.hint = (hint?.isEmpty ?? true) ? nil : hint
        if genre == nil && mechanic == nil && self.hint == nil { return nil }
    }

    /// The short kind of game shown on a feed card: "Tap game", "Catch game".
    var label: String? {
        switch mechanic {
        case "pop", "whack": return "Tap game"
        case "catch": return "Catch game"
        case "dodge": return "Catch and dodge"
        case "survive": return "Dodge game"
        default:
            switch genre {
            case "tap": return "Tap game"
            case "falling": return "Catch game"
            default: return nil
            }
        }
    }

    /// The SF Symbol shown with the label.
    var symbol: String {
        genre == "tap" || mechanic == "pop" || mechanic == "whack"
            ? "hand.tap.fill" : "arrow.down.to.line"
    }

    /// The one line a card shows: the kind of game, then how to play it.
    var line: String? {
        switch (label, hint) {
        case let (label?, hint?): return "\(label) · \(hint)"
        case let (label?, nil): return label
        case let (nil, hint?): return hint
        default: return nil
        }
    }
}

/// The recipe a published game was compiled from (`recipe` on the game).
/// Only the fields a remix can change, and the roles that decide which
/// changes make sense, are read.
struct GameRecipe: Codable, Equatable {
    struct Actor: Codable, Equatable { var name: String }
    var title: String?
    var genre: String?
    var style: String?
    var pace: String?
    var goal: Int?
    var lives: Int?
    var risk: String?
    var controls: String?
    var goodies: [Actor]?
    var hazards: [Actor]?

    var hasGoodies: Bool { !(goodies ?? []).isEmpty }
    var hasHazards: Bool { !(hazards ?? []).isEmpty }
}

/// `recipe_changes` on POST /v1/games for a remix. Empty fields are left
/// out, and the backend keeps the parent's value.
struct RecipeChanges: Encodable, Equatable {
    var pace: String?
    var goal: Int?
    var lives: Int?
    var risk: String?

    var isEmpty: Bool { pace == nil && goal == nil && lives == nil && risk == nil }
}

/// The gameplay a creator picks for a remix, starting from the parent's
/// recipe. Only what differs from the parent goes on the wire.
struct RemixGameplayDraft: Equatable {
    static let paces = ["calm", "normal", "fast"]
    // The backend clamps goals to these ranges (catch goals count goodies;
    // a game with only hazards is won by surviving that many seconds) and
    // lives to 1...5.
    static let catchGoals = 5...30
    static let surviveGoals = 15...90
    static let livesRange = 1...5

    let parent: GameRecipe
    var genre: String
    var pace: String
    var goal: Int
    var lives: Int
    var gentleHazards: Bool
    /// The parent's values as first shown, so an untouched field is never
    /// sent even where the parent's recipe left it to its default.
    private let start: Snapshot

    private struct Snapshot: Equatable {
        var genre: String
        var pace: String
        var goal: Int
        var lives: Int
        var gentleHazards: Bool
    }

    init(parent: GameRecipe) {
        self.parent = parent
        let range = parent.hasGoodies ? Self.catchGoals : Self.surviveGoals
        let goal = parent.goal ?? (parent.hasGoodies ? 12 : 30)
        let lives = parent.lives ?? 3
        let snapshot = Snapshot(
            genre: parent.genre ?? "falling",
            pace: parent.pace ?? "normal",
            goal: min(max(goal, range.lowerBound), range.upperBound),
            lives: min(max(lives, Self.livesRange.lowerBound), Self.livesRange.upperBound),
            gentleHazards: parent.risk == "low")
        start = snapshot
        genre = snapshot.genre
        pace = snapshot.pace
        self.goal = snapshot.goal
        self.lives = snapshot.lives
        gentleHazards = snapshot.gentleHazards
    }

    var goalRange: ClosedRange<Int> { parent.hasGoodies ? Self.catchGoals : Self.surviveGoals }
    var goalLabel: String { parent.hasGoodies ? "Goal: catch \(goal)" : "Survive \(goal) seconds" }
    var showsLives: Bool { parent.hasHazards }

    /// A tap game needs something to tap, so a game with only hazards
    /// cannot become one.
    func allows(genre id: String) -> Bool {
        id != "tap" || parent.hasGoodies
    }

    /// The genre to send: nil when unchanged.
    var genreChange: String? { genre == start.genre ? nil : genre }

    var changes: RecipeChanges {
        var c = RecipeChanges()
        if pace != start.pace { c.pace = pace }
        if goal != start.goal { c.goal = goal }
        if showsLives, lives != start.lives { c.lives = lives }
        if showsLives, gentleHazards != start.gentleHazards { c.risk = gentleHazards ? "low" : "normal" }
        return c
    }

    var changesGameplay: Bool { genreChange != nil || !changes.isEmpty }

    static func paceName(_ id: String) -> String {
        switch id {
        case "calm": return "Calm"
        case "fast": return "Fast"
        default: return "Normal"
        }
    }
}

/// What the publish-time browser play check saw (`play_check` on a game).
struct PlayCheckResult: Codable, Equatable {
    var status: String
    var browser: String?
    var first_reward_ms: Int?
    var problems: [String]?
    var checked_at: String?

    var passed: Bool { status == "passed" }
}

enum PlayCheckPresentation {
    /// The line shown once a game passed: "Played and checked: first point
    /// after 1.2 s."
    static func passedLine(_ check: PlayCheckResult) -> String? {
        guard check.passed else { return nil }
        guard let ms = check.first_reward_ms, ms >= 0 else { return "Played and checked before publishing." }
        let seconds = Double(ms) / 1000
        return String(format: "Played and checked: first point after %.1f s.", seconds)
    }

    /// The backend's own words for a failure. Only these known lines are
    /// shown; anything else gets a general line, because a worker's
    /// evidence can carry implementation details.
    static let knownProblems: Set<String> = [
        "the game did not start cleanly in the browser",
        "the game showed a blank screen",
        "the game stopped responding while the bot played",
        "the score never changed while the bot played",
        "the browser did not play the game",
    ]

    static func failureMessage(_ check: PlayCheckResult?) -> String? {
        guard let check, !check.passed else { return nil }
        let known = (check.problems ?? []).filter { knownProblems.contains($0) }
        guard let first = known.first else {
            return "We played your game before publishing and it didn't work yet, so it wasn't published. Try again or change your idea."
        }
        return "We played your game before publishing and \(first), so it wasn't published. Try again or change your idea."
    }
}
