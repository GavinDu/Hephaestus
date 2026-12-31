import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// Ideas and ready-made answers follow what a creator's photos show, and
/// Feel lucky changes everything but what is theirs.
@MainActor
struct CreateFromPhotosTests {
    private func catalog() throws -> TemplateCatalog { try CreateCatalogFixture.forPhotos() }

    private func picture(_ labels: [String], caption: String = "", subject: Bool = true, people: Bool = false,
                         maybe: [String] = []) -> CreatePicture {
        var picture = CreatePicture(data: Data(), preview: UIImage())
        picture.caption = caption
        picture.signals = CreateAssetSignals(labels: labels, maybe: maybe, hasPeople: people, hasSubject: subject)
        return picture
    }

    private func draft(_ pictures: CreatePicture..., idea: String = "") -> CreateDraft {
        var draft = CreateDraft(pictures: pictures, idea: idea)
        draft.seed = 7
        return draft
    }

    private var cat: CreatePicture { picture(["cat", "animal"]) }
    private var beach: CreatePicture { picture(["beach", "ocean", "sky"], subject: false) }

    // MARK: Reading what is there

    @Test func aPhotoIsAboutWhatIsInFrontOfIt() throws {
        let catalog = try catalog()
        func found(_ picture: CreatePicture) -> [String] {
            CreateFit(pieces: [.init(picture)], idea: "", catalog: catalog).found.map(\.subject.id)
        }
        #expect(found(picture(["animal", "beach", "cat"])) == ["cat", "beach"])
        #expect(found(picture(["animal"])) == ["animal"])
        // "ice_cream" is no ice, and a "polar_bear" is a bear.
        #expect(found(picture(["ice_cream"])) == ["sweets"])
        #expect(found(picture(["structure", "material"])) == [])
        // What is only likely helps when nothing is certain.
        #expect(found(picture(["structure"], maybe: ["cat"])) == ["cat"])
        #expect(found(picture(["automobile"], maybe: ["cat"])) == ["car"])
        // The creator knows best.
        #expect(found(picture(["animal"], caption: "ice cream")).first == "sweets")
    }

    @Test func somebodyInAPhotoIsOnlyEverAPerson() throws {
        let catalog = try catalog()
        let draft = draft(picture(["people", "adult", "clothing", "wheelchair", "church"], people: true))
        let fit = CreateFit(pieces: draft.pictures.map { .init($0) }, idea: "", catalog: catalog)
        #expect(fit.found.map(\.subject.id) == ["person"])
        for suggestion in draft.suggestions(in: catalog) {
            let game = suggestion.game
            let told = [game.recommendation.reason, game.pitch ?? "", game.suggestedTitle ?? ""].joined(separator: " ")
            for word in ["person", "people", "adult", "wheelchair", "church", "{"] { #expect(!told.lowercased().contains(word), "\(told)") }
        }
        // Nothing of it goes along with the picture either.
        #expect(draft.request(in: catalog)?.content?.assets.first?.caption == nil)
    }

    // MARK: Ideas

    @Test func ideasNameWhatIsInThePhoto() throws {
        let catalog = try catalog()
        let draft = draft(cat)
        let ideas = draft.suggestions(in: catalog)
        #expect(ideas.count == 3)
        #expect(ideas.allSatisfy { ["quest", "wander"].contains($0.game.play?.id) }, "Every idea is an adventure.")
        let each = ideas.map { "\($0.game.play?.id ?? "") \($0.game.pack?.id ?? "")" }
        #expect(Set(each).count == 3, "\(each)")
        let first = try #require(ideas.first?.game)
        #expect(first.selection == draft.game(in: catalog).selection, "The first is the recommended one.")
        #expect(first.members(.hero).map(\.name) == ["cat"])
        #expect(first.members(.goodie).map(\.name) == ["fish", "shell"])
        #expect(first.members(.hazard).map(\.name) == ["rain cloud"])
        #expect(first.suggestedTitle == "Cat's Big Adventure")
        #expect(first.pitch == "The cat sets off on an adventure in the garden, finds fish and shells and helps friends on the way.")
        #expect(first.recommendation.reason == "Picked to go with the cat in your photo.")
        var falling = draft
        falling.pick("dodge", of: "play", in: catalog)
        #expect(falling.game(in: catalog).told == ["Fish! Run, cat!", "The basket is almost full!"],
                "Who the hero is says how it begins, and the world the rest.")
    }

