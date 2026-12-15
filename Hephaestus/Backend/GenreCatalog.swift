import Foundation

/// GET /v1/genres: how a generated game is played (genre) and how it looks
/// (style). Each genre lists the styles that suit it, best first; the
/// backend accepts any genre with any style its genre lists.
struct GenreCatalog: Decodable, Equatable {
    struct Mechanic: Decodable, Equatable {
        var id: String
        var roles: String
        var play: String
    }

    struct Genre: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String
        var controls: [String]
        var styles: [String]
        var mechanics: [Mechanic]?
    }

    struct Style: Decodable, Equatable, Identifiable {
        var id: String
        var name: String
        var summary: String
    }

    var genres: [Genre]
    var styles: [Style]
    var default_genre: String?

    func genre(_ id: String?) -> Genre? {
        guard let id else { return nil }
        return genres.first { $0.id == id }
    }

    /// The genre a game gets when the creator picks none.
    var defaultGenre: Genre? {
        genre(default_genre) ?? genres.first
    }

    /// Styles that suit a genre, in the genre's order (best first). Unknown
    /// style ids from a newer backend are skipped rather than shown blank.
    func styles(for genreID: String?) -> [Style] {
        guard let g = genre(genreID) ?? defaultGenre else { return [] }
        return g.styles.compactMap { id in styles.first { $0.id == id } }
    }
}

/// The creator's genre and style picks. Kept as pure policy so the picker,
/// the request body and the tests agree on what is sent.
struct GenreStyleSelection: Equatable {
    private(set) var genreID: String?
    private(set) var styleID: String?

    /// Picking a genre keeps the chosen style when the genre lists it, and
    /// otherwise moves to the genre's best style, so the pair always fits.
    mutating func pickGenre(_ id: String, in catalog: GenreCatalog) {
        guard let g = catalog.genre(id) else { return }
        genreID = g.id
        if let styleID, g.styles.contains(styleID) { return }
        styleID = g.styles.first
    }

    /// A style is only taken when it suits the current (or default) genre.
    mutating func pickStyle(_ id: String, in catalog: GenreCatalog) {
        guard catalog.styles(for: genreID).contains(where: { $0.id == id }) else { return }
        styleID = id
    }

    /// The genre shown as selected: the pick, or the backend's default.
    func shownGenreID(in catalog: GenreCatalog) -> String? {
        catalog.genre(genreID)?.id ?? catalog.defaultGenre?.id
    }

    /// The style shown as selected: the pick, or the genre's best style.
    func shownStyleID(in catalog: GenreCatalog) -> String? {
        let suited = catalog.styles(for: genreID)
        if let styleID, suited.contains(where: { $0.id == styleID }) { return styleID }
        return suited.first?.id
    }

    /// What goes on the wire. Without a catalog nothing is sent: an older
    /// backend has no genres, and the game is built as before. A pick the
    /// catalog does not support is dropped rather than rejected later.
    func requestPicks(catalog: GenreCatalog?) -> (genre: String?, style: String?) {
        guard let catalog else { return (nil, nil) }
        let genre = catalog.genre(genreID)?.id
        let style = styleID.flatMap { id in
            catalog.styles(for: genre).contains(where: { $0.id == id }) ? id : nil
        }
        return (genre, style)
    }
}
