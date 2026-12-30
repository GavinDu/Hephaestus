import Foundation

/// The words around a creator's own cast: what a game is called and what
/// happens in it. The server sends the sentences, with slots; the app fills
/// them on the device.
enum CreateWording {
    /// What a caption calls its subject, as the server reads it: "my cat
    /// Mochi" and "Mochi the cat" are Mochi, "my old boat" is an old boat.
    static func name(in caption: String) -> String {
        let lead: Set<String> = ["this", "is", "it's", "its", "here's", "meet", "my", "our", "a", "an", "the", "his", "her", "their"]
        var words = CreateContentPolicy.cleaned(caption)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;: "))
            .split(separator: " ").map(String.init)
        while words.count > 1, lead.contains(words[0].lowercased()) { words.removeFirst() }
        func isName(_ word: String) -> Bool { word.first?.isUppercase == true }
        let ending = words.reversed().prefix(while: isName).count
        if ending > 0, ending < words.count { return words.suffix(ending).joined(separator: " ") }
        if let the = words.dropFirst().firstIndex(where: { $0.lowercased() == "the" }), words[..<the].allSatisfy(isName) {
            return words[..<the].joined(separator: " ")
        }
        return words.joined(separator: " ")
    }

    /// What happens to a subject that its photo cuts off. Nil when nothing
    /// is missing, or when the whole photo is used.
    static func finishing(_ picture: CreatePicture, as role: CreateContentRole?) -> String? {
        guard picture.shownCutout(as: role) != nil, picture.signals.cut.missing > 0 || picture.signals.figure != nil else { return nil }
        let isPerson = picture.signals.figure != nil
        return isPerson ? "Your photo cuts them off. The game draws the rest, so nobody is half there."
            : "Your photo cuts part of it off. The game finishes it, so nothing is half there."
    }

    /// More than one of something.
    static func several(_ name: String) -> String {
        let word = name.lowercased()
        if word.isEmpty || word.hasSuffix("s") || ["fish", "sheep", "deer"].contains(where: word.hasSuffix) { return name }
        let uncounted = ["fruit", "bread", "cheese", "soup", "salad", "coffee", "juice", "chocolate"]
        if uncounted.contains(word) { return name }
        if word.hasSuffix("leaf") { return name.dropLast() + "ves" }
        if ["sh", "ch", "x", "z"].contains(where: word.hasSuffix) { return name + "es" }
        if word.hasSuffix("y"), let before = word.dropLast().last, !"aeiou".contains(before) { return name.dropLast() + "ies" }
        return name + "s"
    }

    /// "Little Explorer", "In the Garden" as part of a title.
    static func titled(_ text: String) -> String {
        let small: Set<String> = ["a", "an", "and", "at", "by", "in", "of", "on", "the", "to"]
        return text.split(separator: " ").map { word in
            small.contains(String(word)) ? String(word) : word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// A line with every slot filled, or nil when there is nothing for one.
    /// An empty filling takes its space along.
    static func fill(_ line: String, with slots: [String: String?]) -> String? {
        var out = line
        for (slot, value) in slots where out.contains("{\(slot)}") {
            guard let value else { return nil }
            if value.isEmpty { out = out.replacingOccurrences(of: " {\(slot)}", with: "") }
            out = out.replacingOccurrences(of: "{\(slot)}", with: value)
        }
        return out.contains("{") ? nil : sentences(out)
    }

    /// Somebody spoken to is "cat", not "the cat": "Run, {hero}!"
    static func addressed(_ line: String, to hero: String) -> String {
        var name = hero
        for lead in ["the ", "our "] where name.hasPrefix(lead) { name.removeFirst(lead.count) }
        return ["!", "?", "."].reduce(line) { $0.replacingOccurrences(of: ", {hero}\($1)", with: ", \(name)\($1)") }
    }

    /// Every sentence starts with a capital.
    static func sentences(_ text: String) -> String {
        var out = "", isStart = true
        for (i, character) in zip(text.indices, text) {
            out += isStart && character.isLetter ? character.uppercased() : String(character)
            if character == " ", i > text.startIndex, ".!?".contains(text[text.index(before: i)]) { isStart = true }
            else if !character.isWhitespace { isStart = false }
        }
        return out
    }
}