    @Test func everyIdeaHasANameOfItsOwn() throws {
        var catalog = try catalog()
        let quest = try #require(catalog.plays.firstIndex { $0.id == "quest" })
        catalog.plays[quest].titles?.append("{Hero} and the Lost {Catch}")
        let names = draft(cat).suggestions(in: catalog).compactMap(\.game.suggestedTitle)
        #expect(Set(names).count == 3, "\(names)")
    }

    @Test func aPlaceIsCalledWhatItIsAndTheStoryHappensThere() throws {
        let catalog = try catalog()
        var draft = draft(picture(["outdoor", "sky", "beach"], subject: false))
        let game = draft.game(in: catalog)
        #expect(game.members(.place).map(\.name) == ["beach"])
        #expect(game.suggestedTitle == "The Way Back to the Beach")
        #expect(draft.request(in: catalog)?.content?.assets.first?.caption == "beach")
        #expect(draft.request(in: catalog)?.template?.placeKind == "beach")
        draft.pick("catch", of: "play", in: catalog)
        #expect(draft.game(in: catalog).told.first == "What a beach! The turtle picks up shells.")
    }

    @Test func theStoryKnowsWhoIsInThePicture() throws {
        let catalog = try catalog()
        var named = draft(picture(["cat"], caption: "Mochi"))
        named.pick("dodge", of: "play", in: catalog)
        #expect(named.game(in: catalog).told.first == "Fish! Run, Mochi!")
        #expect(named.request(in: catalog)?.template?.heroKind == "cat")
        // Whatever somebody holds, a person plays, and nobody is named.
        let player = draft(picture(["ball"], people: true))
        #expect(player.request(in: catalog)?.template?.heroKind == "person")
        #expect(player.request(in: catalog)?.content?.assets.first?.caption == nil)
        let sent = try JSONEncoder().encode(BackendAPI.TemplatePick(play: "dodge", pack: "garden"))
        #expect(!String(decoding: sent, as: UTF8.self).contains("kind"), "What isn't known isn't sent.")
    }

    @Test func aGuessNamesOnlyTheKindOfThing() {
        func name(_ maybe: [String], labels: [String] = [], people: Bool = false) -> String? {
            CreateAssetSignals(labels: labels, maybe: maybe, hasPeople: people, hasSubject: true).likelyName
        }
        #expect(name(["food", "fruit", "pear"]) == "fruit")
        #expect(name(["animal", "arthropods", "insect", "butterfly", "moth"]) == "butterfly")
        #expect(name(["art", "illustrations", "cat"]) == nil, "A drawing may be of anybody.")
        #expect(name(["people", "ball"]) == nil && name(["ball"], people: true) == nil)
        #expect(name(["fruit"], labels: ["material"]) == nil, "Something else was seen for certain.")
    }

    @Test func aPlaceIsNamedByWhatStandsThere() {
        func place(_ labels: [String], maybe: [String] = [], subject: Bool = true) -> String? {
            CreateAssetSignals(labels: labels, maybe: maybe, hasSubject: subject).placeName
        }
        #expect(place(["outdoor", "sky", "blue_sky"], maybe: ["structure", "building", "tower"]) == "tower")
        #expect(place(["shrub"], maybe: ["structure", "domicile", "apartment"]) == "house")
        #expect(place([], maybe: ["outdoor", "water", "river"], subject: false) == "river")
        #expect(place(["dog", "outdoor"], maybe: ["forest"]) == nil)
    }

