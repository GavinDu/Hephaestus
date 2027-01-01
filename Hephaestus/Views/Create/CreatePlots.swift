import Foundation

/// A story that links what a creator added: who does what, and why. The
/// words have slots that `CreateGame` fills with their own cast, so a new
/// name shows at once.
struct CreatePlot: Equatable {
    /// Which of the shapes it is ("search").
    var id: String
    /// Names for the game, the best first.
    var titles: [String]
    /// What it is about, in a sentence.
    var premise: String
    /// What happens, in order. Shown in the game and its comic.
    var beats: [String]
    var roles: [UUID: CreateContentRole] = [:]
    /// The other one it is about, and who is found at the end.
    var other: UUID?
    var mood = CreateContentMood.playful
    /// The kind of adventure it suits, where the server has kinds.
    var kind = "friends"
    /// The links it is built on, the strongest first.
    var links: [CreateLink] = []
    var score = 0.0

    /// The pictures with the parts it gives them, where the creator gave
    /// none and picked nobody ready-made for that part.
    func casting(_ pieces: [CreateRecommender.Piece], own: TemplateSelection) -> [CreateRecommender.Piece] {
        pieces.map { piece in
            var piece = piece
            if piece.role == nil, let role = roles[piece.id] {
                let question = CreateDraft.castRoles.first { $0.value == role }?.key
                if !["hero", "catch", "dodge"].contains(question) || !own.isAnswered(question ?? "") { piece.role = role }
            }
            return piece
        }
    }
}

/// Makes plots by rule from the things in a creator's photos and videos and
/// the links between them. No model is asked.
enum CreatePlots {
    typealias Piece = CreateRecommender.Piece

    /// Everything the shapes choose from.
    private struct Cast {
        var pieces: [Piece]
        var fit: CreateFit
        var links: [CreateLink]
        var trouble: Set<UUID>
        /// The creator picked a ready-made hero, so no picture plays them.
        var heroIsReadyMade: Bool

        var alive: [Piece] { pieces.filter { !$0.isPlace && CreateLinks.isAlive($0) && !isRepeat($0) } }
        var things: [Piece] { pieces.filter { !$0.isPlace && !CreateLinks.isAlive($0) && !isRepeat($0) && !trouble.contains($0.id) } }
        var places: [Piece] { pieces.filter(\.isPlace) }

        /// Another view of a toy that is in the game already.
        func isRepeat(_ p: Piece) -> Bool {
            p.role == nil && links.contains { $0.kind == .same && $0.to == p.id }
        }

        func kind(_ p: Piece) -> String { CreateLinks.subject(p, fit)?.id ?? "" }

        func link(_ a: Piece?, _ b: Piece?, _ kinds: CreateLink.Kind...) -> CreateLink? {
            guard let a, let b else { return nil }
            return links.filter { $0.joins(a.id, b.id) && (kinds.isEmpty || kinds.contains($0.kind)) }.max { $0.weight < $1.weight }
        }
    }

