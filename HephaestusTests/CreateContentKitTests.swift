import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// Create from the creator's own pictures, notes and story: when a kit is
/// sent, what is in it, and what an older backend gets instead.
@MainActor
struct CreateContentKitTests {
    private func image(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func picture(caption: String = "", role: CreateContentRole? = nil,
                         width: CGFloat = 40, height: CGFloat = 30) throws -> CreatePicture {
        let preview = image(width, height)
        var picture = CreatePicture(data: try #require(preview.jpegData(compressionQuality: 0.9)), preview: preview)
        picture.caption = caption
        picture.role = role
        return picture
    }

    private func json(_ value: some Encodable) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: When a kit is sent

    @Test func onePlainPictureOrAnIdeaAloneIsMadeAsBefore() throws {
        let plain = try picture()
        let unnamed = try picture(caption: "  ")
        #expect(!CreateContentPolicy.usesKit(pictures: [], draft: CreateStoryDraft()))
        #expect(!CreateContentPolicy.usesKit(pictures: [plain], draft: CreateStoryDraft()))
        // Blank rows a creator opened and left are not a story.
        let blank = CreateStoryDraft(notes: [CreateNote(text: "  ")], beats: [CreateStoryBeat(text: "\n")])
        #expect(!CreateContentPolicy.usesKit(pictures: [unnamed], draft: blank))
    }

    @Test func anythingMoreGoesAsAKitSoNothingIsDropped() throws {
        let two = [try picture(), try picture()]
        let named = [try picture(caption: "Mochi")]
        let pinned = [try picture(role: .hazard)]
        for pictures in [two, named, pinned] {
            #expect(CreateContentPolicy.usesKit(pictures: pictures, draft: CreateStoryDraft()))
        }
        for draft in [CreateStoryDraft(heroName: "Mochi"), CreateStoryDraft(notes: [CreateNote(text: "a note")]),
                      CreateStoryDraft(beats: [CreateStoryBeat(text: "a beat")]),
                      CreateStoryDraft(title: "A title"), CreateStoryDraft(mood: .calm)] {
            #expect(CreateContentPolicy.usesKit(pictures: [], draft: draft))
        }
    }

    @Test func aStoryWithoutAPictureNeedsItsHeroNamed() {
        let story = CreateStoryDraft(beats: [CreateStoryBeat(text: "A quiet day.")])
        #expect(CreateContentPolicy.problem(hasPictures: false, draft: story) != nil)
        #expect(CreateContentPolicy.problem(hasPictures: true, draft: story) == nil)
        var named = story
        named.heroName = "Mochi"
        #expect(CreateContentPolicy.problem(hasPictures: false, draft: named) == nil)
    }

    // MARK: Roles

    @Test func heroMovesAndTheOtherRolesFillUp() throws {
        var pictures = [try picture(role: .hero), try picture(), try picture(role: .hazard), try picture(role: .hazard)]
        CreateContentPolicy.setRole(.hero, for: pictures[1].id, in: &pictures)
        #expect(pictures.map(\.role) == [nil, .hero, .hazard, .hazard])

        #expect(!CreateContentPolicy.canPick(.hazard, for: pictures[0].id, in: pictures))
        CreateContentPolicy.setRole(.hazard, for: pictures[0].id, in: &pictures)
        #expect(pictures[0].role == nil)
        // A picture keeps the role it already has.
        #expect(CreateContentPolicy.canPick(.hazard, for: pictures[2].id, in: pictures))
        #expect(CreateContentPolicy.canPick(.goodie, for: pictures[0].id, in: pictures))

        CreateContentPolicy.setRole(nil, for: pictures[1].id, in: &pictures)
        #expect(pictures[1].role == nil)
    }

    // MARK: The request

    @Test func kitSendsEverythingTheCreatorGaveInOrder() throws {
        let draft = CreateStoryDraft(
            heroName: "ignored, a picture can be the hero",
            notes: [CreateNote(text: " Mochi loves fish. "), CreateNote(text: " ")],
            beats: [CreateStoryBeat(text: "Mochi wakes up hungry."), CreateStoryBeat(text: ""),
                    CreateStoryBeat(text: "Breakfast\nat last.")],
            title: "Mochi's Breakfast", mood: .playful)
        let pictures = [try picture(caption: "my cat Mochi", role: .hero), try picture()]
        let kit = CreateContentPolicy.kit(pictures: pictures, draft: draft)
        let body = try json(BackendAPI.CreateGameBody(
            ingest_id: nil, elements: [], intent: "a cat", content: kit))
        #expect(body["ingest_id"] == nil)
        #expect((body["elements"] as? [Any])?.isEmpty == true)
        #expect(body["auto_confirm"] as? Bool == true)

        let content = try #require(body["content"] as? [String: Any])
        #expect(content["title"] as? String == "Mochi's Breakfast")
        #expect(content["mood"] as? String == "playful")
        #expect(content["story"] as? [String] == ["Mochi wakes up hungry.", "Breakfast at last."])
        let assets = try #require(content["assets"] as? [[String: Any]])
        #expect(assets.count == 3)
        #expect(assets[0]["caption"] as? String == "my cat Mochi")
        #expect(assets[0]["role"] as? String == "hero")
        let url = try #require((assets[0]["image"] as? [String: Any])?["data_url"] as? String)
        #expect(url.hasPrefix("data:image/jpeg;base64,"))
        // Left open: the generator names it and picks its role.
        #expect(assets[1]["caption"] == nil && assets[1]["role"] == nil && assets[1]["text"] == nil)
        // A note is never a picture too.
        #expect(assets[2]["text"] as? String == "Mochi loves fish.")
        #expect(assets[2]["image"] == nil)
    }

    @Test func aHeroNamedInWordsIsSentAsTheHero() throws {
        let draft = CreateStoryDraft(heroName: "Mochi the cat", beats: [CreateStoryBeat(text: "Hello.")])
        let content = try json(CreateContentPolicy.kit(pictures: [], draft: draft))
        let assets = try #require(content["assets"] as? [[String: Any]])
        #expect(assets.count == 1)
        #expect(assets[0]["text"] as? String == "Mochi the cat")
        #expect(assets[0]["role"] as? String == "hero")
        #expect(content["title"] == nil && content["mood"] == nil)
    }

    @Test func theFullestKitStaysWithinTheBackendsLimits() throws {
        let long = String(repeating: "a", count: 400)
        let draft = CreateStoryDraft(
            heroName: long, notes: (0..<5).map { _ in CreateNote(text: long) },
            beats: (0..<9).map { _ in CreateStoryBeat(text: long) }, title: long)
        let pictures = try (0..<6).map { _ in try picture(caption: long) }
        let full = CreateContentPolicy.kit(pictures: pictures, draft: draft)
        #expect(full.assets.count == 6)
        #expect(full.assets.filter { $0.image != nil }.count == 4)
        #expect(full.assets.allSatisfy { ($0.caption?.count ?? 0) <= 80 && ($0.text?.count ?? 0) <= 280 })
        #expect(full.story?.count == 6)
        #expect(full.story?.allSatisfy { $0.count == 120 } == true)
        #expect(full.title?.count == 60)
    }

    @Test func textIsCountedAsTheBackendCountsIt() {
        // One family emoji is seven Unicode scalars to the backend.
        let family = "👨‍👩‍👧‍👦"
        #expect(CreateContentPolicy.bounded(family + family, max: 7) == family)
        #expect(CreateContentPolicy.bounded("a" + family, max: 7) == "a")
        #expect(CreateContentPolicy.bounded("short", max: 80) == "short")
        #expect(CreateContentPolicy.cleaned("  one \n\n two ") == "one two")
    }

    @Test func bigPicturesAreScaledDownForTheKitAndSmallOnesAreNot() throws {
        let big = try picture(width: 2000, height: 1000)
        let sent = try #require(UIImage(data: CreateSourceImage.kitJPEG(big.data)))
        #expect(sent.size == CGSize(width: 1280, height: 640))
        let small = try picture()
        #expect(CreateSourceImage.kitJPEG(small.data) == small.data)
    }

    @Test func theSubjectCutoutIsSentOnlyWhileItIsKept() throws {
        var subject = try picture()
        let lifted = image(10, 10)
        subject.cutout = SubjectCutout(image: lifted, jpeg: Data([1, 2, 3]), subjectFraction: 0.4)
        #expect(subject.uploadData == Data([1, 2, 3]))
        subject.usesCutout = false
        #expect(subject.uploadData == subject.data)
    }

    // MARK: An older backend, and refusals

    @Test func onlyABackendThatReadsKitsIsOfferedOne() {
        let current = Data(#"{"error":"invalid_content","message":"content needs at least one picture or note"}"#.utf8)
        let older = Data(#"{"error":"need elements, an intent, or a valid ingest_id"}"#.utf8)
        #expect(ContentKitSupport.from(status: 400, body: current) == .supported)
        #expect(ContentKitSupport.from(status: 400, body: older) == .unsupported)
        // Signed out, throttled, failing or not JSON: ask again later.
        for status in [401, 403, 429, 500, 503] {
            #expect(ContentKitSupport.from(status: status, body: older) == .unknown)
        }
        #expect(ContentKitSupport.from(status: 502, body: Data("<html>".utf8)) == .unknown)
    }

    @Test func theSupportCheckCarriesNothingOfTheCreators() throws {
        let body = try json(BackendAPI.ContentKitProbeBody())
        #expect(Array(body.keys) == ["content"])
        let content = try #require(body["content"] as? [String: Any])
        #expect((content["assets"] as? [Any])?.isEmpty == true)
        #expect(content.count == 1)
    }

    @Test func refusalsAreExplainedWithoutTheServersWords() {
        let secret = Data(#"{"error":"invalid_content","message":"SECRET-DO-NOT-SHOW"}"#.utf8)
        #expect(ContentKitRejection.from(status: 400, body: secret) == .contentRefused)
        #expect(ContentKitRejection.from(status: 400, body: Data(#"{"error":"invalid_image"}"#.utf8)) == .pictureRefused)
        #expect(ContentKitRejection.from(status: 400, body: Data(#"{"error":"invalid_title"}"#.utf8)) == .titleRefused)
        #expect(ContentKitRejection.from(status: 413, body: Data()) == .tooLarge)
        #expect(ContentKitRejection.from(status: 400, body: Data(#"{"error":"other"}"#.utf8)) == nil)
        #expect(ContentKitRejection.from(status: 500, body: secret) == nil)
        for rejection in [ContentKitRejection.contentRefused, .pictureRefused, .tooLarge] {
            #expect(!rejection.message.isEmpty && !rejection.message.contains("SECRET"))
        }
    }

    @Test func theClosedStorySectionSaysWhatIsInIt() {
        #expect(CreateContentPolicy.storySummary(CreateStoryDraft(), hasPictures: false) == "Your story (optional)")
        let draft = CreateStoryDraft(notes: [CreateNote(text: "a")],
                                     beats: [CreateStoryBeat(text: "b"), CreateStoryBeat(text: "c")])
        #expect(CreateContentPolicy.storySummary(draft, hasPictures: true) == "Your story: 2 story beats, 1 note")
        #expect(CreateContentPolicy.storySummary(CreateStoryDraft(title: "T"), hasPictures: true) == "Your story")
    }

    #if DEBUG
    @Test func theUITestsSamplePicturesAreRealPictures() {
        let samples = CreateSamplePictures.make()
        #expect(samples.count == 2)
        #expect(samples.allSatisfy { UIImage(data: $0.uploadData) != nil })
    }
    #endif
}
