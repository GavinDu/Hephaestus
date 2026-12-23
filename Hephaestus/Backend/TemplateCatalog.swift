import Foundation

/// GET /v1/templates: the short questions a new creator answers, and the
/// ways to play, ready-made worlds and looks behind them. The backend makes
/// a playable game from any combination it lists (docs/TEMPLATES.md in
/// html5-game-generator).
struct TemplateCatalog: Decodable, Equatable {
    struct Question: Decodable, Equatable {
        var id: String
        var prompt: String
        var options: [String]
    }

    /// One way to play.
    struct Play: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String
        /// The looks that suit it, best first.
        var styles: [String]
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

    /// A reply with nothing to pick from is no use to a creator.
    var isUsable: Bool { !plays.isEmpty && !packs.isEmpty && !styles.isEmpty }

    func prompt(_ question: String, or fallback: String) -> String {
        questions.first { $0.id == question }?.prompt ?? fallback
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
        let path = item.art.replacingOccurrences(of: "{style}", with: style)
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

    /// Picking a way to play keeps the look when it suits it, and otherwise
    /// falls back to its best one, so the pair always fits.
    mutating func pickPlay(_ id: String?, in catalog: TemplateCatalog) {
        let play = catalog.play(id)
        guard id == nil || play != nil else { return }
        playID = play?.id
        if !catalog.styles(for: play).contains(where: { $0.id == styleID }) { styleID = nil }
    }

    mutating func pickPack(_ id: String, in catalog: TemplateCatalog) {
        guard let pack = catalog.pack(id) else { return }
        packID = pack.id
    }

    mutating func pickStyle(_ id: String, for play: TemplateCatalog.Play?, in catalog: TemplateCatalog) {
        guard catalog.styles(for: play).contains(where: { $0.id == id }) else { return }
        styleID = id
    }

    /// The way to play and the world of a ready-made game: the first of
    /// each until the creator picks.
    func readyMadePlay(in catalog: TemplateCatalog) -> TemplateCatalog.Play? {
        catalog.play(playID) ?? catalog.plays.first
    }

    func readyMadePack(in catalog: TemplateCatalog) -> TemplateCatalog.Pack? {
        catalog.pack(packID) ?? catalog.packs.first
    }

    func style(for play: TemplateCatalog.Play?, in catalog: TemplateCatalog) -> TemplateCatalog.Style? {
        let suited = catalog.styles(for: play)
        return suited.first { $0.id == styleID } ?? suited.first
    }
}
