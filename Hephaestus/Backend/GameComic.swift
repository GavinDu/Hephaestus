import Foundation

// MARK: - A game's comic

/// The comic that tells a posted game's story (generator docs/COMIC.md): the
/// author's own pictures and words when they chose to show them, otherwise
/// one made of what the game already shows. The first panel is the cover.
struct GameComic: Decodable, Equatable {
    struct Panel: Decodable, Equatable {
        /// A photo is the author's original picture; art is a sprite of the
        /// game; a poster is its first scene; words have no picture.
        enum Kind: String { case photo, art, poster, words }
        /// Who wrote the words. Unknown stays unknown, never a guess.
        enum Writer: String { case author = "creator", helper = "ai" }

        var kind: Kind
        var imageURL: URL?
        /// Width over height, known before the picture loads.
        var aspect: Double?
        var text: String?
        var writer: Writer?
        var isSpeech: Bool

        var hasPicture: Bool { kind != .words }
        var isEmpty: Bool { !hasPicture && text == nil }

        init(kind: Kind, imageURL: URL? = nil, aspect: Double? = nil, text: String? = nil,
             writer: Writer? = nil, isSpeech: Bool = false) {
            self.kind = kind
            self.imageURL = imageURL
            self.aspect = aspect
            self.text = text
            self.writer = writer
            self.isSpeech = isSpeech
        }

        private enum CodingKeys: String, CodingKey { case kind, image_url, aspect, text, from, speech }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let raw = FeedGame.resolvePreviewURL(try? c.decode(String.self, forKey: .image_url))
            imageURL = raw.flatMap { URL(string: $0) }
            // A picture this version can't place still leaves its words.
            kind = imageURL == nil ? .words
                : (try? c.decode(String.self, forKey: .kind)).flatMap(Kind.init(rawValue:)) ?? .words
            aspect = try? c.decode(Double.self, forKey: .aspect)
            text = FeedGame.ideaLine(try? c.decode(String.self, forKey: .text))
            writer = (try? c.decode(String.self, forKey: .from)).flatMap(Writer.init(rawValue:))
            isSpeech = (try? c.decode(Bool.self, forKey: .speech)) ?? false
        }
    }

    /// True when the author chose this comic themselves.
    var isAuthors: Bool
    var panels: [Panel]
    /// The author's answer to "Why did you make this?".
    var why: String?

    init(isAuthors: Bool, panels: [Panel], why: String? = nil) {
        self.isAuthors = isAuthors
        self.panels = panels
        self.why = why
    }

    private enum CodingKeys: String, CodingKey { case source, panels, why }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isAuthors = (try? c.decode(String.self, forKey: .source)) == "author"
        panels = ((try? c.decode([Panel].self, forKey: .panels)) ?? []).filter { !$0.isEmpty }
        why = isAuthors ? FeedGame.ideaLine(try? c.decode(String.self, forKey: .why)) : nil
    }
}

// MARK: - Choosing it

/// GET /v1/games/{id}/comic/draft: everything the author gave, laid out.
/// Only the author can read it.
struct ComicDraftReply: Decodable {
    struct Panel: Decodable {
        var picture: String?
        var shown: GameComic.Panel

        private enum CodingKeys: String, CodingKey { case picture }

        init(from decoder: Decoder) throws {
            picture = try? decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .picture)
            shown = try GameComic.Panel(from: decoder)
        }
    }

    struct Limits: Decodable {
        var panels: Int
        var text: Int
        var why: Int
    }

    var title: String?
    /// pending, approved, rejected, removed, or empty when none was chosen.
    var status: String?
    var why: String?
    var panels: [Panel]
    /// Every picture that can be used, also the ones a comic left out.
    var pictures: [Panel]?
    var limits: Limits
}

/// What the author sends back. The server decides who wrote each line.
struct ComicChoice: Encodable, Equatable {
    struct Panel: Encodable, Equatable {
        var picture: String?
        var text: String
        var speech: Bool
    }

    var panels: [Panel]
    var why: String
}

