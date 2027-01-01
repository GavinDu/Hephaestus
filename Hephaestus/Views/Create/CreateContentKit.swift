import Foundation
import UIKit

/// What a creator's picture does in the game.
enum CreateContentRole: String, CaseIterable, Identifiable {
    case hero, friend, goodie, hazard, place, scenery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hero: "Hero"
        case .friend: "Friend"
        case .goodie: "Collect"
        case .hazard: "Avoid"
        case .place: "Place"
        case .scenery: "Looks on"
        }
    }

    var detail: String {
        switch self {
        case .hero: "The one you play as"
        case .friend: "Someone to meet on the way"
        case .goodie: "Something to collect"
        case .hazard: "Something that gets in the way"
        case .place: "The game happens here"
        case .scenery: "Stands in the scene"
        }
    }

    var icon: String {
        switch self {
        case .hero: "person.fill"
        case .friend: "hand.wave.fill"
        case .goodie: "basket.fill"
        case .hazard: "exclamationmark.triangle.fill"
        case .place: "mountain.2.fill"
        case .scenery: "eyes"
        }
    }
}

/// The game's mood, which picks its music.
enum CreateContentMood: String, CaseIterable, Identifiable {
    case adventurous, calm, spooky, playful

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// One picture on the Create screen: the prepared still, and what the
/// creator says it is.
struct CreatePicture: Identifiable {
    let id = UUID()
    /// The upright, bounded still of the picked photo, or a video's frame.
    var data: Data
    /// The same in more pixels, for a place, which fills the screen.
    var placeData: Data?
    var preview: UIImage
    var isVideo = false
    var cutout: SubjectCutout?
    var usesCutout = true
    /// Who or what it is ("my cat Mochi").
    var caption = ""
    /// The role the creator chose. Left open, the recommendation decides.
    var role: CreateContentRole?
    /// Found in a photo that shows something else first.
    var isPart = false
    var signals = CreateAssetSignals()

    /// What the game calls it: the creator's name for it, else a plain one
    /// for what it shows. The page shows it before it is sent.
    func name(as role: CreateContentRole?) -> String? {
        let own = CreateContentPolicy.cleaned(caption)
        return own.isEmpty ? plainName(as: role) : own
    }

    /// What it shows, said plainly. Whoever is in a drawing is somebody, not
    /// "the drawing", but a drawing can be collected.
    func plainName(as role: CreateContentRole?) -> String? {
        if role == .place { return signals.placeName }
        guard let plain = signals.likelyName else { return nil }
        return role != .goodie && CreateWords.drawn.contains(plain) ? nil : plain
    }

    /// The subject alone, when the creator keeps it that way. A place is
    /// always the whole picture.
    func shownCutout(as role: CreateContentRole?) -> SubjectCutout? {
        usesCutout && role != .place ? cutout : nil
    }

    /// What is uploaded, and nothing else of the photo or video is. A place is
    /// sent in all its pixels, unless there are too many places.
    func upload(as role: CreateContentRole?, keepsCutouts: Bool,
                largePlaces: Bool = true) -> BackendAPI.ContentAsset.Image {
        if let cutout = shownCutout(as: role) {
            if keepsCutouts, let png = cutout.png { return .init(cutout: png) }
            if let jpeg = cutout.jpeg { return .init(jpeg: jpeg) }
        }
        return .init(jpeg: role == .place && largePlaces ? placeData ?? data : data)
    }

    func shownImage(as role: CreateContentRole?) -> UIImage {
        guard let cutout = shownCutout(as: role) else { return preview }
        return cutout.tile ?? cutout.image
    }

    /// Whether it is shown as a shape of its own, with nothing around it.
    func isShownCutOut(as role: CreateContentRole?) -> Bool {
        shownCutout(as: role).map { $0.tile == nil } ?? false
    }
}

extension CreatePicture {
    init?(_ source: PreparedSource, isVideo: Bool) {
        self.init(data: source.jpeg, placeData: source.placeJPEG, preview: UIImage(cgImage: source.preview), isVideo: isVideo,
                  cutout: source.cutout.map {
                      SubjectCutout(image: UIImage(cgImage: $0), subjectFraction: source.cutoutFraction,
                                    tile: source.tile.map { UIImage(cgImage: $0) })
                  },
                  signals: source.signals)
    }

