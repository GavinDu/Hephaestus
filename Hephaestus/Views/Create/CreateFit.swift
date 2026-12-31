import Foundation

/// How well every ready-made answer goes with what a creator added: what
/// their pictures show, what they called them, and their idea. The server
/// says what goes with what (`TemplateCatalog.subjects`); it is matched here
/// on the device, and nothing of it is sent.
struct CreateFit {
    /// One thing found in a picture or in the idea.
    struct Found: Equatable {
        var subject: TemplateCatalog.Subject
        /// The picture that shows it; nil for the idea.
        var piece: UUID?
        /// What it went by ("strawberry").
        var word: String
        /// How much it counts: the creator's own words more than what a
        /// picture shows, and what is behind somebody less.
        var weight: Double
        /// Good enough to suggest with, not to say.
        var isGuess = false
    }

    /// Everything found, picture by picture, the main thing of each first.
    let found: [Found]
    /// What everybody in a picture is, and nothing more.
    let person: TemplateCatalog.Subject?
    /// The best answer of one thing counts this much; the ones after it
    /// less. An outside leaning is at most 1, so it never beats a match.
    private static let ranks = [2.0, 1.6, 1.3, 1.1]

    init(pieces: [CreateRecommender.Piece], idea: String, catalog: TemplateCatalog) {
        let subjects = catalog.subjects ?? []
        person = subjects.first { $0.id == "person" }
        guard !subjects.isEmpty else {
            found = []
            return
        }
        let names = Names.of(subjects)
        found = names.inText(idea).map { Found(subject: $0.subject, piece: nil, word: $0.word, weight: 1.5) }
            + pieces.flatMap { Self.shown(by: $0, names, person: subjects.first { $0.id == "person" }) }
    }

    /// The main thing a picture shows.
    func main(_ piece: UUID) -> Found? { found.first { $0.piece == piece } }

    /// How far everything found speaks for an answer; 0 when nothing does.
    func score(_ question: String, _ answer: String) -> Double {
        found.reduce(0) { sum, thing in
            guard let at = thing.subject.goes[question]?.firstIndex(of: answer) else { return sum }
            // Where it was taken says more about the world than who is there.
            let weight = question == "pack" && thing.subject.place != nil ? max(thing.weight, 1.5) : thing.weight
            return sum + weight * (at < Self.ranks.count ? Self.ranks[at] : 1)
        }
    }

    /// The answers that go with it, best first.
    func ranked(_ question: String, among answers: [String]) -> [String] {
        Self.bestFirst(answers) { score(question, $0) }.filter { $0.score > 0 }.map(\.id)
    }

    /// An answer and how well it fits.
    struct Ranked {
        var id: String
        var score: Double
        var at: Int
    }

    /// Answers by score. Those that fit alike keep their order.
    static func bestFirst(_ answers: [String], score: (String) -> Double) -> [Ranked] {
        var out: [Ranked] = []
        for (at, id) in answers.enumerated() { out.append(Ranked(id: id, score: score(id), at: at)) }
        return out.sorted { a, b in a.score == b.score ? a.at < b.at : a.score > b.score }
    }

    // MARK: Reading

