import Foundation

/// Pure rules for the comics: which panels a game has, how they sit
/// on the page and what each one says out loud.
enum ComicPolicy {
    /// Two short panels can share a row; a longer line gets the page's width.
    static let mostTextInHalf = 60

    /// The game's comic, or a one-panel one made of its poster and the line
    /// its author published when the backend sends none.
    static func comic(for game: FeedGame) -> GameComic {
        if let comic = game.comic, !comic.panels.isEmpty { return comic }
        let line = HomePostPolicy.caption(caption: nil, idea: game.idea)
            ?? HomePostPolicy.caption(caption: game.caption, idea: nil)
        return GameComic(isAuthors: false, panels: [
            .init(kind: .poster, imageURL: game.previewPosterURL.flatMap { URL(string: $0) },
                  text: line, writer: line == nil ? nil : .author)])
    }

    /// The panels a reader turns through: the author's answer to why they
    /// made it is one of them.
    static func panelCount(_ comic: GameComic) -> Int {
        comic.panels.count + (comic.why == nil ? 0 : 1)
    }

    /// Indexes of the panels in each row: the cover alone, then one wide
    /// panel, then two that share a row when both are short, and so on.
    /// Large text keeps every panel on its own row.
    static func rows(_ panels: [GameComic.Panel], stacked: Bool) -> [[Int]] {
        guard !panels.isEmpty else { return [] }
        var rows = [[0]]
        var next = 1
        var pairNext = false
        while next < panels.count {
            if pairNext, !stacked, next + 1 < panels.count,
               fitsHalf(panels[next]), fitsHalf(panels[next + 1]) {
                rows.append([next, next + 1])
                next += 2
                pairNext = false
            } else {
                rows.append([next])
                next += 1
                pairNext = true
            }
        }
        return rows
    }

    static func fitsHalf(_ panel: GameComic.Panel) -> Bool {
        panel.hasPicture && (panel.text?.count ?? 0) <= mostTextInHalf
    }

    /// How wide a full-width picture is against its height. Very tall and
    /// very wide pictures are cropped a little, so a panel fits the screen.
    static func pictureAspect(_ panel: GameComic.Panel, isCover: Bool) -> Double {
        switch panel.kind {
        case .photo:
            guard let aspect = panel.aspect, aspect.isFinite, aspect > 0 else { return isCover ? 1 : 1.4 }
            return min(max(aspect, 0.8), 1.9)
        case .poster: return 0.9
        case .art: return isCover ? 1.1 : 1.7
        case .words: return isCover ? 1.7 : 3
        }
    }

    // MARK: Words

    /// Who made it, on the cover. `name` is nil for the reader's own comic.
    static func byline(_ comic: GameComic, name: String?) -> String {
        let who = name ?? "you"
        let photos = comic.panels.filter { $0.kind == .photo }.count
        let pictures = photos == 1 ? "picture" : "pictures"
        let ownWords = comic.why != nil || comic.panels.contains { $0.writer == .author }
        guard comic.isAuthors else { return "By \(who)" }
        switch (ownWords, photos > 0) {
        case (true, true): return "Story and \(pictures) by \(who)"
        case (false, true): return "\(pictures.capitalized) by \(who)"
        case (true, false): return "Story by \(who)"
        case (false, false): return "By \(who)"
        }
    }

    struct LegendEntry: Equatable, Identifiable {
        let writer: GameComic.Panel.Writer
        let title: String
        var id: String { title }
    }

    /// What the caption colors mean, only for the ones on this page.
    static func legend(_ comic: GameComic, name: String?) -> [LegendEntry] {
        var entries: [LegendEntry] = []
        if comic.why != nil || comic.panels.contains(where: { $0.writer == .author }) {
            entries.append(.init(writer: .author, title: name.map { "\($0)'s own words" } ?? "Your own words"))
        }
        if comic.panels.contains(where: { $0.writer == .helper }) {
            entries.append(.init(writer: .helper, title: "Added by the story helper"))
        }
        return entries
    }

    /// What VoiceOver reads for one panel, in reading order: where the
    /// reader is, what the picture is, and who says what.
    static func spoken(_ panel: GameComic.Panel, number: Int, of total: Int, name: String?) -> String {
        var parts = ["Panel \(number) of \(total)."]
        switch panel.kind {
        case .photo: parts.append(name.map { "\($0)'s own picture." } ?? "Your own picture.")
        case .art: parts.append("Art from the game.")
        case .poster: parts.append("The game's first scene.")
        case .words: break
        }
        if let text = panel.text {
            switch panel.writer {
            case .author: parts.append(name.map { "\($0) wrote: \(text)" } ?? "You wrote: \(text)")
            case .helper: parts.append("The story helper added: \(text)")
            case nil: parts.append(text)
            }
        }
        return parts.joined(separator: " ")
    }

    static func panelBadge(_ count: Int) -> String? {
        count > 1 ? "\(count) panels" : nil
    }

    /// The whole of a cover in one sentence.
    static func coverLabel(title: String, creator: String, panels: Int, remix: RemixOrigin? = nil) -> String {
        var label = "\(title), a comic by \(creator)"
        if let remix = HomePostPolicy.remixLine(remix) { label += ", \(remix)" }
        if let badge = panelBadge(panels) { label += ", \(badge)" }
        return label
    }

    /// The caption under the comic, unless a panel already says it.
    static func captionBelow(_ game: FeedGame, comic: GameComic) -> String? {
        guard let caption = HomePostPolicy.caption(caption: game.caption, idea: nil),
              !comic.panels.contains(where: { $0.text == FeedGame.ideaLine(caption) }) else { return nil }
        return caption
    }

    // MARK: Choosing

    /// What a panel is, on the page where its author decides about it.
    static func itemName(_ item: ComicDraft.Item) -> String {
        switch item.shown.kind {
        case .photo: "Your own picture"
        case .art: "Art from your game"
        case .poster: "Your game's first scene"
        case .words: "Words only"
        }
    }

    /// One line about what would go public.
    static func choiceSummary(_ draft: ComicDraft) -> String {
        if draft.hasTooMany { return "Turn some off: a comic has room for \(draft.maxPanels)" }
        let panels = panelCount(draft.preview)
        guard draft.canSend else { return "Nothing chosen yet" }
        var line = panels == 1 ? "1 panel" : "\(panels) panels"
        switch draft.photoCount {
        case 0: line += ", none of your own pictures"
        case 1: line += ", 1 of your own pictures"
        default: line += ", \(draft.photoCount) of your own pictures"
        }
        return line
    }

    /// What sending it does: a comic that is out already only changes.
    static func sendTitle(_ status: String) -> String {
        ["pending", "approved"].contains(status) ? "Save changes" : "Show my comic"
    }

    /// Where a comic sent earlier stands.
    static func statusLine(_ status: String) -> String? {
        switch status {
        case "pending": "Your comic needs a quick check first. Until then people see the one made from your game."
        case "approved": "People can see your comic."
        case "rejected": "Your comic was taken down. Change it and send it again."
        default: nil
        }
    }
}
