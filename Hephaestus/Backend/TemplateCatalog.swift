import Foundation

/// The group a question belongs to.
enum TemplateStep: String, CaseIterable {
    case play, world, cast, feel, look
}

/// GET /v1/templates: the guided questions a new creator answers, and the
/// ways to play, ready-made worlds and looks behind them. The backend makes
/// a playable game from any combination it lists (docs/GUIDED_FLOW.md in
/// html5-game-generator). An older backend asks only three questions and
/// sends none of the optional fields.
struct TemplateCatalog: Decodable, Equatable {
    struct Question: Decodable, Equatable {
        var id: String
        var prompt: String
        var options: [String]
        /// The answer that skipping means; empty for the world's own cast.
        var `default`: String?
        /// The page it is asked on.
        var step: String?
        /// The ways to play it is asked for; absent, all.
        var plays: [String]?
        /// How many answers go in a game that nobody changes; absent, one.
        var max: Int?
        /// How many a creator can pick, their own pictures in the same part
        /// counted. An older backend sends none: there `max` is the limit,
        /// and a pick and a picture never share a part.
        var most: Int?
        var choices: [Choice]?

        var limit: Int { most ?? max ?? 1 }
        /// Whether picks go next to the creator's pictures.
        var mixes: Bool { most != nil }
    }

