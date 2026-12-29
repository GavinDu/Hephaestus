import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// Create from the creator's own pictures, notes and story: when a kit is
/// sent and what is in it.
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

    @Test func picturesAndAStoryGoAsAKitSoNothingIsDropped() throws {
        #expect(CreateContentPolicy.usesKit(pictures: [try picture()], draft: CreateStoryDraft()))
        for draft in [CreateStoryDraft(heroName: "Mochi"), CreateStoryDraft(notes: [CreateNote(text: "a note")]),
                      CreateStoryDraft(beats: [CreateStoryBeat(text: "a beat")]), CreateStoryDraft(mood: .calm)] {
            #expect(CreateContentPolicy.usesKit(pictures: [], draft: draft))
        }
        // A few picks, an idea or a name need none, and neither do blank
        // rows a creator opened and left.
        let blank = CreateStoryDraft(notes: [CreateNote(text: "  ")], beats: [CreateStoryBeat(text: "\n")], title: "A title")
        #expect(!CreateContentPolicy.usesKit(pictures: [], draft: blank))
    }

    // MARK: The request

    @Test func kitSendsEverythingTheCreatorGaveInOrder() throws {
        let draft = CreateStoryDraft(
            heroName: "ignored, a picture can be the hero",
            notes: [CreateNote(text: " Mochi loves fish. "), CreateNote(text: " ")],
            beats: [CreateStoryBeat(text: "Mochi wakes up hungry."), CreateStoryBeat(text: ""),
                    CreateStoryBeat(text: "Breakfast\nat last.")],
            title: "Mochi's Breakfast", mood: .playful)
        let pictures = [try picture(caption: "my cat Mochi"), try picture()]
        let kit = CreateContentPolicy.kit(pictures: pictures, roles: [pictures[0].id: .hero, pictures[1].id: .place],
                                          draft: draft, hero: "nobody", keepsCutouts: true)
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
        // Left open: the generator names it.
        #expect(assets[1]["caption"] == nil && assets[1]["text"] == nil)
        #expect(assets[1]["role"] as? String == "place")
        // A note is never a picture too.
        #expect(assets[2]["text"] as? String == "Mochi loves fish.")
        #expect(assets[2]["image"] == nil)
    }

    @Test func aHeroNamedInWordsIsSentAsTheHero() throws {
        var draft = CreateStoryDraft(heroName: "Mochi the cat", beats: [CreateStoryBeat(text: "Hello.")])
        let content = try json(CreateContentPolicy.kit(pictures: [], roles: [:], draft: draft, hero: "cat", keepsCutouts: true))
        let assets = try #require(content["assets"] as? [[String: Any]])
        #expect(assets.count == 1)
        #expect(assets[0]["text"] as? String == "Mochi the cat")
        #expect(assets[0]["role"] as? String == "hero")
        #expect(content["title"] == nil && content["mood"] == nil)
        // Naming nobody means whoever the page showed.
        draft.heroName = " "
        let unnamed = CreateContentPolicy.kit(pictures: [], roles: [:], draft: draft, hero: "cat", keepsCutouts: true)
        #expect(unnamed.assets.first?.text == "cat")
    }

    @Test func theFullestKitStaysWithinTheBackendsLimits() throws {
        let long = String(repeating: "a", count: 400)
        let draft = CreateStoryDraft(
            heroName: long, notes: (0..<5).map { _ in CreateNote(text: long) },
            beats: (0..<9).map { _ in CreateStoryBeat(text: long) }, title: long)
        let limits = try CreateCatalogFixture.catalog().allowed
        let pictures = try (0..<limits.pictures).map { _ in try picture(caption: long) }
        let full = CreateContentPolicy.kit(pictures: pictures, roles: [:], draft: draft, hero: "", keepsCutouts: true)
        #expect(limits.pictures == 10 && full.assets.count == 12)
        #expect(full.assets.filter { $0.image != nil }.count == 10)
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

    @Test func theSubjectIsSentAloneOnlyWhileThatIsKept() throws {
        var subject = try picture()
        subject.cutout = SubjectCutout(image: image(10, 10), subjectFraction: 0.4)
        #expect(subject.upload(as: .hero, keepsCutouts: true).data_url.hasPrefix("data:image/png;base64,"))
        #expect(subject.upload(as: .hero, keepsCutouts: false).data_url.hasPrefix("data:image/jpeg;base64,"))
        let whole = "data:image/jpeg;base64," + subject.data.base64EncodedString()
        #expect(subject.upload(as: .hero, keepsCutouts: false).data_url != whole)
        // A place is always the whole picture.
        #expect(subject.upload(as: .place, keepsCutouts: true).data_url == whole)
        subject.usesCutout = false
        #expect(subject.upload(as: .hero, keepsCutouts: true).data_url == whole)
    }

    @Test func aPlaceIsSentInAllItsPixelsWhileTheyFit() throws {
        var beach = try picture()
        beach.role = .place
        beach.placeData = Data(repeating: 7, count: CreateContentPolicy.maxPlaceBytes / 2)
        let large = "data:image/jpeg;base64," + (beach.placeData ?? Data()).base64EncodedString()
        let usual = "data:image/jpeg;base64," + beach.data.base64EncodedString()
        #expect(beach.upload(as: .place, keepsCutouts: true).data_url == large)
        #expect(beach.upload(as: .goodie, keepsCutouts: true).data_url == usual)
        func sent(_ pictures: [CreatePicture]) -> [String] {
            CreateContentPolicy.kit(pictures: pictures, roles: [:], draft: CreateStoryDraft(), hero: "robot", keepsCutouts: true)
                .assets.compactMap { $0.image?.data_url }
        }
        #expect(sent([beach, beach]) == [large, large])
        #expect(sent([beach, beach, beach]) == [usual, usual, usual])
    }

    // MARK: Refusals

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
        #expect(CreateContentPolicy.storySummary(CreateStoryDraft(), hasPictures: false) == "Add your own")
        let draft = CreateStoryDraft(notes: [CreateNote(text: "a")],
                                     beats: [CreateStoryBeat(text: "b"), CreateStoryBeat(text: "c")])
        #expect(CreateContentPolicy.storySummary(draft, hasPictures: true) == "2 story beats, 1 note")
        #expect(CreateContentPolicy.storySummary(CreateStoryDraft(mood: .calm), hasPictures: true) == "Added")
    }

    #if DEBUG
    @Test func theUITestsSamplePicturesAreRealPictures() {
        let samples = CreateSamplePictures.make()
        #expect(samples.count == 7 && samples.filter(\.isVideo).count == 1)
        #expect(samples.allSatisfy { UIImage(data: $0.data) != nil })
    }
    #endif
}
