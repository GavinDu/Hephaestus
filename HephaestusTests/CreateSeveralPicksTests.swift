import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// Adventures are what Create recommends, other ways to play wait under
/// Advanced, and a part of the game takes several picks.
@MainActor
struct CreateSeveralPicksTests {
    private func catalog() throws -> TemplateCatalog { try CreateCatalogFixture.forPhotos() }

    /// What the live server said before it took several picks.
    private func older() throws -> TemplateCatalog {
        var catalog = try catalog()
        for i in catalog.plays.indices { catalog.plays[i].advanced = nil }
        for i in catalog.questions.indices { catalog.questions[i].most = nil }
        return catalog
    }

    private func picture(_ label: String, role: CreateContentRole? = nil) -> CreatePicture {
        var picture = CreatePicture(data: Data(), preview: UIImage())
        picture.signals = CreateAssetSignals(labels: [label], hasSubject: true)
        picture.role = role
        return picture
    }

    private func names(_ draft: CreateDraft, _ role: CreateContentRole, in catalog: TemplateCatalog) -> [String] {
        draft.game(in: catalog).members(role).map(\.name)
    }

    // MARK: Advanced

    @Test func adventuresAreRecommendedAndTheRestIsAdvanced() throws {
        for catalog in [try catalog(), try older()] {
            #expect(catalog.mainPlays.map(\.id) == ["quest", "wander"])
            #expect(catalog.advancedPlays.map(\.id) == ["dodge", "catch", "survive", "pop", "whack"])
            #expect(CreateDraft().request(in: catalog)?.template?.play == "quest")
        }
        var plain = try catalog()
        plain.plays.removeAll { ["quest", "wander"].contains($0.id) }
        #expect(plain.mainPlays.count == 5 && plain.advancedPlays.isEmpty)
    }

    @Test func anotherWayToPlayIsKeptOnceItIsPicked() throws {
        let catalog = try catalog()
        var draft = CreateDraft(pictures: [picture("cat")])
        draft.pick("pop", of: "play", in: catalog)
        #expect(draft.suggestions(in: catalog).allSatisfy { $0.game.play?.id == "pop" })
        draft.feelLucky(in: catalog)
        #expect(draft.game(in: catalog).play?.id == "pop")
        draft.useRecommendation()
        #expect(draft.game(in: catalog).play?.id == "quest")
        // The sheet lists adventures first, whatever fits best.
        let ways = draft.game(in: catalog).sorted("play", catalog.plays.map(\.id))
        #expect(ways.fitting.prefix(2).allSatisfy { ["quest", "wander"].contains($0) } && ways.fitting.count == 7)
    }

    // MARK: Several picks

    @Test func eachTapAddsOneUntilThePartIsFull() throws {
        let catalog = try catalog()
        var draft = CreateDraft()
        #expect(names(draft, .goodie, in: catalog) == ["star", "planet"])
        draft.pick("more/gem", of: "catch", in: catalog)
        draft.pick("more/fish", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["star", "planet", "gem", "fish"])
        draft.pick("ocean/shell", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["planet", "gem", "fish", "shell"], "The newest takes the place of the first.")
        for id in ["space/planet", "more/gem", "more/fish", "ocean/shell"] { draft.pick(id, of: "catch", in: catalog) }
        #expect(names(draft, .goodie, in: catalog) == ["shell"], "There is always something to collect.")

        draft.pick("more/crab", of: "dodge", in: catalog)
        draft.pick("garden/cloud", of: "dodge", in: catalog)
        #expect(names(draft, .hazard, in: catalog) == ["asteroid", "crab", "rain cloud"])
        #expect(draft.game(in: catalog).spoken(title: "T").contains("the asteroid and the crab and the rain cloud"))
        let template = try #require(draft.request(in: catalog)?.template)
        #expect(template.catch == ["ocean/shell"] && template.dodge?.ids == ["space/asteroid", "more/crab", "garden/cloud"])
    }

