import Foundation

/// The game Create recommends from what a creator added, before anything
/// is uploaded: an answer to every question, what each picture does, and
/// why. It is made of rules alone, so the same pictures always get the
/// same game.
struct CreateRecommendation: Equatable {
    /// Every answer the game gets: the recommended ones, with the
    /// creator's own on top.
    var selection = TemplateSelection()
    var roles: [UUID: CreateContentRole] = [:]
    /// One or two short sentences a creator can read.
    var reason = ""
}

/// The rules (docs/GUIDED_FLOW.md in html5-game-generator). A match in the
/// creator's words counts 3, in one of their pictures 2, and a leaning from
/// outside at most 1, so it decides only what they leave open.
enum CreateRecommender {
    /// One picture, as the rules see it.
    struct Piece: Identifiable, Equatable {
        let id: UUID
        var caption = ""
        /// The role the creator chose for it.
        var role: CreateContentRole?
        /// Found in a photo that shows something else first.
        var isPart = false
        var signals = CreateAssetSignals()

        init(id: UUID = UUID(), caption: String = "", role: CreateContentRole? = nil, isPart: Bool = false,
             signals: CreateAssetSignals = CreateAssetSignals()) {
            self.id = id
            self.caption = caption
            self.role = role
            self.isPart = isPart
            self.signals = signals
        }

        init(_ picture: CreatePicture) {
            self.init(id: picture.id, caption: picture.caption, role: picture.role, isPart: picture.isPart, signals: picture.signals)
        }

        var captionWords: Set<String> { CreateWords.set(in: caption) }
        var isPerson: Bool { signals.showsPerson || !captionWords.isDisjoint(with: CreateWords.people) || isChild }
        var isChild: Bool { signals.showsChild || !captionWords.isDisjoint(with: CreateWords.children) }
        var isAnimal: Bool { signals.showsAnimal || !captionWords.isDisjoint(with: CreateWords.animals) }
        var isPlace: Bool { role == .place || (role == nil && signals.isPlace) }
    }

    private static let wordWeight = 3.0
    private static let pictureWeight = 2.0
    /// So many pictures make an adventure with something in the way, and a
    /// longer round of anything else.
    static let adventureSize = 5

    /// `preset` is a set of ready-made answers to use where the creator
    /// chose none (`CreatePresets`); left out, the best ones are found.
    static func recommend(pieces: [Piece], idea: String, own: TemplateSelection,
                          catalog: TemplateCatalog, preset: CreatePreset? = nil) -> CreateRecommendation {
        recommend(pieces: pieces, idea: idea, own: own, catalog: catalog, preset: preset,
                  fit: CreateFit(pieces: pieces, idea: idea, catalog: catalog))
    }

