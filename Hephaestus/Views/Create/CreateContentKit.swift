import Foundation
import UIKit

/// What a creator's picture does in the game. Leaving it unset lets the
/// generator decide; a chosen role is always kept.
enum CreateContentRole: String, CaseIterable, Identifiable {
    case hero, goodie, hazard, scenery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hero: "Hero"
        case .goodie: "Something to catch"
        case .hazard: "Something to dodge"
        case .scenery: "Scenery"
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
    var preview: UIImage
    /// How the still was made ("Using the sharpest frame from your video.").
    var sourceNote: String?
    var cutout: SubjectCutout?
    var usesCutout = true
    /// Who or what it is ("my cat Mochi").
    var caption = ""
    var role: CreateContentRole?

    /// The still that is uploaded: the lifted subject when the creator
    /// keeps it, otherwise the whole picture.
    var uploadData: Data {
        if usesCutout, let cutout { return cutout.jpeg }
        return data
    }

    var uploadPreview: UIImage {
        if usesCutout, let cutout { return cutout.image }
        return preview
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
    /// Only asked for (and sent) when no picture can be the hero.
    var heroName = ""
    var notes: [CreateNote] = []
    var beats: [CreateStoryBeat] = []
    var title = ""
    var mood: CreateContentMood?
}

/// When Create sends the creator's own pieces as a content kit, and what a
/// kit may hold. The limits match the backend's POST /v1/games `content`
/// (docs/CONTENT_TO_GAME.md in html5-game-generator).
enum CreateContentPolicy {
    static let maxPictures = 4
    /// Four pictures and two notes fill the backend's six pieces, so a
    /// creator can never build a kit that is refused for its size.
    static let maxNotes = 2
    static let maxBeats = 6
    static let maxCaption = 80
    static let maxHeroName = 40
    static let maxNote = 280
    static let maxBeat = 120
    static let maxTitle = 60
    static let maxGoodies = 3
    static let maxHazards = 2

    static let heroNeededMessage = "Say who your hero is, or add a picture, to use your story."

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

    static func hasStory(_ draft: CreateStoryDraft, hasPictures: Bool) -> Bool {
        (!hasPictures && !cleaned(draft.heroName).isEmpty) ||
            draft.notes.contains { !cleaned($0.text).isEmpty } ||
            draft.beats.contains { !cleaned($0.text).isEmpty } ||
            !cleaned(draft.title).isEmpty || draft.mood != nil
    }

    /// One plain picture, or an idea alone, is made the way it always was.
    /// Anything more (a second picture, a name or role for a picture, or
    /// any of the story) goes as a kit, so none of it is lost.
    static func usesKit(pictures: [CreatePicture], draft: CreateStoryDraft) -> Bool {
        pictures.count > 1 ||
            pictures.contains { $0.role != nil || !cleaned($0.caption).isEmpty } ||
            hasStory(draft, hasPictures: !pictures.isEmpty)
    }

    /// What is still missing before a kit can be sent, in plain words.
    static func problem(hasPictures: Bool, draft: CreateStoryDraft) -> String? {
        !hasPictures && cleaned(draft.heroName).isEmpty ? heroNeededMessage : nil
    }

    /// A game has one hero, up to three things to catch and two to dodge.
    /// Hero can always be picked: it moves from the picture that had it.
    static func canPick(_ role: CreateContentRole, for id: UUID, in pictures: [CreatePicture]) -> Bool {
        let others = pictures.filter { $0.id != id && $0.role == role }.count
        switch role {
        case .hero, .scenery: return true
        case .goodie: return others < maxGoodies
        case .hazard: return others < maxHazards
        }
    }

    static func setRole(_ role: CreateContentRole?, for id: UUID, in pictures: inout [CreatePicture]) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        if let role, !canPick(role, for: id, in: pictures) { return }
        if role == .hero {
            for other in pictures.indices where pictures[other].role == .hero {
                pictures[other].role = nil
            }
        }
        pictures[index].role = role
    }

    /// The request's kit. Blank notes and beats are left out; everything
    /// else is sent as written, in order.
    static func kit(pictures: [CreatePicture], draft: CreateStoryDraft) -> BackendAPI.ContentKit {
        var assets: [BackendAPI.ContentAsset] = []
        for picture in pictures.prefix(maxPictures) {
            let caption = bounded(cleaned(picture.caption), max: maxCaption)
            assets.append(BackendAPI.ContentAsset(
                image: BackendAPI.ContentAsset.Image(
                    jpeg: CreateSourceImage.kitJPEG(picture.uploadData)),
                caption: caption.isEmpty ? nil : caption,
                role: picture.role?.rawValue))
        }
        let hero = bounded(cleaned(draft.heroName), max: maxHeroName)
        if pictures.isEmpty, !hero.isEmpty {
            assets.append(BackendAPI.ContentAsset(text: hero, role: CreateContentRole.hero.rawValue))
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
        guard hasStory(draft, hasPictures: hasPictures) else { return "Your story (optional)" }
        let notes = draft.notes.filter { !cleaned($0.text).isEmpty }.count
        let beats = draft.beats.filter { !cleaned($0.text).isEmpty }.count
        var parts: [String] = []
        if beats > 0 { parts.append(beats == 1 ? "1 story beat" : "\(beats) story beats") }
        if notes > 0 { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
        return parts.isEmpty ? "Your story" : "Your story: " + parts.joined(separator: ", ")
    }
}

/// Whether the backend can make a game from a content kit. An older one
/// ignores the field, which would silently drop the creator's pictures and
/// story, so Create offers them only once the backend has shown it reads it.
enum ContentKitSupport: Equatable {
    case unknown, supported, unsupported

    /// Reads the reply to an empty kit. It can never make a game: a backend
    /// that reads kits refuses it as `invalid_content`, and an older one
    /// refuses a request with nothing to make a game from.
    static func from(status: Int, body: Data) -> ContentKitSupport {
        if ContentKitRejection.from(status: status, body: body) == .contentRefused { return .supported }
        // Signed out, throttled or broken says nothing about kits.
        return status == 400 ? .unsupported : .unknown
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

extension CreateSourceImage {
    /// The longest side of a picture sent in a kit. Up to four travel in
    /// one request, and the generator scales them down on arrival anyway.
    static let kitMaxEdge: CGFloat = 1280

    static func kitJPEG(_ data: Data) -> Data {
        guard let image = UIImage(data: data),
              max(image.size.width * image.scale, image.size.height * image.scale) > kitMaxEdge,
              let small = upright(image, maxEdge: kitMaxEdge),
              let jpeg = UIImage(cgImage: small).jpegData(compressionQuality: 0.85)
        else { return data }
        return jpeg
    }
}