    @Test func oneThingToAvoidIsSentAsBefore() throws {
        func sent(_ dodge: [String]) throws -> Any? {
            let pick = BackendAPI.TemplatePick(play: "quest") { $0 == "dodge" ? dodge : [] }
            let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pick)) as? [String: Any]
            return json?["dodge"]
        }
        #expect(try sent(["more/crab"]) as? String == "more/crab")
        #expect(try sent(["more/crab", "garden/cloud"]) as? [String] == ["more/crab", "garden/cloud"])
        #expect(try sent([]) == nil)
    }

    @Test func picksGoNextToTheirPictures() throws {
        let catalog = try catalog()
        var draft = CreateDraft(pictures: [picture("cat"), picture("ball")])
        #expect(names(draft, .goodie, in: catalog) == ["ball"])
        draft.pick("more/fish", of: "catch", in: catalog)
        draft.pick("more/gem", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball", "fish", "gem"])
        let request = try #require(draft.request(in: catalog))
        #expect(request.content?.assets.last?.role == "goodie" && request.template?.catch == ["more/fish", "more/gem"])
        draft.pick("more/fish", of: "catch", in: catalog)
        draft.pick("more/gem", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball"] && !draft.isChanged("catch"))
    }

    @Test func aPictureJoinsWhatIsThereAlready() throws {
        let catalog = try catalog()
        var draft = CreateDraft(pictures: [picture("cat"), picture("ball", role: .scenery)])
        #expect(names(draft, .goodie, in: catalog) == ["fish", "shell"])
        draft.toggle(draft.pictures[1].id, for: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball", "fish", "shell"])
        draft.toggle(draft.pictures[1].id, for: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["fish", "shell"])
    }

    @Test func picturesAndPicksNeverOverfillAPart() throws {
        let catalog = try catalog()
        var draft = CreateDraft(pictures: [picture("cat")] + (0..<4).map { _ in picture("ball", role: .goodie) })
        let ids = draft.pictures.map(\.id)
        draft.pick("more/fish", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball", "ball", "ball", "fish"])
        #expect(draft.recommendation(in: catalog).roles[ids[1]] == .scenery)
        // Their own picture comes before something ready-made.
        draft.toggle(ids[1], for: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball", "ball", "ball", "ball"])
        #expect(draft.request(in: catalog)?.template?.catch == nil)
        // Pictures nobody gave a part make room for a pick.
        draft.useRecommendation()
        draft.pick("more/fish", of: "catch", in: catalog)
        draft.pick("more/gem", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["ball", "ball", "fish", "gem"])
    }

    @Test func anOlderServerGetsWhatItKnows() throws {
        let catalog = try older()
        var draft = CreateDraft(pictures: [picture("cat"), picture("ball")])
        draft.pick("more/fish", of: "catch", in: catalog)
        #expect(names(draft, .goodie, in: catalog) == ["fish"])
        draft = CreateDraft()
        draft.pick("more/crab", of: "dodge", in: catalog)
        draft.pick("garden/cloud", of: "dodge", in: catalog)
        #expect(draft.request(in: catalog)?.template?.dodge == "garden/cloud")
        for id in ["more/gem", "more/fish"] { draft.pick(id, of: "catch", in: catalog) }
        #expect(draft.request(in: catalog)?.template?.catch == ["more/gem", "more/fish"])
    }

    // MARK: Kinds of adventure

    @Test func aKindOfAdventureIsAskedOnceTheServerHasThem() throws {
        var catalog = try catalog()
        #expect(CreateDraft().request(in: catalog)?.template?.adventure == nil)
        let kinds = """
        {"id": "adventure", "prompt": "What kind of adventure?", "options": [], "default": "treasure", "step": "play",
         "plays": ["quest", "wander"], "max": 1, "choices": [
          {"id": "treasure", "name": "Treasure hunt"}, {"id": "escape", "name": "Escape", "plays": ["quest"]},
          {"id": "rescue", "name": "Rescue"}, {"id": "friends", "name": "Friends on the way"}]}
        """
        catalog.questions.insert(try JSONDecoder().decode(TemplateCatalog.Question.self, from: Data(kinds.utf8)), at: 1)
        #expect(catalog.extras(on: .play, for: catalog.play("quest")).map(\.id) == ["adventure"])
        #expect(catalog.extras(on: .play, for: catalog.play("pop")).isEmpty)

        var draft = CreateDraft(pictures: [picture("cat")])
        let ideas = draft.suggestions(in: catalog).map { $0.game.selection.answers["adventure"]?.first ?? "treasure" }
        #expect(ideas.count == 3 && Set(ideas).count == 3, "\(ideas)")
        draft.pick("escape", of: "adventure", in: catalog)
        #expect(draft.request(in: catalog)?.template?.adventure == "escape")
        #expect(draft.suggestions(in: catalog).allSatisfy { $0.game.selection.answers["adventure"] == ["escape"] })
    }
}