    /// One answer.
    struct Choice: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String?
        /// The picture that shows it, with `{style}` where the look goes.
        var art: String?
        /// The ways to play it suits; absent, all.
        var plays: [String]?
        /// The things in a picture or an idea that it goes with.
        var words: [String]?
        /// What several of a character or thing are called.
        var many: String?
        /// The summary around the creator's own hero, `{hero}`.
        var own: String?
    }

    /// One thing a creator's picture can show ("cat"), and the answers that
    /// go with it, by question, best first. Create matches it on the device
    /// and sends nothing of it back.
    struct Subject: Decodable, Equatable {
        /// Also what it is called.
        var id: String
        var words: [String]
        /// Makes a hero or a friend, and is nothing to collect or avoid.
        var alive: Bool?
        /// As good to collect as to play as.
        var handy: Bool?
        /// Says less than anything else in the same picture.
        var broad: Bool?
        /// "at the beach", for a picture of somewhere.
        var place: String?
        var goes: [String: [String]]
        /// What a game with this in it says, over its world's words.
        var told: Told?
    }

    /// How much of their own a creator can put in one game.
    struct Limits: Decodable, Equatable {
        var pictures: Int
        var goodies: Int
        var hazards: Int
        var friends: Int
        var places: Int
        /// Whether a picture may arrive with its subject already cut out.
        var cutouts: Bool?
        /// Whether it draws the rest of a person whom a photo cuts off.
        var figures: Bool?

        /// Whether it takes a plot the app made: lines marked as suggested,
        /// and somebody who waits at the end.
        var plots: Bool?

        /// What a backend that doesn't say takes.
        static let older = Limits(pictures: 4, goodies: 3, hazards: 2, friends: 0, places: 0, cutouts: false)
    }

    /// A nudge toward an answer from outside a creator's pictures, such as
    /// what they like to play or what is popular. It decides only what
    /// their pictures and words leave open.
    struct Leaning: Decodable, Equatable {
        var question: String
        var answer: String
        /// 0 to 1.
        var weight: Double
        /// Why, in a few words a creator can read.
        var because: String?
    }

    /// One way to play.
    struct Play: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String
        /// The looks that suit it, best first.
        var styles: [String]
        /// A game played this way in words, with `{hero}`, `{catch}`,
        /// `{dodge}` and `{place}` for the creator's own cast.
        var pitch: String?
        /// Names for one, with the same slots capitalized, and `{Thing}` for
        /// one of what is collected.
        var titles: [String]?
        /// "adventure" for a journey.
        var genre: String?
        /// Kept apart from the game that is recommended.
        var advanced: Bool?
    }

    struct Item: Decodable, Equatable {
        var name: String
        /// The picture's path, with `{style}` where the look goes.
        var art: String
    }

    /// One ready-made world: a hero, things to catch and things to dodge.
    struct Pack: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var hero: Item
        var goodies: [Item]
        var hazards: [Item]
        /// Its background, `#rrggbb`, when a look brings none.
        var sky: String
        /// What its game is called, by way to play.
        var titles: [String: String]
        /// The painted scene its game happens in, with `{style}` where the
        /// look goes.
        var backdrop: String?
        /// "in the garden".
        var place: String?
        var told: Told?
    }

    /// What a world says in a game whose creator wrote no story, with
    /// `{hero}`, `{goodies}` and `{hazards}` in it.
    struct Told: Decodable, Equatable {
        var open: String?
        /// How it opens when there is nothing to collect.
        var dodge: String?
        /// Half way.
        var mid: String?
        var near: String?
    }

    struct Style: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String
        var sky: String
    }

    var questions: [Question]
    var plays: [Play]
    var packs: [Pack]
    var styles: [Style]
    var limits: Limits?
    var leanings: [Leaning]?
    /// What goes with what a picture shows; absent on an older backend.
    var subjects: [Subject]?

    var allowed: Limits { limits ?? .older }

    /// A reply with nothing to pick from is no use to a creator.
    var isUsable: Bool { !plays.isEmpty && !packs.isEmpty && !styles.isEmpty }

    func prompt(_ question: String, or fallback: String) -> String {
        questions.first { $0.id == question }?.prompt ?? fallback
    }

    /// The questions this app can ask besides the way to play, the world,
    /// the look and the name. One it doesn't know is left to its default.
    static let extraQuestions = ["adventure", "hero", "catch", "dodge", "trail", "meet",
                                 "level", "length", "surprise", "progress"]

    /// The ways to play that are recommended: adventures. The others wait
    /// under Advanced. An older backend doesn't say which those are, and one
    /// without adventures recommends any.
    var mainPlays: [Play] {
        let main = plays.contains { $0.advanced != nil } ? plays.filter { $0.advanced != true }
            : plays.filter { $0.genre == "adventure" }
        return main.isEmpty ? plays : main
    }

    /// The ways to play that a creator finds under Advanced.
    var advancedPlays: [Play] {
        let main = mainPlays
        return plays.filter { !main.contains($0) }
    }

    func question(_ id: String) -> Question? { questions.first { $0.id == id } }

    /// Whether a way to play asks a question at all. A backend that never
    /// asks it says nothing about it.
    func asks(_ id: String, for play: Play?) -> Bool {
        question(id).map { !choices($0, for: play).isEmpty } ?? false
    }

    /// What a page asks for a way to play. A question with one answer left
    /// is no question.
    func extras(on step: TemplateStep, for play: Play?) -> [Question] {
        questions.filter { q in
            Self.extraQuestions.contains(q.id) && q.step == step.rawValue && choices(q, for: play).count > 1
        }
    }

    /// The answers that mean something for a way to play; with none picked,
    /// all of them.
    func choices(_ question: Question, for play: Play?) -> [Choice] {
        func suits(_ plays: [String]?) -> Bool {
            guard let play, let plays else { return true }
            return plays.contains(play.id)
        }
        return suits(question.plays) ? (question.choices ?? []).filter { suits($0.plays) } : []
    }

    func play(_ id: String?) -> Play? { plays.first { $0.id == id } }
    func pack(_ id: String?) -> Pack? { packs.first { $0.id == id } }

    /// The looks to offer for a way to play, best first. With none picked
    /// the game may be played any way, so only looks that suit them all.
    /// A look this list doesn't describe is skipped rather than shown blank.
    func styles(for play: Play?) -> [Style] {
        let ids = play?.styles ?? (plays.first?.styles ?? []).filter { id in
            plays.allSatisfy { $0.styles.contains(id) }
        }
        return ids.compactMap { id in styles.first { $0.id == id } }
    }

    /// Where an item's picture is in a look. Only a plain path on our own
    /// backend is ever loaded.
    static func artURL(_ item: Item, style: String, base: URL) -> URL? {
        artURL(item.art, style: style, base: base)
    }

    static func artURL(_ art: String, style: String, base: URL) -> URL? {
        let path = art.replacingOccurrences(of: "{style}", with: style)
        guard path.hasPrefix("/v1/templates/art/"), !path.contains(".."),
              path.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "/._-".contains($0)) })
        else { return nil }
        return URL(string: base.absoluteString + path)
    }
}