    /// Everything in one photo or video: the photo itself with its main
    /// subject, then each of the other things as a picture of its own.
    static func all(in source: PreparedSource, isVideo: Bool) -> [CreatePicture] {
        guard let photo = CreatePicture(source, isVideo: isVideo) else { return [] }
        return [photo] + source.parts.map { part in
            CreatePicture(
                data: part.jpeg, preview: UIImage(cgImage: part.preview), isVideo: isVideo,
                cutout: SubjectCutout(image: UIImage(cgImage: part.cutout), subjectFraction: part.fraction,
                                      tile: part.tile.map { UIImage(cgImage: $0) }),
                isPart: true, signals: part.signals)
        }
    }
}

struct CreateNote: Identifiable, Equatable {
    let id = UUID()
    var text = ""
}

struct CreateStoryBeat: Identifiable, Equatable {
    let id = UUID()
    var text = ""
}

/// Everything a creator can write about their game besides the idea line.
struct CreateStoryDraft: Equatable {
    /// Only asked for (and sent) when no picture is in the game.
    var heroName = ""
    var notes: [CreateNote] = []
    var beats: [CreateStoryBeat] = []
    var title = ""
    var mood: CreateContentMood?
}

/// When Create sends the creator's own pieces as a content kit, and what a
/// kit may hold besides pictures (`TemplateCatalog.Limits` has those). The
/// limits match the backend's POST /v1/games `content`
/// (docs/CONTENT_TO_GAME.md in html5-game-generator).
enum CreateContentPolicy {
    /// The backend takes two more pieces than pictures, so a creator can
    /// never build a kit that is refused for its size.
    static let maxNotes = 2
    static let maxBeats = 6
    static let maxCaption = 80
    static let maxHeroName = 40
    static let maxNote = 280
    static let maxBeat = 120
    static let maxTitle = 60

    /// Clamp typed or pasted text. The backend counts Unicode scalars, so
    /// an emoji made of several counts as several.
    static func bounded(_ text: String, max: Int) -> String {
        guard text.unicodeScalars.count > max else { return text }
        var out = ""
        var used = 0
        for character in text {
            used += character.unicodeScalars.count
            if used > max { break }
            out.append(character)
        }
        return out
    }