    static func recommend(pieces: [Piece], idea: String, own: TemplateSelection, catalog: TemplateCatalog,
                          preset: CreatePreset?, fit: CreateFit, plot: CreatePlot? = nil) -> CreateRecommendation {
        var out = CreateRecommendation()
        var reasons: [String] = []
        let words = CreateWords.set(in: idea)
        let given = preset?.answers ?? TemplateSelection()

        // How it plays.
        let play = given.playID.map { (id: $0, why: nil as String?) } ?? choose("play", among: catalog.mainPlays.map(\.id), catalog: catalog, fit: fit) { id in
            playMatch(id, pieces: pieces, idea: words, catalog: catalog)
        }
        out.selection.pickPlay(play?.id, in: catalog)
        if own.playID == nil, let why = play?.why { reasons.append(why) }
        let playing = catalog.play(own.playID) ?? out.selection.readyMadePlay(in: catalog)

        // What each picture does. A preset may put a ready-made hero in, and
        // give their picture something else to do.
        var cast = own
        if !own.isAnswered("hero"), !pieces.contains(where: { $0.role == .hero }),
           let q = catalog.question("hero"), case let hero = given.picked(q, play: playing, in: catalog), !hero.isEmpty {
            cast.set(hero, of: q, play: playing, in: catalog)
        }
        out.roles = roles(for: plot.map { $0.casting(pieces, own: cast) } ?? pieces, play: playing, own: cast, catalog: catalog)
        if let kinds = catalog.question("adventure") {
            out.selection.set(given.picked(kinds, play: playing, in: catalog), of: kinds, play: playing, in: catalog)
        }

        // Where it happens.
        let world = given.packID.map { (id: $0, why: nil as String?) } ?? choose("pack", among: catalog.packs.map(\.id), catalog: catalog, fit: fit) { id in
            worldMatch(id, pieces: pieces, idea: words, catalog: catalog)
        }
        out.selection.pickPack(world?.id, in: catalog)
        if out.roles.values.contains(.place) {
            reasons.append("Your photo of a place is the background.")
        } else if own.packID == nil, let why = world?.why {
            reasons.append(why)
        }
        if let why = pickedFor(pieces: pieces, fit: fit) {
            // It names what they added, which says more than any one match.
            reasons = [preset == nil && own.playID == nil ? play?.why : nil, why].compactMap { $0 }
        }

        // Who else is in it, where no picture is: whoever their words name,
        // else what goes with their pictures.
        let parts: [(String, CreateContentRole)] = [("hero", .hero), ("catch", .goodie), ("dodge", .hazard), ("meet", .friend)]
        var hero: [String] = []
        for (question, role) in parts {
            guard let q = catalog.question(question), !out.roles.values.contains(role) else { continue }
            let offered = catalog.choices(q, for: playing)
            var picks = question == "meet" ? [] : named(in: idea, among: offered)
            if picks.isEmpty { picks = given.picked(q, play: playing, in: catalog) }
            // With no pictures, who their words don't name is drawn from them.
            if picks.isEmpty, !pieces.isEmpty {
                picks = Array(fit.ranked(question, among: offered.map(\.id).filter { !hero.contains($0) })
                    .prefix(question == "catch" ? q.max ?? 1 : 1))
            }
            if picks.isEmpty, question != "meet" {
                picks = [lean(question, among: offered.map(\.id), catalog)?.answer].compactMap { $0 }
            }
            if question == "catch", let star = out.roles.first(where: { $0.value == .hero })?.key, let word = fit.main(star)?.word {
                // A cupcake is after cookies, not after cupcakes.
                let others = picks.filter { id in !(offered.first { $0.id == id }?.words ?? []).contains(word) }
                if !others.isEmpty { picks = others }
            }
            if question == "hero" { hero = picks }
            out.selection.set(picks, of: q, play: playing, in: catalog)
        }
        // How it feels and looks.
        for question in catalog.questions where ["adventure", "level", "length", "surprise", "progress"].contains(question.id) {
            let set = given.picked(question, play: playing, in: catalog)
            guard set.isEmpty else {
                out.selection.set(set, of: question, play: playing, in: catalog)
                continue
            }
            let picked = choose(question.id, among: catalog.choices(question, for: playing).map(\.id),
                                catalog: catalog, fit: fit) { id in
                switch (question.id, id) {
                case ("level", "easy") where pieces.contains(where: \.isChild): Match(score: 2)
                case ("level", "easy") where !pieces.isEmpty && playing?.id == "quest":
                    // An adventure is several places long, and a first try
                    // should get to the end.
                    Match(score: 1)
                case ("length", "long") where !catalog.asks("meet", for: playing) && pieces.count > adventureSize:
                    // Time to see them all.
                    Match(score: 2)
                default: nil
                }
            }
            out.selection.set([picked?.id].compactMap { $0 }, of: question, play: playing, in: catalog)
        }
        let look = given.styleID.map { (id: $0, why: nil as String?) } ?? choose("style", among: catalog.styles(for: playing).map(\.id), catalog: catalog, fit: fit) { id in
            id == "neon" && isDark(pieces) ? Match(score: 3) : nil
        }
        out.selection.pickStyle(look?.id, for: playing, in: catalog)

        out.selection = out.selection.with(own, in: catalog)
        if reasons.isEmpty {
            reasons = [pieces.isEmpty ? "Ready to play as it is. Add photos to make it yours."
                       : out.roles.values.contains(.hero) ? "Your picture is the hero." : "Your pictures are in it."]
        }
        out.reason = reasons.enumerated().filter { reasons.firstIndex(of: $0.element) == $0.offset }.map(\.element)
            .joined(separator: " ")
        return out
    }