    /// The plots that fit, best first.
    static func find(pieces: [Piece], idea: String, own: TemplateSelection, catalog: TemplateCatalog,
                     fit: CreateFit) -> [CreatePlot] {
        guard catalog.allowed.plots == true, !pieces.isEmpty else { return [] }
        let links = CreateLinks.find(pieces, fit: fit, catalog: catalog)
        let dodge = catalog.question("dodge")?.choices ?? []
        let trouble = own.isAnswered("dodge") ? [] : pieces.filter { p in
            p.role == nil && !p.isPerson && !p.isPlace && dodge.contains { choice in
                (choice.words ?? [choice.name]).contains { CreateWords.has($0, in: p.captionWords.union(p.signals.words)) }
            }
        }
        // Whoever would be trouble is the hero when there is nobody else.
        let others = pieces.filter { p in !p.isPlace && !trouble.contains { $0.id == p.id } }
        let cast = Cast(pieces: pieces, fit: fit, links: links, trouble: others.isEmpty ? [] : Set(trouble.map(\.id)),
                        heroIsReadyMade: own.isAnswered("hero"))
        let words = CreateWords.set(in: idea)
        let shapes: [(cues: [String], make: @MainActor (Cast) -> CreatePlot?)] = [
            (["chase", "run", "catch"], { chase($0) }), (["find", "lost", "missing", "rescue", "search"], { search($0) }),
            (["bring", "give", "deliver", "need"], { errand($0) }), (["ride", "race", "drive", "trip", "sail", "fly"], { ride($0) }),
            (["party", "birthday", "picnic", "celebrate"], { party($0) }), (["journey", "travel", "visit", "walk"], { journey($0) }),
            (["friend", "together", "family", "team"], { team($0) }), (["toy", "night", "sleep", "dream"], { alive($0) }),
            (["treasure", "map", "pirate", "gold"], { map($0) }), (["home", "dark", "scared"], { home($0) }),
        ]
        var out: [CreatePlot] = []
        for shape in shapes {
            guard var plot = shape.make(cast) else { continue }
            // Something of theirs with nothing to do is a loose end.
            let parts = pieces.filter { !cast.isRepeat($0) }
            let told = parts.filter { p in
                p.id == plot.other || [.hero, .goodie, .hazard, .place].contains(plot.roles[p.id]) || plot.id == "team"
            }
            plot.score += 1.5 * Double(told.count) / Double(max(1, parts.count))
            // The creator's own words decide.
            if shape.cues.contains(where: { CreateWords.has($0, in: words) }) { plot.score += 4 }
            out.append(plot)
        }
        return out.enumerated().sorted { $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score }
            .map(\.element)
    }

    /// Whether the plot goes with an idea the creator typed. Without one, any
    /// does.
    static func suits(_ plot: CreatePlot, idea: String) -> Bool { CreateMakePolicy.trimmedIdea(idea).isEmpty || plot.score >= 5.5 }

    /// The game that tells it: an adventure, where a story has somewhere to
    /// go.
    static func preset(for plot: CreatePlot, in catalog: TemplateCatalog) -> CreatePreset {
        var out = CreatePreset(plot: plot.id)
        out.answers.pickPlay("quest", in: catalog)
        if let kinds = catalog.question("adventure") { out.answers.set([plot.kind], of: kinds, play: catalog.play("quest"), in: catalog) }
        return out
    }

    // MARK: Who plays

    private static func canBeHero(_ p: Piece, _ cast: Cast) -> Bool {
        !cast.heroIsReadyMade && !p.isPlace && (p.role == .hero || p.role == nil && !cast.pieces.contains { $0.role == .hero })
            && !cast.isRepeat(p) && !cast.trouble.contains(p.id)
    }

    /// The best hero of some: whoever has a name, then whoever the photo
    /// shows most of, and the main one of a photo before the others in it.
    private static func hero(_ cast: Cast, among: [Piece]) -> Piece? {
        func suits(_ p: Piece) -> Double {
            (p.isPerson ? 4.6 : p.isAnimal ? 4 : 0) + (p.caption.isEmpty ? 0 : 2) + (p.signals.hasSubject ? 1 : 0)
                - min(1.5, p.signals.cut.missing) - (p.isPart ? 0.4 : 0)
        }
        var best: Piece?
        for p in among where canBeHero(p, cast) { if best.map({ suits(p) > suits($0) }) ?? true { best = p } }
        return best
    }

    private static func canBeOther(_ p: Piece) -> Bool { p.role == nil || p.role == .friend }

    /// Gives everybody a part: the hero and the other one first, and then
    /// whatever is left by what it is.
    private static func roles(_ cast: Cast, hero: Piece?, other: Piece?) -> [UUID: CreateContentRole] {
        var out: [UUID: CreateContentRole] = [:]
        for p in cast.pieces {
            out[p.id] = p.role ?? (p.isPlace ? .place : p.id == hero?.id ? .hero : p.id == other?.id ? .friend
                : cast.isRepeat(p) ? .scenery : cast.trouble.contains(p.id) ? .hazard : CreateLinks.isAlive(p) ? .friend : .goodie)
        }
        return out
    }

    // MARK: The shapes

