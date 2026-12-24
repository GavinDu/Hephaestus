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