/// The author's comic while they decide what goes in.
struct ComicDraft: Equatable {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        var picture: String?
        var shown: GameComic.Panel
        /// The generator's own line, when that is what this started as.
        var helperLine: String?
        var text: String
        var isSpeech: Bool
        var isIncluded = true

        var line: String? { FeedGame.ideaLine(text) }

        /// A line the generator wrote is the author's once they change it.
        var writer: GameComic.Panel.Writer? {
            guard let line else { return nil }
            guard let helperLine else { return .author }
            return line.caseInsensitiveCompare(helperLine) == .orderedSame ? .helper : .author
        }

        /// Left in the comic, with something to show.
        var counts: Bool { isIncluded && (picture != nil || line != nil) }
    }

    var items: [Item]
    var why: String
    var maxPanels: Int
    var maxText: Int
    var maxWhy: Int
    var title: String?
    /// Where the comic sent before stands; empty when there is none.
    var status: String

    init(_ reply: ComicDraftReply) {
        items = reply.panels.map { panel in
            Item(picture: panel.picture, shown: panel.shown,
                 helperLine: panel.shown.writer == .helper ? panel.shown.text : nil,
                 text: panel.shown.text ?? "", isSpeech: panel.shown.isSpeech)
        }
        // The author's pictures that are not in the comic come last, off.
        let used = Set(reply.panels.compactMap(\.picture))
        for left in reply.pictures ?? [] where left.shown.kind == .photo {
            guard let picture = left.picture, !used.contains(picture) else { continue }
            items.append(Item(picture: picture, shown: left.shown, text: "", isSpeech: false, isIncluded: false))
        }
        title = FeedGame.ideaLine(reply.title)
        why = reply.why ?? ""
        maxPanels = reply.limits.panels
        maxText = reply.limits.text
        maxWhy = reply.limits.why
        status = reply.status ?? ""
    }

    private var chosen: [Item] { items.filter(\.counts) }

    var hasTooMany: Bool { chosen.count > maxPanels }
    var canSend: Bool { !chosen.isEmpty && !hasTooMany }
    /// How many of the author's own pictures would be public.
    var photoCount: Int { chosen.filter { $0.shown.kind == .photo }.count }

    var choice: ComicChoice {
        ComicChoice(
            panels: chosen.map { .init(picture: $0.picture, text: $0.line ?? "", speech: $0.isSpeech && $0.line != nil) },
            why: FeedGame.ideaLine(why) ?? "")
    }

    /// The comic as people will see it.
    var preview: GameComic {
        GameComic(isAuthors: true, panels: chosen.map { item in
            var panel = item.shown
            panel.text = item.line
            panel.writer = item.writer
            panel.isSpeech = item.isSpeech && item.line != nil
            return panel
        }, why: FeedGame.ideaLine(why))
    }

    mutating func move(_ id: UUID, by step: Int) {
        guard let from = items.firstIndex(where: { $0.id == id }), items.indices.contains(from + step) else { return }
        items.swapAt(from, from + step)
    }

    /// Whether anything was changed that a new review would be for.
    func differs(from other: ComicDraft) -> Bool { choice != other.choice }
}

/// Why the backend refused a comic, from its fixed error codes. Nothing was
/// posted or changed when it did.
enum ComicRejection: Error, Equatable {
    case wordsRefused, pictureRefused, picturesUnavailable

    private struct Reply: Decodable { var error: String }

    static func from(status: Int, body: Data) -> ComicRejection? {
        guard [400, 422, 503].contains(status),
              let reply = try? JSONDecoder().decode(Reply.self, from: body) else { return nil }
        switch reply.error {
        case "invalid_comic": return .wordsRefused
        case "comic_picture_refused": return .pictureRefused
        case "comic_pictures_unavailable": return .picturesUnavailable
        default: return nil
        }
    }

    var message: String {
        switch self {
        case .wordsRefused:
            "Something in your comic can't be shown. Check its words and try again. Nothing was sent."
        case .pictureRefused:
            "One of your pictures can't be shown in a comic. Take it out and try again. Nothing was sent."
        case .picturesUnavailable:
            "Your pictures can't be checked right now. Try again later, or turn your comic off. Nothing was sent."
        }
    }
}

extension ComicRejection: BackendRejection {}
