import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// The game Create recommends from photos, videos and an idea, and what
/// happens to it when a creator changes a part.
@MainActor
struct CreateRecommendationTests {
    private typealias Piece = CreateRecommender.Piece

    private func piece(_ labels: String..., caption: String = "", role: CreateContentRole? = nil,
                       subject: Bool = true, people: Bool = false) -> Piece {
        Piece(caption: caption, role: role,
              signals: CreateAssetSignals(labels: labels, hasPeople: people, hasSubject: subject))
    }

    private func recommend(_ pieces: [Piece], idea: String = "", own: TemplateSelection = TemplateSelection(),
                           leanings: [TemplateCatalog.Leaning]? = nil) throws -> CreateRecommendation {
        CreateRecommender.recommend(pieces: pieces, idea: idea, own: own,
                                    catalog: try CreateCatalogFixture.catalog(leanings: leanings))
    }

    private func picture(_ labels: [String], caption: String = "") throws -> CreatePicture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        var picture = CreatePicture(data: try #require(image.jpegData(compressionQuality: 0.8)), preview: image)
        picture.caption = caption
        picture.signals = CreateAssetSignals(labels: labels, hasSubject: true)
        return picture
    }

    // MARK: What is recommended

    @Test func nothingAddedIsStillAWholeGame() throws {
        let game = try recommend([])
        #expect(game.selection == TemplateSelection())
        #expect(!game.reason.isEmpty)
    }

    @Test func onePictureIsTheHero() throws {
        let cat = piece("cat", "animal")
        let game = try recommend([cat])
        #expect(game.roles == [cat.id: .hero])
        #expect(game.reason == "Your picture is the hero.")
    }

    @Test func aDayOutBecomesAnAdventureWithEveryoneInIt() throws {
        let ball = piece("ball", "toy"), cat = piece("cat"), dog = piece("dog"), crab = piece("crab")
        let beach = piece("beach", "outdoor", "sky", subject: false)
        let game = try recommend([ball, cat, dog, crab, beach])
        #expect(game.selection.playID == "quest")
        #expect(game.selection.packID == "ocean")
        #expect(game.roles == [cat.id: .hero, dog.id: .friend, ball.id: .goodie, crab.id: .hazard, beach.id: .place])
        #expect(game.reason == "Your photo of a place is the background.")
    }

    @Test func aWorldSaysWhatItComesFrom() throws {
        let game = try recommend([piece("cat"), piece("crab")])
        #expect(game.reason == "One of your pictures shows a crab, so the world is Ocean.")
    }

    @Test func aPersonIsNeverInTheWayOrCollected() throws {
        let kid = piece("child", "people", people: true), dad = piece("adult", people: true)
        let hat = piece("hat", caption: "a crab hat")
        for play in ["dodge", "catch", "survive", "pop", "whack", "quest", "wander"] {
            var own = TemplateSelection()
            own.pickPlay(play, in: try CreateCatalogFixture.catalog())
            let roles = try recommend([kid, dad, hat], own: own).roles
            #expect(roles[kid.id] == .hero)
            #expect(roles[dad.id] == .friend || roles[dad.id] == .scenery, "\(play)")
            #expect(roles.count == 3)
        }
        // A child in the picture means a gentler game.
        #expect(try recommend([kid]).selection.isAnswered("level"))
        var catching = TemplateSelection()
        catching.pickPlay("dodge", in: try CreateCatalogFixture.catalog())
        #expect(try !recommend([dad], own: catching).selection.isAnswered("level"))
    }

    @Test func aDrawingOrAPortraitIsNotAPlace() {
        #expect(CreateAssetSignals(labels: ["outdoor", "sky"]).isPlace)
        #expect(!CreateAssetSignals(labels: ["outdoor", "sky"], hasSubject: true).isPlace)
        #expect(!CreateAssetSignals(labels: ["outdoor", "sky"], hasPeople: true).isPlace)
        #expect(!CreateAssetSignals(labels: ["illustrations", "house"]).isPlace)
        // Nothing read, as on a simulator, claims nothing.
        #expect(!CreateAssetSignals().isPlace)
    }