    /// "Picked to go with the cat and the beach in your photos." Somebody in
    /// a picture is never mentioned.
    private static func pickedFor(pieces: [Piece], fit: CreateFit) -> String? {
        var things: [String] = []
        for piece in pieces {
            guard let thing = fit.main(piece.id), !thing.word.isEmpty, !thing.isGuess else { continue }
            let isPlain = CreateWords.things.contains(thing.word) || CreateWords.phrases.contains(thing.word)
            let word = "the " + (CreateWords.usual[thing.word] ?? (isPlain ? thing.word : thing.subject.id))
            if !things.contains(word) { things.append(word) }
        }
        guard !things.isEmpty else { return nil }
        let shown = things.count > 3 ? things.prefix(3) + ["more"] : things[...]
        return "Picked to go with \(list(Array(shown))) in your \(pieces.count == 1 ? "photo" : "photos")."
    }

    /// "a, b and c".
    static func list(_ things: [String]) -> String {
        guard things.count > 1, let last = things.last else { return things.first ?? "" }
        return things.dropLast().joined(separator: ", ") + " and " + last
    }

    static func isDark(_ pieces: [Piece]) -> Bool {
        let light = pieces.compactMap { $0.signals.color?.brightness }
        return !light.isEmpty && light.reduce(0, +) / Double(light.count) < 0.2
    }

    // MARK: Roles

    /// Whether a way to play has something for a picture to do.
    static func offers(_ role: CreateContentRole, for play: TemplateCatalog.Play?, in catalog: TemplateCatalog) -> Bool {
        switch role {
        case .hero, .scenery: true
        // A backend without these questions has both in every game.
        case .goodie: catalog.question("catch") == nil || catalog.asks("catch", for: play)
        case .hazard: catalog.question("dodge") == nil || catalog.asks("dodge", for: play)
        case .friend: catalog.allowed.friends > 0 && catalog.asks("meet", for: play)
        case .place: catalog.allowed.places > 0
        }
    }

    /// How many pictures can have a role.
    static func most(_ role: CreateContentRole, in catalog: TemplateCatalog) -> Int {
        switch role {
        case .hero: 1
        case .goodie: catalog.allowed.goodies
        case .hazard: catalog.allowed.hazards
        case .friend: catalog.allowed.friends
        case .place: catalog.allowed.places
        case .scenery: .max
        }
    }

    /// What every picture does. A creator's choice is kept as long as the
    /// way to play has it and there is room.
    static func roles(for pieces: [Piece], play: TemplateCatalog.Play?, own: TemplateSelection,
                      catalog: TemplateCatalog) -> [UUID: CreateContentRole] {
        var out: [UUID: CreateContentRole] = [:]
        // What a creator picked goes in, and their pictures next to it.
        let picked: [CreateContentRole: Int] = [
            .goodie: ownPicks("catch", play: play, own: own, catalog: catalog).count,
            .hazard: ownPicks("dodge", play: play, own: own, catalog: catalog).count,
        ]
        func room(_ role: CreateContentRole) -> Bool {
            offers(role, for: play, in: catalog)
                && out.values.filter { $0 == role }.count + (picked[role] ?? 0) < most(role, in: catalog)
        }
        // A creator who picked a ready-made one wants that one, and where
        // both can't be had, that one alone.
        func open(_ role: CreateContentRole, _ question: String) -> Bool {
            (!own.isAnswered(question) || catalog.question(question)?.mixes == true) && room(role)
        }
        for piece in pieces {
            if let role = piece.role, room(role) { out[piece.id] = role }
        }
        for piece in pieces where out[piece.id] == nil && piece.isPlace && room(.place) {
            out[piece.id] = .place
        }
        if open(.hero, "hero") {
            func suits(_ p: Piece) -> Int {
                (p.isPerson || p.isAnimal ? 4 : 0) + (p.caption.isEmpty ? 0 : 2) + (p.signals.hasSubject ? 1 : 0)
            }
            let free = pieces.filter { out[$0.id] == nil }
            if let best = free.map(suits).max() {
                // Of those that suit it as well, whoever a photo shows most of.
                let equals = free.filter { suits($0) == best }
                let least = equals.map(\.signals.cut.missing).min()
                if let hero = equals.first(where: { $0.signals.cut.missing == least }) { out[hero.id] = .hero }
            }
        }
        let trouble = catalog.question("dodge").map { catalog.choices($0, for: play) } ?? []
        for piece in pieces where out[piece.id] == nil {
            let alive = piece.isPerson || piece.isAnimal
            if !piece.isPerson, open(.hazard, "dodge"), trouble.contains(where: { choice in
                phrases(of: choice).contains { CreateWords.has($0, in: piece.captionWords.union(piece.signals.words)) }
            }) {
                out[piece.id] = .hazard
            } else if alive, room(.friend) {
                out[piece.id] = .friend
            } else if !alive, open(.goodie, "catch") {
                out[piece.id] = .goodie
            } else {
                out[piece.id] = room(.friend) ? .friend : .scenery
            }
        }
        return out
    }