    private static func shown(by piece: CreateRecommender.Piece, _ names: Names, person: TemplateCatalog.Subject?) -> [Found] {
        var out: [Found] = []
        func add(_ subject: TemplateCatalog.Subject, _ word: String, _ weight: Double, isGuess: Bool = false) {
            guard !out.contains(where: { $0.subject.id == subject.id }) else { return }
            out.append(Found(subject: subject, piece: piece.id, word: word, weight: weight, isGuess: isGuess))
        }
        for match in names.inText(piece.caption) { add(match.subject, match.word, 1.5) }
        // Somebody in a picture is a person here and nothing more.
        if piece.isPerson, let person { add(person, "", 1) }
        for label in piece.signals.labels {
            if let match = names.ofLabel(label) { add(match.subject, match.word, 1) }
        }
        // "Sky" says less than the tower that may be in front of it.
        if out.allSatisfy({ $0.subject.broad == true }) {
            for label in piece.signals.maybe {
                if let match = names.ofLabel(label) { add(match.subject, match.word, 0.6, isGuess: true) }
            }
        } else if !out.contains(where: { $0.subject.place != nil }) {
            // Where a dog sits is worth a guess: it only leans to a world.
            for label in piece.signals.maybe {
                if let match = names.ofLabel(label), match.subject.place != nil, match.subject.broad != true {
                    add(match.subject, match.word, 1, isGuess: true)
                    break
                }
            }
        }
        // A dog is also an animal, which says less.
        if out.contains(where: { $0.subject.broad != true }) { out.removeAll { $0.subject.broad == true } }
        // Everybody wears something, so that says nothing about a photo.
        // Their ball or their dog says more about the game than that somebody
        // is there.
        if piece.isPerson {
            out.removeAll { $0.subject.id == "clothes" }
            out = out.filter { $0.subject.id != "person" } + out.filter { $0.subject.id == "person" }
        }
        // "Rodent" comes before "squirrel", and the game calls it a squirrel.
        if names.inText(piece.caption).isEmpty, let plain = piece.signals.plainName, let named = names.ofLabel(plain),
           let at = out.firstIndex(where: { $0.subject.id == named.subject.id }) {
            var it = out.remove(at: at)
            it.word = named.word
            out.insert(it, at: 0)
        }
        // A house behind a hedge is a house.
        if piece.signals.isPlace, names.inText(piece.caption).isEmpty, let name = piece.signals.placeName,
           let named = names.ofLabel(name), named.subject.place != nil {
            var it = out.first { $0.subject.id == named.subject.id }
                ?? Found(subject: named.subject, piece: piece.id, word: named.word, weight: 1, isGuess: true)
            it.word = named.word
            out = [it] + out.filter { $0.subject.id != named.subject.id }
        }
        // Whoever or whatever is in front counts, and what is behind a bit.
        if out.contains(where: { $0.subject.alive == true }) || piece.signals.hasSubject {
            out = out.filter { $0.subject.place == nil } + out.filter { $0.subject.place != nil }
        }
        return out.prefix(3).enumerated().map { at, thing in
            var thing = thing
            if at > 0 { thing.weight *= thing.subject.place == nil ? 0.5 : 0.3 }
            return thing
        }
    }

    /// Every name of every subject, ready to look up.
    private struct Names {
        typealias Match = (subject: TemplateCatalog.Subject, word: String)
        private var byName: [String: Match] = [:]
        private var longest = 1

        /// The page asks on every change, and the names stay the same.
        private static var last: (subjects: [TemplateCatalog.Subject], names: Names)?

        static func of(_ subjects: [TemplateCatalog.Subject]) -> Names {
            if let last, last.subjects == subjects { return last.names }
            var names = Names()
            for subject in subjects {
                for word in subject.words {
                    let parts = CreateWords.list(in: word).map(CreateWords.singular)
                    let name = parts.joined(separator: " ")
                    if names.byName[name] == nil { names.byName[name] = (subject, word) }
                    names.longest = max(names.longest, parts.count)
                }
            }
            last = (subjects, names)
            return names
        }

        /// The subject a whole label names: "polar_bear" is a bear and
        /// "ice_cream" is no ice. The longest name wins.
        func ofLabel(_ label: String) -> Match? {
            let words = CreateWords.list(in: label).map(CreateWords.singular)
            for length in stride(from: min(longest, words.count), to: 0, by: -1) {
                if let match = byName[words.suffix(length).joined(separator: " ")] { return match }
            }
            return nil
        }

        /// The subjects a creator's own words name, in their order.
        func inText(_ text: String) -> [Match] {
            let words = CreateWords.list(in: text).map(CreateWords.singular)
            var out: [Match] = []
            var at = 0
            while at < words.count {
                var step = 1
                for length in stride(from: min(longest, words.count - at), to: 0, by: -1) {
                    guard let match = byName[words[at..<(at + length)].joined(separator: " ")] else { continue }
                    if !out.contains(where: { $0.subject.id == match.subject.id }) { out.append(match) }
                    step = length
                    break
                }
                at += step
            }
            return out
        }
    }
}