    @Test func whereSomebodyIsLeansToAWorld() throws {
        let catalog = try catalog()
        let inside = CreateFit(pieces: [CreateRecommender.Piece(picture(["dog"], maybe: ["animal", "beach"]))], idea: "", catalog: catalog)
        #expect(inside.score("pack", "ocean") > 0 && inside.found.first?.subject.id == "dog")
    }

    @Test func aNameTheCreatorGaveIsInEverySentence() throws {
        let catalog = try catalog()
        let game = draft(picture(["cat"], caption: "my cat Mochi")).game(in: catalog)
        #expect(game.suggestedTitle == "Mochi's Big Adventure")
        #expect(game.pitch?.hasPrefix("Mochi sets off") == true)
        #expect(CreateWording.name(in: "Mochi the cat") == "Mochi" && CreateWording.name(in: "my old boat") == "old boat")
    }

    @Test func aPhotoOfAThingCanBeWhatIsCollected() throws {
        let catalog = try catalog()
        let ideas = draft(picture(["ice_cream"])).suggestions(in: catalog)
        #expect(ideas[0].game.members(.hero).map(\.name) == ["ice cream"])
        #expect(ideas.last?.game.members(.goodie).map(\.name) == ["ice cream"], "Their own thing plays first.")
        #expect(ideas.last?.game.members(.hero).map(\.name) == ["bunny"])
    }

    @Test func aPhotoOfAPlaceGetsAHeroWhoLivesThere() throws {
        let catalog = try catalog()
        let game = draft(beach).game(in: catalog)
        #expect(game.pack?.id == "ocean" && game.members(.hero).map(\.name) == ["turtle"])
        #expect(game.pitch?.contains("at the beach") == true)
    }

    @Test func aPetIsNeverCollectedOrEaten() throws {
        let catalog = try catalog()
        var draft = draft(cat, picture(["dog"]), picture(["hedgehog"]))
        for play in catalog.plays {
            draft.pick(play.id, of: "play", in: catalog)
            #expect(!draft.recommendation(in: catalog).roles.values.contains(.goodie), "\(play.id)")
        }
    }

    @Test func nothingAddedOrAnOlderBackendSuggestsNothing() throws {
        #expect(try draft().suggestions(in: catalog()).isEmpty)
        #expect(try draft(cat).suggestions(in: CreateCatalogFixture.catalog()).isEmpty)
        #expect(try draft().game(in: catalog()).selection == TemplateSelection())
    }

    // MARK: Feel lucky

    @Test func everyTapIsAnotherWholeGameThatFits() throws {
        let catalog = try catalog()
        var draft = draft(cat)
        let first = draft.game(in: catalog).selection
        var seen: [TemplateSelection] = []
        for _ in 0..<12 {
            let before = draft.game(in: catalog)
            let hasAnother = draft.feelLucky(in: catalog)
            #expect(hasAnother)
            #expect(draft.isLucky)
            let game = draft.game(in: catalog)
            #expect(game.selection != before.selection && ["quest", "wander"].contains(game.play?.id))
            #expect(game.suggestedTitle != before.suggestedTitle)
            #expect(["garden", "space"].contains(game.pack?.id ?? ""), "A cat is at home in \(game.pack?.id ?? "")")
            #expect(game.suggestedTitle != nil && game.pitch != nil)
            #expect(game.members(.hero).map(\.name) == ["cat"])
            if !seen.contains(game.selection) { seen.append(game.selection) }
        }
        #expect(seen.count >= 4, "\(seen.count) games")
        draft.useRecommendation()
        #expect(!draft.isLucky && !draft.isChanged && draft.game(in: catalog).selection == first)
    }