    /// The ready-made things a creator picked for a part that their pictures
    /// can have too.
    static func ownPicks(_ question: String, play: TemplateCatalog.Play?, own: TemplateSelection,
                         catalog: TemplateCatalog) -> [String] {
        guard let asked = catalog.question(question), asked.mixes else { return [] }
        return own.picked(asked, play: play, in: catalog)
    }

    // MARK: Matching

    struct Match {
        var score: Double
        var why: String?
    }

    /// How far a creator's words, pictures and their colors speak for a
    /// world.
    static func worldMatch(_ id: String, pieces: [Piece], idea: Set<String>, catalog: TemplateCatalog) -> Match? {
        let name = catalog.pack(id)?.name ?? id
        let worlds = catalog.question("pack")?.choices ?? []
        if let found = match(worlds.first { $0.id == id }?.words ?? [name], pieces: pieces, idea: idea) {
            // "One of your pictures shows a crab, so the world is Ocean."
            return Match(score: found.score, why: found.why.map { "\($0.dropLast()), so the world is \(name)." })
        }
        return colorMatch(id, pieces: pieces)
    }

    /// The best answer, or nil when nothing speaks for any of them and the
    /// question keeps its own default. A leaning is added to every answer.
    private static func choose(_ question: String, among ids: [String], catalog: TemplateCatalog, fit: CreateFit,
                               by match: (String) -> Match?) -> (id: String, why: String?)? {
        var best: (id: String, score: Double, why: String?)?
        for id in ids {
            let found = match(id)
            let leaning = lean(question, among: [id], catalog)
            let fits = fit.score(question, id)
            let score = (found?.score ?? 0) + fits + (leaning.map { min(max($0.weight, 0), 1) } ?? 0)
            if score > 0, score > (best?.score ?? 0) {
                best = (id, score, found?.why ?? (fits > 0 ? nil : leaning?.because.flatMap { sentence($0) }))
            }
        }
        return best.map { ($0.id, $0.why) }
    }

    /// The strongest leaning toward any of these answers.
    private static func lean(_ question: String, among ids: [String],
                             _ catalog: TemplateCatalog) -> TemplateCatalog.Leaning? {
        (catalog.leanings ?? [])
            .filter { $0.question == question && ids.contains($0.answer) && $0.weight > 0 }
            .max { $0.weight < $1.weight }
    }

    private static func sentence(_ text: String) -> String? {
        let line = CreateContentPolicy.bounded(CreateContentPolicy.cleaned(text), max: 60)
        return line.isEmpty ? nil : line + (line.hasSuffix(".") ? "" : ".")
    }

    private static let playWords: [(play: String, words: [String])] = [
        ("quest", ["adventure", "explore", "quest", "journey", "travel", "find", "rescue", "help"]),
        ("wander", ["walk", "gentle", "calm"]),
        ("pop", ["tap", "pop", "bubble"]),
        ("survive", ["escape", "survive"]),
        ("dodge", ["dodge", "avoid"]),
        ("catch", ["catch", "collect"]),
        ("run", ["run", "race", "drive"]),
        ("grow", ["eat", "grow", "hungry"]),
        ("sort", ["sort", "tidy"]),
    ]