    /// One line, without surrounding space: how every field is sent.
    static func cleaned(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Whether the creator wrote anything besides the game's name, which
    /// any game can have.
    static func hasStory(_ draft: CreateStoryDraft, hasPictures: Bool) -> Bool {
        (!hasPictures && !cleaned(draft.heroName).isEmpty) ||
            draft.notes.contains { !cleaned($0.text).isEmpty } ||
            draft.beats.contains { !cleaned($0.text).isEmpty } ||
            draft.mood != nil
    }

    /// Pictures and a story go as a kit, so none of it is lost. An idea or
    /// a few picks need none.
    static func usesKit(pictures: [CreatePicture], draft: CreateStoryDraft) -> Bool {
        !pictures.isEmpty || hasStory(draft, hasPictures: false)
    }

    /// The request's kit, with every picture in the role Create showed it
    /// in. Blank notes and beats are left out; everything else is sent as
    /// written, in order. `hero` is who plays when no picture is there and
    /// the creator named nobody.
    /// What a game calls a picture that nobody has named, in the words the page
    /// uses: something to collect is a treasure. A hero is left unnamed.
    private static func stand(inFor role: CreateContentRole?) -> String? {
        switch role {
        case .goodie: "treasure"
        case .hazard: "trouble"
        default: nil
        }
    }

    /// Whether places go in all their pixels. The backend takes sixteen
    /// megabytes, a picture grows by a third on its way, and ten have to fit.
    static func sendsLargePlaces(pictures: [CreatePicture], roles: [UUID: CreateContentRole]) -> Bool {
        pictures.filter { (roles[$0.id] ?? $0.role) == .place }
            .reduce(0) { $0 + ($1.placeData ?? $1.data).count } <= maxPlaceBytes
    }

    static let maxPlaceBytes = 6_000_000

    static func kit(pictures: [CreatePicture], roles: [UUID: CreateContentRole], draft: CreateStoryDraft,
                    hero: String, keepsCutouts: Bool, drawsFigures: Bool = false) -> BackendAPI.ContentKit {
        let largePlaces = sendsLargePlaces(pictures: pictures, roles: roles)
        var assets = pictures.map { picture in
            let role = roles[picture.id] ?? picture.role
            var sent = picture
            if role != .place, let whole = CreateStandIn.cutout(for: picture, among: pictures) {
                sent.cutout = whole
                sent.signals.figure = nil
            }
            return BackendAPI.ContentAsset(
                image: sent.upload(as: role, keepsCutouts: keepsCutouts, largePlaces: largePlaces),
                caption: (picture.name(as: role) ?? stand(inFor: role)).map { bounded($0, max: maxCaption) },
                role: role?.rawValue,
                figure: drawsFigures && sent.shownCutout(as: role) != nil ? sent.signals.figure?.rawValue : nil)
        }
        if pictures.isEmpty {
            let named = bounded(cleaned(draft.heroName), max: maxHeroName)
            assets.append(BackendAPI.ContentAsset(text: named.isEmpty ? hero : named, role: CreateContentRole.hero.rawValue))
        }
        for note in draft.notes.prefix(maxNotes) {
            let text = bounded(cleaned(note.text), max: maxNote)
            if !text.isEmpty { assets.append(BackendAPI.ContentAsset(text: text)) }
        }
        let story = draft.beats.prefix(maxBeats)
            .map { bounded(cleaned($0.text), max: maxBeat) }
            .filter { !$0.isEmpty }
        let title = bounded(cleaned(draft.title), max: maxTitle)
        return BackendAPI.ContentKit(
            assets: assets,
            story: story.isEmpty ? nil : story,
            title: title.isEmpty ? nil : title,
            mood: draft.mood?.rawValue)
    }

    /// The story section's label: what is in it, so it reads right closed.
    static func storySummary(_ draft: CreateStoryDraft, hasPictures: Bool) -> String {
        guard hasStory(draft, hasPictures: hasPictures) else { return "Add your own" }
        let notes = draft.notes.filter { !cleaned($0.text).isEmpty }.count
        let beats = draft.beats.filter { !cleaned($0.text).isEmpty }.count
        var parts: [String] = []
        if beats > 0 { parts.append(beats == 1 ? "1 story beat" : "\(beats) story beats") }
        if notes > 0 { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
        return parts.isEmpty ? "Added" : parts.joined(separator: ", ")
    }
}

/// Why the backend refused a kit, from its fixed error codes. Its own
/// message text is never shown.
enum ContentKitRejection: Error, Equatable {
    case contentRefused, pictureRefused, tooLarge, titleRefused

    private struct Reply: Decodable { var error: String }

    static func from(status: Int, body: Data) -> ContentKitRejection? {
        if status == 413 { return .tooLarge }
        guard status == 400,
              let reply = try? JSONDecoder().decode(Reply.self, from: body) else { return nil }
        switch reply.error {
        case "invalid_content": return .contentRefused
        case "invalid_image": return .pictureRefused
        case "invalid_title": return .titleRefused
        default: return nil
        }
    }

    var message: String {
        switch self {
        case .contentRefused:
            "Some of your words can't be used in a game. Change them and try again."
        case .pictureRefused:
            "One of your pictures couldn't be read. Remove it or choose another."
        case .tooLarge:
            "Your pictures are too large to send together. Remove one and try again."
        case .titleRefused:
            "That name can't be used for a game. Change it and try again."
        }
    }
}
