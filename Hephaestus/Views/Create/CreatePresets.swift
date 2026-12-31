import Foundation

/// One whole set of ready-made answers: an adventure, a world, a look and
/// a cast. What the creator chose, wrote or added always comes on top.
struct CreatePreset: Equatable {
    var answers = TemplateSelection()
    /// Which of the names for its way to play it uses.
    var words = 0
    /// The plot it tells (`CreatePlot.id`).
    var plot: String?
}

/// Whole games that fit what a creator added: a few to begin with, and a
/// new one for every tap on Feel lucky.
enum CreatePresets {
    typealias Piece = CreateRecommender.Piece

    private struct Candidate {
        var preset: CreatePreset
        var score: Double
        var play: String
        /// The kind of adventure.
        var kind: String
        var pack: String
        var style: String
        /// Their own thing is collected, and somebody ready-made plays.
        var isSwapped: Bool
    }

    /// The suggested games, best first. The first is the recommended one.
    static func ideas(pieces: [Piece], idea: String, own: TemplateSelection, catalog: TemplateCatalog,
                      most: Int = 3) -> [CreatePreset] {
        let best = CreateRecommender.recommend(pieces: pieces, idea: idea, own: own, catalog: catalog).selection
        let play = best.readyMadePlay(in: catalog)
        let kind = catalog.question("adventure").flatMap { q in best.picked(q, play: play, in: catalog).first ?? q.default }
        var plays = [play?.id ?? ""], kinds = [kind ?? ""]
        var packs = [best.readyMadePack(in: catalog)?.id ?? ""], styles = [best.style(for: play, in: catalog)?.id ?? ""]
        var out = [CreatePreset()]
        var left = candidates(pieces: pieces, idea: idea, own: own, catalog: catalog)
        while out.count < most {
            // Another kind of adventure each, and somewhere else when more
            // than one world fits.
            func worth(_ c: Candidate) -> Double {
                var worth = c.score
                if !kinds.contains(c.kind) { worth += 1.6 }
                if !plays.contains(c.play) { worth += 0.8 }
                if !packs.contains(c.pack) { worth += 1.6 }
                if !styles.contains(c.style) { worth += 0.4 }
                // Their own thing plays first. In the last idea somebody
                // may be after it instead.
                if c.isSwapped { worth += out.count == most - 1 ? 1 : -3 }
                return worth
            }
            func isShown(_ c: Candidate) -> Bool {
                plays.indices.contains { plays[$0] == c.play && kinds[$0] == c.kind && packs[$0] == c.pack && styles[$0] == c.style }
            }
            var pick: Int?
            for (i, c) in left.enumerated() where !isShown(c) {
                if let best = pick, worth(left[best]) >= worth(c) { continue }
                pick = i
            }
            guard let pick else { break }
            let next = left.remove(at: pick)
            plays.append(next.play)
            kinds.append(next.kind)
            packs.append(next.pack)
            styles.append(next.style)
            out.append(next.preset)
        }
        return out
    }

    /// The set after `taps` taps. No two in a row play the same way, or are
    /// the same kind of adventure, as long as the creator left that open, and
    /// a set comes back only after all the others. Nil when they decided
    /// everything themselves.
    static func lucky(taps: Int, seed: UInt64, pieces: [Piece], idea: String, own: TemplateSelection,
                      catalog: TemplateCatalog) -> CreatePreset? {
        var left = candidates(pieces: pieces, idea: idea, own: own, catalog: catalog)
        guard left.count > 1 else { return nil }
        var dice = Dice(state: seed)
        for i in left.indices.dropLast().reversed() { left.swapAt(i + 1, Int(dice.next() % UInt64(i + 2))) }
        var order: [Candidate] = []
        var used: [String: Int] = [:]
        while !left.isEmpty {
            // The way to play that came up least, never the last one again,
            // then somewhere else, then another look.
            func rank(_ c: Candidate) -> Int {
                let last = order.last
                var rank = (used[c.play] ?? 0) * 8
                if c.play == last?.play { rank += 100 }
                if !c.kind.isEmpty, c.kind == last?.kind { rank += 4 }
                if c.pack == last?.pack { rank += 2 }
                if c.style == last?.style { rank += 1 }
                return rank
            }
            var at = 0, best = Int.max
            for (i, c) in left.enumerated() where rank(c) < best { (at, best) = (i, rank(c)) }
            let next = left.remove(at: at)
            used[next.play, default: 0] += 1
            order.append(next)
        }
        return order[max(0, taps - 1) % order.count].preset
    }