    @Test func luckNeverTouchesWhatIsTheirs() throws {
        let catalog = try catalog()
        var draft = draft(picture(["cat"], caption: "Mochi"), picture(["ball"], caption: "red ball"), idea: "Mochi loves the sea")
        draft.story.title = "My game"
        draft.story.beats = [CreateStoryBeat(text: "Mochi wakes up.")]
        draft.pick("ocean", of: "pack", in: catalog)
        draft.pick("easy", of: "level", in: catalog)
        draft.setRole(.goodie, for: draft.pictures[1].id, in: catalog)
        for _ in 0..<12 {
            draft.feelLucky(in: catalog)
            let game = draft.game(in: catalog)
            #expect(game.pack?.id == "ocean" && game.selection.answers["level"] == ["easy"])
            #expect(game.members(.hero).map(\.name) == ["Mochi"] && game.members(.goodie).map(\.name) == ["red ball"])
            let request = try #require(draft.request(in: catalog))
            #expect(request.content?.title == "My game" && request.content?.story == ["Mochi wakes up."])
            #expect(request.intent == "Mochi loves the sea" && request.content?.assets.count == 2)
        }
    }

    @Test func luckIsTheSameForTheSameSeedOnly() throws {
        let catalog = try catalog()
        func plays(_ seed: UInt64) -> [TemplateSelection] {
            var draft = draft(picture(["ice_cream"]))
            draft.seed = seed
            return (0..<6).map { _ in
                draft.feelLucky(in: catalog)
                return draft.game(in: catalog).selection
            }
        }
        #expect(plays(1) == plays(1))
        #expect(plays(1) != plays(2))
    }

    // MARK: Every ready-made answer

    @Test func answersThatFitComeFirstAndTheRestStepsBack() throws {
        let catalog = try catalog()
        let game = draft(cat).game(in: catalog)
        let things = game.sorted("catch", catalog.question("catch")?.options ?? [])
        #expect(things.fitting.first == "more/fish" && things.others.contains("space/planet"))
        #expect(game.sorted("pack", catalog.packs.map(\.id)).fitting.first == "garden")
        // Nothing is ever out of reach.
        #expect(Set(things.fitting + things.others) == Set(catalog.question("catch")?.options ?? []))
        // With nothing of theirs, all are as they were.
        let plain = draft().game(in: catalog).sorted("catch", ["space/star", "more/fish"])
        #expect(plain.fitting == ["space/star", "more/fish"] && plain.others.isEmpty)
    }

    @Test func aWayToPlayWithoutRoomForTheirThingsStepsBack() throws {
        let catalog = try catalog()
        let game = draft(cat, picture(["ball"])).game(in: catalog)
        #expect(game.sorted("play", catalog.plays.map(\.id)).others == ["survive"])
    }