    @Test func anIdeaNamesTheCastOfAnAdventure() throws {
        let catalog = try CreateCatalogFixture.catalog()
        let game = try recommend([], idea: "A cat who catches fish and dodges crabs")
        // Words about another way to play leave the way to play alone.
        #expect(game.selection.readyMadePlay(in: catalog)?.id == "quest")
        #expect(try recommend([], idea: "a calm walk").selection.playID == "wander")
        #expect(game.selection.packID == "ocean")
        func picked(_ id: String) throws -> [String] {
            game.selection.picked(try #require(catalog.question(id)), play: catalog.play("quest"), in: catalog)
        }
        #expect(try picked("hero") == ["more/cat"])
        #expect(try picked("catch") == ["more/fish"])
        #expect(try picked("dodge") == ["more/crab"])
    }

    @Test func everyPictureOfAFullKitHasAPartInEveryWayToPlay() throws {
        let catalog = try CreateCatalogFixture.catalog()
        let pieces = (0..<10).map { _ in piece("toy") }
        for play in catalog.plays {
            var own = TemplateSelection()
            own.pickPlay(play.id, in: catalog)
            let roles = try recommend(pieces, own: own).roles
            #expect(roles.count == 10)
            for role in CreateContentRole.allCases {
                #expect(roles.values.filter { $0 == role }.count <= CreateRecommender.most(role, in: catalog))
            }
            #expect(!roles.values.contains(.goodie) || catalog.asks("catch", for: play))
        }
    }

    // MARK: Leanings

    @Test func aLeaningDecidesOnlyWhatIsLeftOpen() throws {
        let leanings = [
            TemplateCatalog.Leaning(question: "play", answer: "wander", weight: 0.9, because: "Popular this week"),
            TemplateCatalog.Leaning(question: "play", answer: "pop", weight: 1, because: "Popular this month"),
            TemplateCatalog.Leaning(question: "pack", answer: "garden", weight: 1),
            TemplateCatalog.Leaning(question: "level", answer: "tricky", weight: 0.2),
            TemplateCatalog.Leaning(question: "play", answer: "nothing we know", weight: 1),
        ]
        let open = try recommend([piece("toy")], leanings: leanings)
        #expect(open.selection.playID == "wander" && open.selection.packID == "garden")
        #expect(open.selection.isAnswered("level"))
        #expect(open.reason == "Popular this week.")
        // The creator's own pictures and words come first.
        let beach = piece("beach", "sky", subject: false)
        #expect(try recommend([beach], leanings: leanings).selection.packID == "ocean")
        #expect(try recommend([], idea: "an adventure", leanings: leanings).selection.playID == "quest")
    }

    // MARK: Changing it

    @Test func whatACreatorChangesStaysAndTheRestFollows() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        draft.pictures = [try picture(["cat"]), try picture(["dog"]), try picture(["ball"])]
        #expect(!draft.isChanged)
        draft.pick("snow", of: "pack", in: catalog)
        #expect(!draft.isChanged, "A world this backend doesn't have changes nothing.")
        draft.pick("space", of: "pack", in: catalog)
        draft.pictures.append(try picture(["beach"]))
        #expect(draft.recommendation(in: catalog).selection.packID == "space")
        #expect(draft.isChanged("pack") && !draft.isChanged("play"))

        draft.useRecommendation()
        #expect(!draft.isChanged)
        #expect(draft.recommendation(in: catalog).selection.packID == "ocean")
    }

    @Test func anotherHeroTakesThePartAndTheFirstFindsAnother() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        draft.pictures = [try picture(["cat"]), try picture(["dog"]), try picture(["ball"])]
        let ids = draft.pictures.map(\.id)
        draft.toggle(ids[1], for: "hero", in: catalog)
        var roles = draft.recommendation(in: catalog).roles
        #expect(roles[ids[1]] == .hero && roles[ids[0]] != .hero && roles.count == 3)
        // Tapping the hero again leaves it: a game needs one.
        draft.toggle(ids[1], for: "hero", in: catalog)
        #expect(draft.recommendation(in: catalog).roles[ids[1]] == .hero)

        // A ready-made hero lets every picture play another part.
        draft.pick("more/robot", of: "hero", in: catalog)
        roles = draft.recommendation(in: catalog).roles
        #expect(!roles.values.contains(.hero) && roles.count == 3)
        let request = try #require(draft.request(in: catalog))
        #expect(request.template?.hero == "more/robot")
        #expect(request.content?.assets.count == 3)
        #expect(request.content?.assets.allSatisfy { $0.role != nil && $0.role != "hero" } == true)

