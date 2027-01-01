import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// What is found in a photo, how it belongs together, and the plots made of
/// it. All of it is plain rules, checked here without Vision.
@MainActor
struct CreatePlotsTests {
    private func catalog() throws -> TemplateCatalog { try CreateCatalogFixture.forPlots() }

    private func thing(_ labels: [String], _ box: CGRect = CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3), photo: UUID = UUID(),
                       people: Bool = false, part: Bool = false, caption: String = "", heading: CGVector? = nil,
                       likeness: [Float] = []) -> CreatePicture {
        var picture = CreatePicture(data: Data(), preview: UIImage())
        picture.caption = caption
        picture.isPart = part
        picture.signals = CreateAssetSignals(labels: labels, hasPeople: people, hasSubject: true)
        picture.signals.spot = CreateSpot(photo: photo, box: box, heading: heading, likeness: likeness)
        return picture
    }

    private func place(_ labels: [String]) -> CreatePicture {
        var picture = CreatePicture(data: Data(), preview: UIImage())
        picture.signals = CreateAssetSignals(labels: labels)
        return picture
    }

    private func draft(_ pictures: CreatePicture..., idea: String = "") -> CreateDraft { CreateDraft(pictures: pictures, idea: idea) }

    private func links(_ draft: CreateDraft, _ catalog: TemplateCatalog) -> [CreateLink.Kind] {
        let pieces = draft.pictures.map { CreateRecommender.Piece($0) }
        return CreateLinks.find(pieces, fit: CreateFit(pieces: pieces, idea: "", catalog: catalog), catalog: catalog).map(\.kind)
    }

    // MARK: What counts as a thing of its own

    @Test func whatWasMissedIsLookedAtAgain() {
        let dog = CGRect(x: 0.1, y: 0.6, width: 0.2, height: 0.2), horse = CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.5)
        #expect(CreateObjectPolicy.missed([dog, horse], found: [horse]) == [dog])
        #expect(CreateObjectPolicy.missed([dog, dog.offsetBy(dx: 0.01, dy: 0)], found: []).count == 1)
        #expect(CreateObjectPolicy.missed([CGRect(x: 0, y: 0, width: 0.05, height: 0.05)], found: []) == [], "A speck is nothing.")
        #expect(CreateObjectPolicy.isPasserby(height: 0.2, tallest: 0.7) && !CreateObjectPolicy.isPasserby(height: 0.5, tallest: 0.7))
    }

    @Test func theCameraIsReadNextToWhatMoves() {
        let things = [CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.4), CGRect(x: 0.6, y: 0.4, width: 0.3, height: 0.5)]
        #expect(CreateObjectPolicy.ground(around: things) == CGRect(x: 0, y: 0, width: 1, height: 0.4))
        #expect(CreateObjectPolicy.ground(around: [CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)]) == nil)
    }

    @Test func aHorseIsNoDog() {
        // Vision's pets are only cats and dogs.
        var horse = CreateObjectFinder.Look()
        horse.confidence = ["animal": 0.5, "mammal": 0.5, "horse": 0.48]
        horse.maybe = ["animal", "mammal", "horse"]
        #expect(!CreateObjectFinder.signals(horse, isPerson: false, pet: "dog").labels.contains("dog"))
        var shepherd = CreateObjectFinder.Look()
        shepherd.confidence = ["animal": 0.14, "dog": 0.14, "canine": 0.14]
        #expect(CreateObjectFinder.signals(shepherd, isPerson: false, pet: "dog").labels.first == "dog")
        var coat = CreateObjectFinder.Look()
        coat.sure = ["clothing", "adult", "ball", "horse"]
        #expect(CreateObjectFinder.signals(coat, isPerson: true, pet: nil).labels == ["people", "ball"], "Only what they have with them.")
    }

    @Test func anAdultCatIsNobody() {
        let cat = CreateAssetSignals(labels: ["adult_cat", "feline"], hasSubject: true)
        #expect(cat.showsAnimal && !cat.showsPerson && cat.plainName == "cat")
        #expect(CreateAssetSignals(labels: ["adult", "clothing"]).showsPerson)
    }

    @Test func aSmallThingLeavesRoomForThePhoto() {
        let photo = UUID()
        var draft = CreateDraft()
        draft.add([thing(["cat"], photo: photo), thing(["ball"], photo: photo, part: true), thing(["dog"], photo: photo, part: true)], most: 3)
        #expect(draft.pictures.count == 3 && draft.photoCount == 1)
        draft.add([thing(["car"])], most: 3)
        #expect(draft.pictures.count == 3 && draft.photoCount == 2, "A new photo goes before one more thing in another.")
        draft.remove(draft.pictures[0].id)
        #expect(draft.pictures.map(\.isPart) == [false], "What was found in a photo goes with it.")
    }

    // MARK: How they belong together

    @Test func whereThingsAreSaysWhatTheyHaveToDoWithEachOther() throws {
        let catalog = try catalog(), photo = UUID()
        let girl = thing([], CGRect(x: 0.3, y: 0.1, width: 0.3, height: 0.8), photo: photo, people: true)
        #expect(links(draft(girl, thing(["ball"], CGRect(x: 0.35, y: 0.4, width: 0.1, height: 0.1), photo: photo)), catalog).first == .holds)
        #expect(links(draft(girl, thing(["ball"], CGRect(x: 0.65, y: 0.7, width: 0.15, height: 0.15), photo: photo)), catalog).first == .beside)
        #expect(links(draft(thing([], CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.3), photo: photo, people: true),
                            thing(["car"], CGRect(x: 0.8, y: 0.7, width: 0.15, height: 0.15), photo: photo)), catalog) == [.together])
        let rider = thing([], CGRect(x: 0.4, y: 0.1, width: 0.2, height: 0.5), photo: photo, people: true)
        #expect(links(draft(rider, thing(["horse"], CGRect(x: 0.3, y: 0.4, width: 0.5, height: 0.5), photo: photo)), catalog) == [.rides])
        #expect(links(draft(girl, thing(["car"])), catalog) == [], "Two photos of things with nothing in common.")
    }

    @Test func whoRunsAfterWhomInAVideo() throws {
        let catalog = try catalog(), video = UUID()
        let dog = thing(["dog"], CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.2), photo: video, heading: CGVector(dx: 0.3, dy: 0))
        let cat = thing(["cat"], CGRect(x: 0.6, y: 0.5, width: 0.1, height: 0.1), photo: video, heading: CGVector(dx: 0.2, dy: 0))
        let draft = draft(cat, dog)
        let pieces = draft.pictures.map { CreateRecommender.Piece($0) }
        let link = try #require(CreateLinks.find(pieces, fit: CreateFit(pieces: pieces, idea: "", catalog: catalog), catalog: catalog).first)
        #expect(link.kind == .chases && link.from == dog.id && link.to == cat.id)
        let game = draft.game(in: catalog)
        #expect(game.plot?.id == "chase" && game.recommendation.roles[dog.id] == .hero && game.plot?.other == cat.id)
        #expect(game.plot?.kind == "course", "The dog runs after the cat, and nothing big runs after the dog.")
        let camera = CreateObjectPolicy.heading(from: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1),
                                                to: CGRect(x: 0.2, y: 0.5, width: 0.1, height: 0.1), camera: CGVector(dx: -0.3, dy: 0))
        #expect(camera == nil, "The camera moved, not the dog.")
    }

    @Test func theSameToyIsInItOnce() throws {
        let catalog = try catalog()
        let ball = thing(["ball"], likeness: [1, 0, 0]), again = thing(["ball"], likeness: [0.9, 0.1, 0]), other = thing(["ball"], likeness: [0, 1, 0])
        #expect(links(draft(ball, again), catalog) == [.same])
        #expect(links(draft(ball, other), catalog) == [])
        let game = draft(thing(["cat"]), ball, again).game(in: catalog)
        #expect(game.recommendation.roles[ball.id] == .goodie && game.recommendation.roles[again.id] == .scenery)
        // Nobody compares people.
        #expect(links(draft(thing([], people: true, likeness: [1, 0]), thing([], people: true, likeness: [1, 0])), catalog) == [])
    }

    // MARK: Plots

    @Test func aPlotLinksWhatIsInThePhotos() throws {
        let catalog = try catalog(), photo = UUID()
        let horse = thing(["horse"], CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.5), photo: photo)
        let someone = thing([], CGRect(x: 0.3, y: 0.2, width: 0.13, height: 0.65), photo: photo, people: true, part: true)
        let dog = thing(["dog"], CGRect(x: 0.1, y: 0.6, width: 0.2, height: 0.2), photo: photo, part: true)
        let draft = draft(horse, someone, dog, place(["tower", "building"]))
        let suggestions = draft.suggestions(in: catalog)
        #expect(suggestions.count == 3 && suggestions[0].preset == nil)
        #expect(Set(suggestions.compactMap(\.game.plot?.id)).count == 3, "Three different plots.")
        for game in suggestions.map(\.game) {
            #expect(game.play?.id == "quest")
            #expect(game.recommendation.roles.values.filter { $0 == .hero }.count == 1)
            let told = [game.suggestedTitle ?? "", game.pitch ?? "", game.recommendation.reason] + game.told
            #expect(game.told.count == 4, "\(told)")
            for line in told {
                #expect(!line.isEmpty && !line.contains("{") && line.unicodeScalars.count <= 160, "\(line)")
                #expect(!line.lowercased().contains("person"), "\(line)")
            }
        }
        #expect(draft.game(in: catalog).linkLines.first?.contains("side by side") == true)
    }

    @Test func aPlotIsSentAsSuggestedAndAStoryOfTheirsIsNot() throws {
        let catalog = try catalog(), photo = UUID()
        var draft = draft(thing(["cat"], photo: photo), thing(["dog"], photo: photo, part: true))
        let game = draft.game(in: catalog)
        let sent = try #require(draft.request(in: catalog)?.content)
        #expect(sent.story == game.plotBeats && sent.story_from == "suggested" && sent.title == game.plotTitle && sent.mood != nil)
        #expect(sent.assets.map(\.role) == ["hero", "friend"] && sent.assets.map(\.at) == [nil, "end"])
        draft.story.beats = [CreateStoryBeat(text: "Mochi wakes up.")]
        let own = try #require(draft.request(in: catalog)?.content)
        #expect(own.story == ["Mochi wakes up."] && own.story_from == nil)
        // A server that takes no plots gets none.
        let older = try #require(draft.request(in: CreateCatalogFixture.forPhotos())?.content)
        #expect(older.assets.allSatisfy { $0.at == nil })
        #expect(try CreateDraft(pictures: draft.pictures).request(in: CreateCatalogFixture.forPhotos())?.content?.story == nil)
    }

    @Test func aCreatorsChoicesComeFirst() throws {
        let catalog = try catalog(), photo = UUID()
        var draft = draft(thing(["cat"], photo: photo), thing(["dog"], photo: photo, part: true, caption: "Rex"))
        draft.setRole(.hero, for: draft.pictures[1].id, in: catalog)
        #expect(draft.game(in: catalog).recommendation.roles[draft.pictures[1].id] == .hero)
        #expect(draft.game(in: catalog).told.contains { $0.contains("Rex") })
        // A ready-made hero is in the story, and both pets are still in it.
        draft.pick("more/robot", of: "hero", in: catalog)
        let game = draft.game(in: catalog)
        #expect(game.members(.hero).map(\.name) == ["robot"])
        #expect(game.told.contains { $0.lowercased().contains("robot") } && !game.told.contains { $0.contains("our hero") }, "\(game.told)")
        // Another way to play keeps the story.
        draft.pick("dodge", of: "play", in: catalog)
        #expect(draft.game(in: catalog).play?.id == "dodge" && draft.game(in: catalog).told.count == 4)
    }

    @Test func anIdeaDecidesWhatThePlotIsAbout() throws {
        let catalog = try catalog()
        #expect(draft(thing(["cat"]), idea: "a birthday party").game(in: catalog).plot?.id != "chase")
        #expect(draft(thing(["cat"]), idea: "finding treasure with a map").game(in: catalog).plot?.id == "map")
        let own = draft(thing(["cat"]), idea: "it snows in summer")
        #expect(own.game(in: catalog).plot == nil, "Their idea is told, not one of ours.")
        #expect(own.suggestions(in: catalog).count == 3)
    }

    @Test func everyShapeReadsWellForAnyCast() throws {
        let catalog = try catalog()
        let animals = [["cat"], ["dog"], ["horse"]], things = [["ball"], ["car"], ["cake"], ["bicycle"]]
        var seen = Set<String>()
        for one in animals + things {
            for two in animals + things + [["beach", "ocean", "sky"], []] {
                let photo = UUID()
                // Two animals run, one behind the other.
                let went = animals.contains(one) && animals.contains(two) ? CGVector(dx: 0.2, dy: 0) : nil
                let second = two.contains("beach") ? place(two)
                    : thing(two, CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.3), photo: photo, people: two.isEmpty, heading: went)
                let draft = draft(thing(one, CGRect(x: 0.2, y: 0.3, width: 0.3, height: 0.3), photo: photo, heading: went), second)
                for plot in draft.plots(in: catalog) {
                    seen.insert(plot.id)
                    var chosen = draft
                    chosen.choose(CreateSuggestion(id: 1, preset: CreatePlots.preset(for: plot, in: catalog), game: draft.game(in: catalog)))
                    let game = chosen.game(in: catalog)
                    #expect(game.plot?.id == plot.id)
                    #expect(game.plotTitle != nil && game.plotBeats?.count == 4 && game.pitch?.contains("{") == false, "\(plot.id) \(one) \(two)")
                    #expect(Set(game.plotBeats ?? []).count == 4)
                }
            }
        }
        #expect(seen.isSuperset(of: ["search", "chase", "errand", "ride", "party", "journey", "alive", "map", "home"]), "\(seen)")
    }

    @Test func feelLuckyTellsAnotherPlot() throws {
        let catalog = try catalog(), photo = UUID()
        var draft = draft(thing(["cat"], photo: photo), thing(["dog"], photo: photo, part: true), thing(["ball"]))
        draft.seed = 7
        var last = draft.game(in: catalog).suggestedTitle
        for _ in 0..<5 {
            let isNew = draft.feelLucky(in: catalog)
            #expect(isNew)
            #expect(draft.game(in: catalog).suggestedTitle != last)
            last = draft.game(in: catalog).suggestedTitle
        }
    }

    @Test func twoDogsHaveNamesOfTheirOwn() throws {
        let photo = UUID(), one = thing(["dog"], photo: photo), two = thing(["dog"], photo: photo, part: true)
        let game = draft(one, two).game(in: try catalog())
        #expect([game.shortName(one.id), game.shortName(two.id)] == ["Dog", "Other dog"])
    }
}