    /// Every set that fits, in the catalog's order.
    private static func candidates(pieces: [Piece], idea: String, own: TemplateSelection,
                                   catalog: TemplateCatalog) -> [Candidate] {
        let fit = CreateFit(pieces: pieces, idea: idea, catalog: catalog)
        let words = CreateWords.set(in: idea)
        // Another kind of game only for a creator who picked one.
        let plays = own.playID == nil ? catalog.mainPlays : catalog.plays.filter { own.playID == $0.id }
        let roomy = plays.filter { play in
            keepsEverything(play, pieces: pieces, idea: idea, fit: fit, catalog: catalog)
                && (!isEating(play) || hasFood(play, own: own, fit: fit, catalog: catalog))
        }

        func world(_ id: String) -> Double {
            let fits = fit.score("pack", id)
            let named = CreateRecommender.worldMatch(id, pieces: pieces, idea: words, catalog: catalog)?.score ?? 0
            // What goes with their pictures has counted the same words.
            return fits + (fits > 0 && words.isEmpty ? 0.4 * named : named)
        }
        let packs = catalog.packs.map(\.id).filter { own.packID == nil || own.packID == $0 }
        let fitting = packs.filter { world($0) > 0 }
        let isDark = CreateRecommender.isDark(pieces)

        var out: [Candidate] = []
        for play in roomy.isEmpty ? plays : roomy {
            let howWell = fit.score("play", play.id)
                + (CreateRecommender.playMatch(play.id, pieces: pieces, idea: words, catalog: catalog)?.score ?? 0)
            let offered = catalog.styles(for: play).map(\.id).filter { own.styleID == nil || own.styleID == $0 }
            let suited = offered.filter { fit.score("style", $0) > 0 || $0 == "neon" && isDark }
            // The most popular kinds come first, after those that fit.
            let asked = catalog.question("adventure")
            var kinds = asked.map { own.picked($0, play: play, in: catalog) } ?? []
            if kinds.isEmpty, let asked {
                kinds = CreateFit.bestFirst(catalog.choices(asked, for: play).map(\.id)) { fit.score(asked.id, $0) }.map(\.id)
            }
            for pack in fitting.isEmpty ? packs : fitting {
                for style in suited.isEmpty ? offered : suited {
                    let n = out.count
                    var preset = CreatePreset(words: n)
                    preset.answers.pickPlay(play.id, in: catalog)
                    preset.answers.pickPack(pack, in: catalog)
                    preset.answers.pickStyle(style, for: play, in: catalog)
                    let kind = kinds.isEmpty ? "" : kinds[n % kinds.count]
                    if let asked, !kind.isEmpty { preset.answers.set([kind], of: asked, play: play, in: catalog) }
                    let isSwapped = n % 2 == 1 && canSwap(play, pieces: pieces, own: own, fit: fit, catalog: catalog)
                    if !pieces.isEmpty {
                        cast(&preset.answers, for: play, turn: n, withHero: isSwapped, fit: fit, catalog: catalog)
                    }
                    // Nobody ready-made suits it: their own thing plays.
                    let hasHero = preset.answers.isAnswered("hero")
                    let feel = 0.5 * (fit.score("style", style) + fit.score("adventure", kind))
                    out.append(Candidate(preset: preset, score: howWell + world(pack) + feel,
                                         play: play.id, kind: kind, pack: pack, style: style, isSwapped: hasHero))
                }
            }
        }
        return out
    }

    /// Who and what fill the parts no picture has. They take turns, so two
    /// sets differ in more than their world.
    private static func cast(_ answers: inout TemplateSelection, for play: TemplateCatalog.Play, turn: Int,
                             withHero: Bool, fit: CreateFit, catalog: TemplateCatalog) {
        func some(_ question: String, _ most: Int) {
            guard let q = catalog.question(question) else { return }
            var offered = catalog.choices(q, for: play)
            // A drawn car is no hero for a photo of a car.
            if question == "hero" { offered.removeAll { isSame($0, as: fit) } }
            // A cat chases yarn, and eats fish.
            if question == "catch", isEating(play) { offered = offered.filter(isFood) }
            let ids = fit.ranked(question, among: offered.map(\.id)).prefix(4)
            guard !ids.isEmpty else { return }
            let start = turn % ids.count
            answers.set(Array((Array(ids[start...]) + ids[..<start]).prefix(most)), of: q, play: play, in: catalog)
        }
        if withHero { some("hero", 1) }
        some("catch", 2)
        some("dodge", 1)
    }