    @Test func everyWayToPlaySaysWhatTheirCastDoesInIt() throws {
        let catalog = try catalog()
        let game = draft(picture(["cat"], caption: "Mochi")).game(in: catalog)
        for play in catalog.plays { #expect(game.pitch(playing: play).contains("Mochi"), "\(play.id)") }
        let easy = try #require(catalog.question("level")?.choices?.first)
        #expect(game.summary(of: easy) == "Slow, and Mochi has five lives.")
        #expect(draft().game(in: catalog).summary(of: easy) == easy.summary)
    }

    @Test func whatThePageCallsItIsWhatIsSent() throws {
        let catalog = try catalog()
        var draft = draft(cat)
        #expect(draft.request(in: catalog)?.content?.title == "Cat's Big Adventure")
        #expect(draft.request(in: catalog)?.content?.story == nil, "The world's own words are never passed off as theirs.")
        draft.choose(draft.suggestions(in: catalog)[1])
        let game = draft.game(in: catalog)
        let request = try #require(draft.request(in: catalog))
        #expect(request.content?.title == game.suggestedTitle && request.template?.play == game.play?.id)
        #expect(request.template?.pack == game.pack?.id && request.style == game.style?.id)
    }

    @Test func whatSomebodyPlaysWithIsInTheirGame() throws {
        let catalog = try catalog()
        let game = draft(picture(["people", "soccer", "ball"], people: true)).game(in: catalog)
        #expect(game.members(.goodie).first?.name == "gem", "What goes with a ball, not only with a person.")
        #expect(game.pitch?.contains("ur hero") == true && game.members(.hero).first?.name == "picture 1")
    }

    @Test func theReasonNamesWhatTheGameNames() throws {
        let catalog = try catalog()
        let game = draft(picture(["mammal", "dog", "ball"])).game(in: catalog)
        #expect(game.recommendation.reason.contains("dog") && game.pitch?.contains("dog") == true, "\(game.recommendation.reason)")
        let car = draft(picture(["hat", "automobile"])).game(in: catalog)
        #expect(car.recommendation.reason.contains(car.members(.hero).first?.name ?? "?"), "\(car.recommendation.reason)")
    }

    @Test func aFirstTryAtAnAdventureCanWin() throws {
        let catalog = try catalog()
        var draft = draft(cat)
        draft.pick("quest", of: "play", in: catalog)
        #expect(draft.game(in: catalog).selection.answers["level"] == ["easy"])
        draft.pick("tricky", of: "level", in: catalog)
        #expect(draft.game(in: catalog).selection.answers["level"] == ["tricky"])
    }

    /// A backend without adventures, and a way to play where the hero eats
    /// what it finds.
    private func eating() throws -> TemplateCatalog {
        var catalog = try catalog()
        catalog.plays.removeAll { ["quest", "wander"].contains($0.id) }
        let from = try #require(catalog.plays.firstIndex { $0.id == "catch" })
        catalog.plays[from].id = "grow"
        let asked = try #require(catalog.questions.firstIndex { $0.id == "catch" })
        catalog.questions[asked].plays?.append("grow")
        return catalog
    }

    @Test func nobodyEatsADrawing() throws {
        let catalog = try eating()
        for (label, isFood) in [("illustrations", false), ("motorcycle", false), ("cake", true)] {
            var draft = draft(picture([label]))
            var games = draft.suggestions(in: catalog).map(\.game)
            for _ in 0..<40 where draft.feelLucky(in: catalog) { games.append(draft.game(in: catalog)) }
            let eaten = games.contains { $0.play?.id == "grow" && $0.recommendation.roles.values.contains(.goodie) }
            #expect(eaten == isFood, "\(label)")
        }
    }

    @Test func aCatEatsFishAndNotAShell() throws {
        let catalog = try eating()
        var draft = draft(cat), food: Set<String> = []
        for _ in 0..<40 where draft.feelLucky(in: catalog) {
            let game = draft.game(in: catalog)
            if game.play?.id == "grow" { food.formUnion(game.members(.goodie).map(\.name)) }
        }
        #expect(food == ["fish"], "\(food)")
    }

    @Test func aPictureNobodyNamedIsATreasureToCollect() throws {
        let catalog = try catalog()
        let odd = picture(["material"])
        let game = draft(cat, odd).game(in: catalog)
        #expect(game.recommendation.roles[odd.id] == .goodie)
        #expect(draft(cat, odd).request(in: catalog)?.content?.assets.last?.caption == "treasure")
        #expect(draft(odd).request(in: catalog)?.content?.assets.first?.caption == nil, "A hero is left unnamed.")
        // Whoever they drew is somebody, not "the drawing".
        let drawing = picture(["illustrations"])
        #expect(drawing.name(as: .hero) == nil && drawing.name(as: .goodie) == "drawing")
    }

    @Test func wordsAreFilledInWhole() {
        #expect(CreateWording.fill("{hero} runs {place}.", with: ["hero": "the cat", "place": ""]) == "The cat runs.")
        #expect(CreateWording.fill("{Hero} runs", with: ["Hero": nil]) == nil)
        #expect(CreateWording.addressed("Run, {hero}! {hero} runs.", to: "the cat") == "Run, cat! {hero} runs.")
        #expect(CreateWording.sentences("hi! it's fun. go") == "Hi! It's fun. Go")
        #expect(CreateWording.several("leaf") == "leaves" && CreateWording.several("fish") == "fish"
                && CreateWording.several("strawberry") == "strawberries" && CreateWording.several("fruit") == "fruit")
        #expect(CreateWording.titled("in the garden") == "in the Garden")
    }
}