    /// One of them has wandered off, and the other goes looking.
    private static func search(_ cast: Cast) -> CreatePlot? {
        guard let hero = hero(cast, among: cast.alive),
              let other = cast.alive.filter({ $0.id != hero.id && canBeOther($0) })
                .max(by: { (cast.link(hero, $0)?.weight ?? 0) < (cast.link(hero, $1)?.weight ?? 0) }) else { return nil }
        let link = cast.link(hero, other)
        return CreatePlot(
            id: "search", titles: ["Where Is {Other}?", "The Big Search"],
            premise: "{other} has wandered off, and {hero} follows the trail past {dodge} to find them.",
            beats: ["{hero} turned around, and {other} was gone!", "Fresh tracks! {other} came this way, {hero}.",
                    "Watch out for {dodge}! It can't be far now.", "There! {hero} found {other}, safe and sound."],
            roles: roles(cast, hero: hero, other: other), other: other.id, mood: .adventurous, kind: "rescue",
            links: [link].compactMap { $0 },
            // Whoever is right behind the other has lost nobody.
            score: 2.6 + (link?.kind == .chases ? 0 : link?.weight ?? 0))
    }

    /// In the video one runs after the other, or one always would.
    private static func chase(_ cast: Cast) -> CreatePlot? {
        let pairs = cast.links.filter { link in
            link.kind == .chases || link.kind == .likes && cast.alive.contains { $0.id == link.to }
        }.sorted { $0.weight > $1.weight }
        for link in pairs {
            guard let hero = cast.alive.first(where: { $0.id == link.from }), canBeHero(hero, cast),
                  let other = cast.pieces.first(where: { $0.id == link.to }), canBeOther(other), !cast.trouble.contains(other.id) else { continue }
            // The server's own chase has something big after the hero. Here the
            // hero is the one who runs after somebody, so it is a race.
            return CreatePlot(
                id: "chase", titles: ["Catch Me, {Hero}!", "The Great Chase"],
                premise: "{other} is off like the wind, and {hero} is right behind, past {dodge} and over every hill.",
                beats: ["Ready, set, go! {other} is off, and {hero} is right behind.", "So fast! {hero} takes a shortcut.",
                        "Jump, {hero}! Mind {dodge}!", "Caught up at last! What a race, {hero}!"],
                roles: roles(cast, hero: hero, other: other), other: other.id, mood: .playful, kind: "course",
                links: [link], score: 2.4 + link.weight)
        }
        return nil
    }

    /// A thing belongs to somebody, and it is all over the place.
    private static func errand(_ cast: Cast) -> CreatePlot? {
        let things = cast.things.filter { ($0.role == nil || $0.role == .goodie) && cast.fit.main($0.id) != nil }
        guard !things.isEmpty else { return nil }
        // Who misses it most, and which thing it is.
        var best: (owner: Piece, thing: Piece, weight: Double)?
        for owner in cast.alive {
            for thing in things {
                let weight = cast.links.filter { $0.joins(owner.id, thing.id) }.map(\.weight).reduce(0, +)
                if weight > best?.weight ?? 0 { best = (owner, thing, weight) }
            }
        }
        guard let best else { return nil }
        let link = cast.link(best.owner, best.thing)
        // Somebody else brings it back, when there is somebody else.
        if canBeOther(best.owner), let hero = hero(cast, among: cast.alive.filter { $0.id != best.owner.id }) {
            return CreatePlot(
                id: "errand", titles: ["{Catch} for {Other}", "{Hero} to the Rescue", "Lost and Found"],
                premise: "{other} has lost {catch}, and {hero} brings it all back, whatever gets in the way.",
                beats: ["Oh no! {other} looks everywhere. Where did the {many} go?", "{hero} is on the case. Look, over there!",
                        "Not even {dodge} can stop {hero}.", "Here comes {hero}, with a surprise for {other}!"],
                roles: roles(cast, hero: hero, other: best.owner), other: best.owner.id, mood: .playful, kind: "mystery",
                links: [link].compactMap { $0 }, score: 2.2 + min(2.4, best.weight))
        }
        guard canBeHero(best.owner, cast) else { return nil }
        return CreatePlot(
            id: "errand", titles: ["{Hero} and the Missing {Catch}", "Who Took the {Catch}?"],
            premise: "{hero} looked away for a second, and {catch} vanished. Time to get it all back.",
            beats: ["{hero} only looked away for a second, and the {many} vanished!", "One here, one there. {hero} has a good nose for {many}.",
                    "Careful, {hero}! {dodge} ahead!", "Almost done! Just a few more {many} for {hero}."],
            roles: roles(cast, hero: best.owner, other: nil), mood: .playful, kind: "mystery",
            links: [link].compactMap { $0 }, score: 2.4 + min(2.4, best.weight))
    }