    static func playMatch(_ id: String, pieces: [Piece], idea: Set<String>,
                                  catalog: TemplateCatalog) -> Match? {
        if let word = playWords.first(where: { $0.play == id })?.words.first(where: {
            // "catches" is read as "catche".
            idea.contains($0) || idea.contains($0 + "e")
        }) {
            // Someone who catches and dodges plays both.
            return Match(score: wordWeight + (id == "dodge" ? 0.5 : 0), why: "You wrote “\(word)”.")
        }
        guard id == "quest" else { return nil }
        let places = pieces.filter(\.isPlace).count
        if places > 1, catalog.allowed.places > 0 {
            return Match(score: pictureWeight, why: "Your photos of places make a good journey.")
        }
        if pieces.count >= adventureSize, catalog.allowed.friends > 0 {
            return Match(score: pictureWeight)
        }
        return nil
    }

    /// How far words go with the creator's own words and pictures.
    private static func match(_ phrases: [String], pieces: [Piece], idea: Set<String>) -> Match? {
        var score = 0.0
        var why: String?
        if let word = phrases.first(where: { CreateWords.has($0, in: idea) }) {
            score += wordWeight
            why = "You wrote about \(article(word))."
        }
        for piece in pieces {
            if let word = phrases.first(where: { CreateWords.has($0, in: piece.captionWords) }) {
                score += wordWeight
                why = why ?? "You named \(article(word))."
            } else if let word = phrases.first(where: { CreateWords.has($0, in: piece.signals.words) }) {
                score += pictureWeight
                why = why ?? "One of your pictures shows \(article(word))."
            }
        }
        return score > 0 ? Match(score: score, why: why) : nil
    }

    /// With nothing recognized, a picture's colors still say something.
    private static func colorMatch(_ pack: String, pieces: [Piece]) -> Match? {
        let places = pieces.filter(\.isPlace)
        guard let color = (places.first ?? pieces.first)?.signals.color else { return nil }
        let close: Bool
        switch pack {
        case "spooky": close = color.brightness < 0.15
        case "snow": close = color.brightness > 0.8 && color.spread < 0.12 && !places.isEmpty
        case "ocean": close = color.blue == max(color.red, color.green, color.blue) && color.spread > 0.12
        case "garden": close = color.green == max(color.red, color.green, color.blue) && color.spread > 0.12
        default: close = false
        }
        // Once something is recognized, that says more.
        let isKnown = pieces.contains { !$0.signals.labels.isEmpty || !$0.caption.isEmpty }
        return close ? Match(score: isKnown ? 0.5 : 1.5, why: "The world matches the colors of your pictures.") : nil
    }

    /// The answers an idea names, in the order it names them.
    static func named(in idea: String, among choices: [TemplateCatalog.Choice]) -> [String] {
        let words = CreateWords.set(in: idea)
        let order = CreateWords.list(in: idea).map(CreateWords.singular)
        func position(_ phrase: String) -> Int {
            CreateWords.list(in: phrase).compactMap { order.firstIndex(of: CreateWords.singular($0)) }.min() ?? .max
        }
        return choices.compactMap { choice -> (id: String, at: Int)? in
            let found = phrases(of: choice).filter { CreateWords.has($0, in: words) }
            return found.map(position).min().map { (choice.id, $0) }
        }
        .sorted { $0.at < $1.at }
        .map(\.id)
    }

    private static func phrases(of choice: TemplateCatalog.Choice) -> [String] { choice.words ?? [choice.name] }

    private static let unnumbered: Set<String> = [
        "space", "snow", "ice", "food", "christmas", "halloween", "candy", "chocolate", "pizza", "winter", "cold",
        "frozen", "icy", "snowy", "spooky", "scary", "haunted", "polar", "underwater", "swim", "swimming", "fish",
    ]

    private static func article(_ word: String) -> String {
        let thing = CreateWords.singular(word.lowercased())
        // "One of your pictures shows a snow" helps nobody.
        if unnumbered.contains(thing) { return thing }
        return ("aeiou".contains(thing.first ?? "x") ? "an " : "a ") + thing
    }
}