/// A creator's answers. What they did not pick is shown as the default and
/// is what the game gets.
struct TemplateSelection: Equatable {
    private(set) var playID: String?
    private(set) var packID: String?
    private(set) var styleID: String?
    /// Answers to the other questions, by question. Only what the creator
    /// picked; `shown` adds the defaults.
    private(set) var answers: [String: [String]] = [:]

    init() {}

    private init(playID: String?, packID: String?, styleID: String?, answers: [String: [String]]) {
        self.playID = playID
        self.packID = packID
        self.styleID = styleID
        self.answers = answers
    }

    /// Picking a way to play keeps the look when it suits it, and otherwise
    /// falls back to its best one, so the pair always fits.
    mutating func pickPlay(_ id: String?, in catalog: TemplateCatalog) {
        let play = catalog.play(id)
        guard id == nil || play != nil else { return }
        playID = play?.id
        if !catalog.styles(for: play).contains(where: { $0.id == styleID }) { styleID = nil }
    }

    mutating func pickPack(_ id: String?, in catalog: TemplateCatalog) {
        let pack = catalog.pack(id)
        guard id == nil || pack != nil else { return }
        packID = pack?.id
    }

    mutating func pickStyle(_ id: String?, for play: TemplateCatalog.Play?, in catalog: TemplateCatalog) {
        guard id == nil || catalog.styles(for: play).contains(where: { $0.id == id }) else { return }
        styleID = id
    }

    /// Picks an answer. Where several can be picked, one more tap takes it
    /// back, the last one always stays, and one too many replaces the first.
    mutating func pick(_ answer: String?, of question: TemplateCatalog.Question,
                       play: TemplateCatalog.Play?, pack: TemplateCatalog.Pack?, in catalog: TemplateCatalog) {
        guard let answer else {
            answers[question.id] = nil
            return
        }
        guard catalog.choices(question, for: play).contains(where: { $0.id == answer }) else { return }
        let most = question.limit
        guard most > 1 else {
            answers[question.id] = [answer]
            return
        }
        var now = shown(question, play: play, pack: pack, in: catalog)
        if let at = now.firstIndex(of: answer) {
            if now.count > 1 { now.remove(at: at) }
        } else {
            now = Array((now + [answer]).suffix(most))
        }
        answers[question.id] = now
    }

    /// Sets a question's answers as they are, leaving out any it doesn't
    /// offer.
    mutating func set(_ ids: [String], of question: TemplateCatalog.Question,
                      play: TemplateCatalog.Play?, in catalog: TemplateCatalog) {
        let offered = catalog.choices(question, for: play)
        let known = ids.filter { id in offered.contains { $0.id == id } }.prefix(question.limit)
        answers[question.id] = known.isEmpty ? nil : Array(known)
    }

    /// Leaves a question open again.
    mutating func clear(_ question: String) {
        switch question {
        case "play": playID = nil
        case "pack": packID = nil
        case "style": styleID = nil
        default: answers[question] = nil
        }
    }

    /// Whether the creator answered a question themselves.
    func isAnswered(_ question: String) -> Bool {
        switch question {
        case "play": playID != nil
        case "pack": packID != nil
        case "style": styleID != nil
        default: answers[question] != nil
        }
    }

    /// The answers to these questions alone.
    func only(_ questions: Set<String>) -> TemplateSelection {
        TemplateSelection(playID: questions.contains("play") ? playID : nil, packID: questions.contains("pack") ? packID : nil,
                          styleID: questions.contains("style") ? styleID : nil, answers: answers.filter { questions.contains($0.key) })
    }