    private static func isSame(_ choice: TemplateCatalog.Choice, as fit: CreateFit) -> Bool {
        let names = Set(choice.words ?? [choice.name])
        return fit.found.contains { $0.subject.handy == true && !names.isDisjoint(with: $0.subject.words) }
    }

    /// A cake can be the hero, or what a hero is after. Only pictures of
    /// things swap: whoever is in a picture plays.
    private static func canSwap(_ play: TemplateCatalog.Play, pieces: [Piece], own: TemplateSelection,
                                fit: CreateFit, catalog: TemplateCatalog) -> Bool {
        if isEating(play), !inedible(pieces, fit: fit).isEmpty { return false }
        let things = pieces.filter { !$0.isPlace }
        // Something nobody has a word for is no good to chase.
        guard things.allSatisfy({ !$0.caption.isEmpty || $0.signals.likelyName != nil }) else { return false }
        return !things.isEmpty && !own.isAnswered("hero") && !own.isAnswered("catch")
            && catalog.question("hero") != nil && catalog.asks("catch", for: play)
            && things.allSatisfy { !$0.isPerson && !$0.isAnimal && $0.role == nil && $0.signals != CreateAssetSignals() }
    }

    private static let food: Set<String> = ["fish", "apple", "carrot", "strawberry", "cookie", "cupcake", "candy",
                                            "pumpkin", "bone", "leaf"]

    private static func isFood(_ choice: TemplateCatalog.Choice) -> Bool {
        !food.isDisjoint(with: choice.words ?? [choice.name])
    }

    /// Whether something to eat goes with what they added. A robot is not
    /// offered crayons.
    private static func hasFood(_ play: TemplateCatalog.Play, own: TemplateSelection, fit: CreateFit,
                                catalog: TemplateCatalog) -> Bool {
        guard !fit.found.isEmpty, !own.isAnswered("catch"), let asked = catalog.question("catch") else { return true }
        return catalog.choices(asked, for: play).contains { isFood($0) && fit.score("catch", $0.id) > 0 }
    }

    private static func isEating(_ play: TemplateCatalog.Play) -> Bool { play.id == "grow" }

    /// Their things that nobody should eat, such as a drawing.
    private static func inedible(_ pieces: [Piece], fit: CreateFit) -> [Piece] {
        let foods: Set<String> = ["sweets", "fruit", "vegetables", "meal", "food", "drink"]
        let edible = Set(fit.found.filter { foods.contains($0.subject.id) }.map(\.piece))
        return pieces.filter { !$0.isPlace && !$0.isPerson && !$0.isAnimal && !edible.contains($0.id) }
    }

    /// Whether everything the creator added or named still has something to
    /// do when it is played this way.
    static func keepsEverything(_ play: TemplateCatalog.Play, pieces: [Piece], idea: String, fit: CreateFit,
                                catalog: TemplateCatalog) -> Bool {
        let isSomebody = pieces.contains { $0.isPerson || $0.isAnimal }
        if isEating(play), inedible(pieces, fit: fit).count > (isSomebody ? 0 : 1) { return false }
        for (question, role) in [("catch", CreateContentRole.goodie), ("dodge", .hazard)] {
            guard let q = catalog.question(question), !CreateRecommender.offers(role, for: play, in: catalog) else { continue }
            if pieces.contains(where: { $0.role == role }) { return false }
            if !CreateRecommender.named(in: idea, among: q.choices ?? []).isEmpty { return false }
            if question == "catch" {
                // One of their things plays the hero; more of them are there
                // to be collected.
                let things = pieces.filter { !$0.isPlace && !$0.isPerson && !$0.isAnimal }.count
                if things > (isSomebody ? 0 : 1) { return false }
            }
        }
        return true
    }

    /// The same numbers for the same seed on every device (SplitMix64).
    struct Dice: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
    }
}