    /// Somebody, and something that takes them places.
    private static func ride(_ cast: Cast) -> CreatePlot? {
        var best: (hero: Piece, ride: Piece, weight: Double)?
        for hero in cast.alive where canBeHero(hero, cast) {
            for ride in cast.pieces where ride.id != hero.id && canBeOther(ride) && !cast.isRepeat(ride) && CreateLinks.canCarry(hero, ride, fit: cast.fit) {
                let weight = 0.1 + (cast.link(hero, ride)?.weight ?? 0)
                if weight > best?.weight ?? 0 { best = (hero, ride, weight) }
            }
        }
        guard let best else { return nil }
        return CreatePlot(
            id: "ride", titles: ["{Hero}'s Big Trip", "The Big Trip"],
            premise: "{other} is ready to go, and {hero} has to pack {catch} before they set off.",
            beats: ["Today is the big trip! {other} is ready, and {hero} still has to pack.", "Into the bag it goes. What else, {hero}?",
                    "{dodge} on the road? {hero} knows a way around.", "There is {other}! Off we go, {hero}!"],
            roles: roles(cast, hero: best.hero, other: best.ride), other: best.ride.id, mood: .adventurous, kind: "course",
            links: [cast.link(best.hero, best.ride)].compactMap { $0 }, score: 2.5 + best.weight)
    }

    private static let treats: Set<String> = ["sweets", "fruit", "meal", "food", "drink", "party"]
    private static let occasions: Set<String> = ["party", "decorations", "halloween"]

    /// Something to celebrate, or enough to eat for it.
    private static func party(_ cast: Cast) -> CreatePlot? {
        let isOccasion = cast.fit.found.contains { $0.piece != nil && occasions.contains($0.subject.id) }
        let treats = cast.things.filter { Self.treats.contains(cast.kind($0)) }
        guard isOccasion || treats.count > 1 || !treats.isEmpty && !cast.alive.isEmpty,
              let hero = hero(cast, among: cast.alive.isEmpty ? cast.things : cast.alive) else { return nil }
        let other = cast.alive.first { $0.id != hero.id && canBeOther($0) }
        return CreatePlot(
            id: "party", titles: other == nil ? ["{Hero}'s Party", "The Best Party Ever"] : ["A Party for {Other}", "The Surprise Party"],
            premise: other == nil ? "It's party day, and {hero} needs {catch} before the guests arrive."
                : "{hero} is planning a surprise party for {other}, and needs {catch} before anyone notices.",
            beats: [other == nil ? "It's party day! {hero} checks the list twice." : "Shh! {hero} is planning a surprise for {other}.",
                    "A party needs {many}. Lots of them!", "Nobody invited {dodge}, {hero}!",
                    other == nil ? "The music starts. Come in, everyone!" : "Surprise! This is all for {other}!"],
            roles: roles(cast, hero: hero, other: other), other: other?.id, mood: .playful, kind: "friends",
            links: [cast.link(hero, treats.first)].compactMap { $0 },
            score: 2.2 + (isOccasion ? 2 : 0) + 0.4 * Double(min(3, treats.count)))
    }

    /// From one of their places to another, or out and back.
    private static func journey(_ cast: Cast) -> CreatePlot? {
        // A place without a name is a fine background, and no goal.
        guard cast.places.first.map({ !$0.caption.isEmpty || $0.signals.placeName != nil }) == true else { return nil }
        let hero = hero(cast, among: cast.alive.isEmpty ? cast.things : cast.alive), isLong = cast.places.count > 1 && cast.places.dropFirst().first.map { !$0.caption.isEmpty || $0.signals.placeName != nil } == true
        return CreatePlot(
            id: "journey", titles: isLong ? ["From {TheSpot} to {TheSpot2}", "The Long Way"] : ["The Way Back to {TheSpot}", "The Long Way"],
            premise: isLong ? "{hero} sets out from {spot} and wants to reach {spot2} before the sun goes down."
                : "{hero} went exploring, and now has to find the way back to {spot} before the sun goes down.",
            beats: [isLong ? "Goodbye, {spot}! {hero} sets out for {spot2}." : "Where did {spot} go? {hero} has walked a long way.",
                    "The sun is still high. {hero} picks up {catch} on the way.", "{dodge} again! Keep going, {hero}!",
                    isLong ? "{spot2}, at last! {hero} made it." : "There it is, {spot}! {hero} is back."],
            roles: roles(cast, hero: hero, other: nil), mood: .adventurous, kind: "friends",
            score: 2.2 + (isLong ? 1.6 : 0.6))
    }