    /// These answers, with a creator's own on top.
    func with(_ own: TemplateSelection, in catalog: TemplateCatalog) -> TemplateSelection {
        var out = self
        if own.playID != nil { out.pickPlay(own.playID, in: catalog) }
        if own.packID != nil { out.pickPack(own.packID, in: catalog) }
        if own.styleID != nil { out.pickStyle(own.styleID, for: out.readyMadePlay(in: catalog), in: catalog) }
        out.answers.merge(own.answers) { _, theirs in theirs }
        return out
    }

    /// What the creator picked, as far as it suits the way to play.
    func picked(_ question: TemplateCatalog.Question, play: TemplateCatalog.Play?,
                in catalog: TemplateCatalog) -> [String] {
        let offered = catalog.choices(question, for: play)
        return (answers[question.id] ?? []).filter { id in offered.contains { $0.id == id } }
    }

    /// What a ready-made game gets: what was picked, else the default.
    func shown(_ question: TemplateCatalog.Question, play: TemplateCatalog.Play?,
               pack: TemplateCatalog.Pack?, in catalog: TemplateCatalog) -> [String] {
        let own = picked(question, play: play, in: catalog)
        if !own.isEmpty { return own }
        let offered = catalog.choices(question, for: play)
        if let usual = question.default, offered.contains(where: { $0.id == usual }) { return [usual] }
        if question.step == TemplateStep.cast.rawValue {
            return (pack?.art(for: question.id) ?? []).compactMap { art in offered.first { $0.art == art }?.id }
        }
        return offered.first.map { [$0.id] } ?? []
    }

    /// Whether the cast is no longer the world's own, so its game gets a
    /// name of its own.
    func isRecast(play: TemplateCatalog.Play?, pack: TemplateCatalog.Pack?, in catalog: TemplateCatalog) -> Bool {
        catalog.extras(on: .cast, for: play).contains { question in
            let own = pack?.art(for: question.id) ?? []
            let offered = catalog.choices(question, for: play)
            return picked(question, play: play, in: catalog).contains { id in
                !own.contains(offered.first { $0.id == id }?.art ?? "")
            }
        }
    }

    /// Who or what fills a role in a ready-made game: "hero", "catch" or
    /// "dodge". Empty when the way to play has no such role.
    func cast(_ role: String, play: TemplateCatalog.Play?, pack: TemplateCatalog.Pack?,
              in catalog: TemplateCatalog) -> [TemplateCatalog.Item] {
        guard let question = catalog.questions.first(where: { $0.id == role }), question.choices != nil else {
            return pack?.items(for: role) ?? []
        }
        let offered = catalog.choices(question, for: play)
        return shown(question, play: play, pack: pack, in: catalog).compactMap { id in
            offered.first { $0.id == id }.flatMap { choice in
                choice.art.map { TemplateCatalog.Item(name: choice.name, art: $0) }
            }
        }
    }

    /// The way to play and the world of a ready-made game: an adventure in
    /// the first world until the creator picks.
    func readyMadePlay(in catalog: TemplateCatalog) -> TemplateCatalog.Play? {
        catalog.play(playID) ?? catalog.mainPlays.first
    }

    func readyMadePack(in catalog: TemplateCatalog) -> TemplateCatalog.Pack? {
        catalog.pack(packID) ?? catalog.packs.first
    }

    func style(for play: TemplateCatalog.Play?, in catalog: TemplateCatalog) -> TemplateCatalog.Style? {
        let suited = catalog.styles(for: play)
        return suited.first { $0.id == styleID } ?? suited.first
    }
}

extension TemplateCatalog.Pack {
    /// The world's own cast for a role.
    func items(for role: String) -> [TemplateCatalog.Item] {
        switch role {
        case "hero": [hero]
        case "catch": goodies
        case "dodge": hazards
        default: []
        }
    }

    func art(for role: String) -> [String] { items(for: role).map(\.art) }
}