        // And a picture takes it back.
        draft.toggle(ids[2], for: "hero", in: catalog)
        #expect(draft.recommendation(in: catalog).roles[ids[2]] == .hero)
        #expect(draft.request(in: catalog)?.template?.hero == nil)
    }

    @Test func aFullPartMakesRoomForTheNewestPick() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        draft.pictures = try (0..<5).map { _ in try picture(["toy"]) }
        let ids = draft.pictures.map(\.id)
        for id in ids.dropFirst() { draft.setRole(.hazard, for: id, in: catalog) }
        let roles = draft.recommendation(in: catalog).roles
        #expect(ids.dropFirst(2).allSatisfy { roles[$0] == .hazard } && roles[ids[1]] == .scenery)
        draft.toggle(ids[3], for: "dodge", in: catalog)
        #expect(draft.recommendation(in: catalog).roles[ids[3]] == .scenery)
    }

    @Test func friendsAndPlacesOfAnAdventureAreSent() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        draft.pick("quest", of: "play", in: catalog)
        for friend in ["more/cat", "more/robot"] { draft.pick(friend, of: "meet", in: catalog) }
        for place in ["reef", "moon", "castle"] { draft.pick(place, of: "trail", in: catalog) }
        draft.pick("moon", of: "trail", in: catalog)
        let template = try #require(draft.request(in: catalog)?.template)
        #expect(template.meet == ["more/cat", "more/robot"])
        #expect(template.trail == ["reef", "castle"])
        // The last one can go too: nobody has to be met.
        for friend in ["more/cat", "more/robot"] { draft.pick(friend, of: "meet", in: catalog) }
        #expect(draft.request(in: catalog)?.template?.meet == nil)
    }

    // MARK: What the page shows and sends

    @Test func thePageShowsWhatTheRequestSays() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        draft.pictures = [try picture(["cat"], caption: "Mochi")]
        draft.story.title = "Mochi's day"
        let game = draft.game(in: catalog)
        #expect(game.members(.hero).map(\.name) == ["Mochi"])
        // One ready-made thing fills each part no picture has.
        #expect(game.members(.goodie).count == 1 && game.members(.hazard).count == 1)
        #expect(game.spoken(title: "T").contains("You are Mochi."))
        let request = try #require(draft.request(in: catalog))
        #expect(request.content?.title == "Mochi's day" && request.template?.title == nil)
        #expect(request.content?.assets.first?.role == "hero")
        // Left unnamed, it goes by what it shows, and the page says so.
        draft.pictures[0].caption = " "
        #expect(draft.game(in: catalog).members(.hero).map(\.name) == ["cat"])
        #expect(draft.game(in: catalog).spoken(title: "T").contains("You are the cat."))
        #expect(draft.request(in: catalog)?.content?.assets.first?.caption == "cat")
    }

    @Test func onlyPlainThingsAreNamedAndNobodyIs() {
        func name(_ labels: [String], subject: Bool = true, people: Bool = false) -> String? {
            CreateAssetSignals(labels: labels, hasPeople: people, hasSubject: subject).plainName
        }
        #expect(name(["mammal", "structure", "dog"]) == "dog")
        #expect(name(["strawberries"]) == "strawberry")
        #expect(name(["structure", "material"]) == nil)
        #expect(name(["dog"], people: true) == nil)
        #expect(name(["child", "ball"]) == nil)
        // A drawing of a cat is a cat, and an apple is more than fruit.
        #expect(name(["illustrations", "cat"]) == "cat" && name(["illustrations"]) == "drawing")
        #expect(name(["fruit", "food", "apple"]) == "apple" && name(["fruit", "food"]) == "fruit")
        #expect(name(["octopus"]) == "octopus" && name(["tableware", "mug", "coffee"]) == "mug")
        #expect(name(["boat", "ocean"], subject: false) == nil)
    }

    /// What Vision says of real photos with something cut out of each.
    @Test func aHouseIsAPlaceAndADogIsNot() {
        func isPlace(_ labels: [String], maybe: [String] = []) -> Bool {
            CreateAssetSignals(labels: labels, maybe: maybe, hasSubject: true).isPlace
        }
        #expect(isPlace(["outdoor", "sky", "blue_sky"], maybe: ["structure", "building", "tower"]))
        #expect(isPlace(["building", "structure"]) && isPlace(["shrub"], maybe: ["structure", "domicile"]))
        #expect(!isPlace(["dog", "canine", "outdoor"]) && !isPlace(["machine", "rocket", "vehicle", "sky"]))
        #expect(!isPlace(["flower", "plant", "dahlia"]) && !isPlace(["structure"]) && !isPlace([]))
    }

    @Test func anIdeaNobodyReadyMadeFitsIsNotShownAsSomethingElse() throws {
        let catalog = try CreateCatalogFixture.catalog()
        var draft = CreateDraft()
        #expect(draft.game(in: catalog).members(.hero).map(\.name) == ["rocket"])
        draft.idea = "a toaster who wants to fly"
        let game = draft.game(in: catalog)
        #expect(game.isFromIdea("hero") && game.members(.hero).isEmpty)
        #expect(game.usualTitle == nil)
        let request = try #require(draft.request(in: catalog))
        #expect(request.content == nil && request.intent == "a toaster who wants to fly" && request.template?.hero == nil)
    }

    @Test func withoutTheQuestionsPicturesAndAnIdeaStillMakeAGame() throws {
        var draft = CreateDraft()
        #expect(!draft.canMake(hasCatalog: false))
        #expect(draft.request(in: nil).map { _ in true } == nil)
        #expect(draft.canMake(hasCatalog: true))
        draft.idea = "  \n"
        #expect(!draft.canMake(hasCatalog: false))
        draft.pictures = [try picture(["cat"])]
        let request = try #require(draft.request(in: nil))
        #expect(request.template == nil && request.style == nil)
        #expect(request.content?.assets.count == 1 && request.content?.assets.first?.role == nil)
    }

    @Test func wordsAreComparedOneByOne() {
        #expect(CreateWords.set(in: "Strawberries, crabs & a night_sky").isSuperset(of: ["strawberry", "crab", "night", "sky"]))
        #expect(CreateWords.has("hot pepper", in: ["hot", "pepper"]))
        #expect(!CreateWords.has("hot pepper", in: ["pepper"]))
        #expect(CreateWords.set(in: "canine").contains("dog"))
        #expect(CreateWords.singular("glass") == "glass")
    }
}