    /// Three or more of them, and the hero gathers everyone.
    private static func team(_ cast: Cast) -> CreatePlot? {
        guard cast.alive.count > 2, let hero = hero(cast, among: cast.alive) else { return nil }
        return CreatePlot(
            id: "team", titles: ["{Hero} and Friends", "Everybody Together"],
            premise: "{hero} wants everyone in one place, and each friend needs a little help first.",
            beats: ["{hero} has a plan: today, everybody comes along!", "One friend found. Who is next, {hero}?",
                    "Stay close, everyone! {dodge} ahead!", "That's all of us. Well done, {hero}!"],
            roles: roles(cast, hero: hero, other: nil), mood: .playful, kind: "friends",
            links: cast.links.filter { l in l.kind != .same && cast.alive.contains { $0.id == l.from } && cast.alive.contains { $0.id == l.to } }
                .sorted { $0.weight > $1.weight },
            score: 2.4 + 0.5 * Double(min(4, cast.alive.count)))
    }

    /// Nobody is there but things: they wake up when nobody looks.
    private static func alive(_ cast: Cast) -> CreatePlot? {
        guard cast.alive.isEmpty, let hero = hero(cast, among: cast.things) else { return nil }
        return CreatePlot(
            id: "alive", titles: ["{Hero} Wakes Up", "When Nobody Is Looking"],
            premise: "When nobody is looking, {hero} comes to life and goes out to find {catch}.",
            beats: ["The house is quiet. And then {hero} opens one eye.", "So this is the world! And look, {catch}!",
                    "Freeze, {hero}! {dodge}! Okay, go!", "Back before morning. Nobody will ever know, {hero}."],
            roles: roles(cast, hero: hero, other: nil), mood: .adventurous, kind: "night",
            score: 2.8 + 0.3 * Double(min(3, cast.things.count)))
    }

    /// A map that leads to what they collect. It suits anybody.
    private static func map(_ cast: Cast) -> CreatePlot? {
        let hero = hero(cast, among: cast.alive.isEmpty ? cast.things : cast.alive)
        guard hero != nil || cast.heroIsReadyMade || !cast.places.isEmpty else { return nil }
        return CreatePlot(
            id: "map", titles: ["{Hero} and the Secret Map", "The Secret Map"],
            premise: "{hero} found an old map, and it leads past {dodge} to {catch}.",
            beats: ["An old map! {hero} turns it around. This way!", "The map says: look for {many}.",
                    "The map forgot to mention {dodge}, {hero}!", "X marks the spot! Dig, {hero}!"],
            roles: roles(cast, hero: hero, other: nil), mood: .adventurous, kind: "treasure", score: 2)
    }

    /// The way home, before it gets dark. It suits anybody too.
    private static func home(_ cast: Cast) -> CreatePlot? {
        let hero = hero(cast, among: cast.alive.isEmpty ? cast.things : cast.alive)
        guard hero != nil || cast.heroIsReadyMade else { return nil }
        return CreatePlot(
            id: "home", titles: ["{Hero}'s Way Home", "Home Before Dark"],
            premise: "{hero} took a wrong turn, and has to find the way home past {dodge} before dark.",
            beats: ["One wrong turn, and nothing looks familiar to {hero}.", "The sky turns pink. {hero} follows the {many}.",
                    "Shh! {hero} tiptoes past {dodge}.", "A light in the window! Welcome home, {hero}!"],
            roles: roles(cast, hero: hero, other: nil), mood: .calm, kind: "night", score: 1.9)
    }
}
