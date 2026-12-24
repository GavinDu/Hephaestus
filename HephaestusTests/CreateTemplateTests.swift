import Foundation
import Testing
@testable import Hephaestus

/// Quick start: GET /v1/templates and what a creator's picks send.
@MainActor
struct CreateTemplateTests {
    // Shape produced by the Go backend's GET /v1/templates, shortened.
    private let catalogJSON = """
    {
      "questions": [
        {"id": "play", "prompt": "How do you play?", "options": ["dodge", "pop"], "default": "dodge"},
        {"id": "pack", "prompt": "Where does it happen?", "options": ["space", "ocean"], "default": "space"},
        {"id": "style", "prompt": "How does it look?", "options": ["drawn", "sticker", "pixel", "neon"], "default": "drawn"}
      ],
      "plays": [
        {"id": "dodge", "name": "Catch and dodge", "summary": "Catch and dodge.", "genre": "falling",
         "styles": ["drawn", "sticker", "pixel"]},
        {"id": "pop", "name": "Tap", "summary": "Tap things.", "genre": "tap",
         "styles": ["drawn", "sticker", "neon", "future"]}
      ],
      "packs": [
        {"id": "space", "name": "Space", "sky": "#1f2a63",
         "hero": {"name": "rocket", "art": "/v1/templates/art/{style}/space/rocket.png"},
         "goodies": [{"name": "star", "art": "/v1/templates/art/{style}/space/star.png"}],
         "hazards": [{"name": "asteroid", "art": "/v1/templates/art/{style}/space/asteroid.png"}],
         "scenery": [], "titles": {"dodge": "Rocket Through the Rocks", "pop": "Tap the Night Sky"}},
        {"id": "ocean", "name": "Ocean", "sky": "#0f5e8c",
         "hero": {"name": "turtle", "art": "/v1/templates/art/{style}/ocean/turtle.png"},
         "goodies": [], "hazards": [], "titles": {}}
      ],
      "styles": [
        {"id": "drawn", "name": "As drawn", "summary": "", "sky": ""},
        {"id": "sticker", "name": "Sticker", "summary": "", "sky": "#fff4d6"},
        {"id": "pixel", "name": "Pixel art", "summary": "", "sky": "#1d2b53"},
        {"id": "neon", "name": "Neon", "summary": "", "sky": "#0d0221"}
      ]
    }
    """

    private func catalog() throws -> TemplateCatalog {
        try JSONDecoder().decode(TemplateCatalog.self, from: Data(catalogJSON.utf8))
    }

    @Test func makingWithoutTouchingAnythingSendsTheDefaults() throws {
        let c = try catalog()
        #expect(c.isUsable)
        let request = try #require(CreateGuidedPolicy.request(TemplateSelection(), title: "  ", catalog: c))
        #expect(request.template == BackendAPI.TemplatePick(play: "dodge", pack: "space"))
        #expect(request.style == "drawn")
    }

    @Test func picksAreSentAsMade() throws {
        let c = try catalog()
        var s = TemplateSelection()
        s.pickPlay("pop", in: c)
        s.pickPack("ocean", in: c)
        s.pickStyle("neon", for: c.play("pop"), in: c)
        let request = try #require(CreateGuidedPolicy.request(s, title: " Sheldon's\nSwim ", catalog: c))
        #expect(request.template == BackendAPI.TemplatePick(play: "pop", pack: "ocean", title: "Sheldon's Swim"))
        #expect(request.style == "neon")

        let body = BackendAPI.CreateGameBody(
            ingest_id: nil, elements: [], intent: "", style: request.style, template: request.template)
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect((json["template"] as? [String: String]) == ["play": "pop", "pack": "ocean", "title": "Sheldon's Swim"])
        #expect(json["genre"] == nil)
        #expect(json["auto_confirm"] as? Bool == true)

        let plain = BackendAPI.CreateGameBody(ingest_id: nil, elements: [], intent: "x")
        let plainJSON = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        #expect(plainJSON["template"] == nil)
    }

    @Test func aLookAlwaysSuitsTheWayToPlay() throws {
        let c = try catalog()
        // A look this list doesn't describe is skipped, not shown blank.
        #expect(c.styles(for: c.play("pop")).map(\.id) == ["drawn", "sticker", "neon"])
        // With the way to play left open, only looks that suit them all.
        #expect(c.styles(for: nil).map(\.id) == ["drawn", "sticker"])

        var s = TemplateSelection()
        s.pickPlay("dodge", in: c)
        s.pickStyle("neon", for: c.play("dodge"), in: c)
        #expect(s.styleID == nil)
        s.pickStyle("pixel", for: c.play("dodge"), in: c)
        #expect(s.styleID == "pixel")
        s.pickPlay("pop", in: c)
        #expect(s.style(for: c.play("pop"), in: c)?.id == "drawn")
        s.pickStyle("sticker", for: c.play("pop"), in: c)
        s.pickPlay("dodge", in: c)
        #expect(s.styleID == "sticker")
    }

    @Test func unknownPicksChangeNothing() throws {
        let c = try catalog()
        var s = TemplateSelection()
        s.pickPlay("pop", in: c)
        s.pickPlay("racing", in: c)
        s.pickPack("castle", in: c)
        #expect(s.playID == "pop")
        #expect(s.packID == nil)
        s.pickPlay(nil, in: c)
        #expect(s.playID == nil)
    }

    @Test func onlyOurOwnPicturesAreLoaded() throws {
        let base = try #require(URL(string: "https://example.test"))
        let rocket = try catalog().packs[0].hero
        #expect(TemplateCatalog.artURL(rocket, style: "neon", base: base)?.absoluteString
                == "https://example.test/v1/templates/art/neon/space/rocket.png")
        for bad in ["https://evil.test/a.png", "@evil.test/a.png", "/v1/templates/art/../../x.png",
                    "/v1/templates/art/{style}/a.png?x=1", "/other/a.png"] {
            #expect(TemplateCatalog.artURL(.init(name: "x", art: bad), style: "drawn", base: base) == nil)
        }
    }

    @Test func aBackendWithoutTheQuestionsIsNotMistakenForOne() {
        // The older live backend answers unknown addresses with its web page.
        let page = Data("<!doctype html><title>DoodleQuest</title>".utf8)
        #expect((try? JSONDecoder().decode(TemplateCatalog.self, from: page)) == nil)
        let empty = Data(#"{"questions":[],"plays":[],"packs":[],"styles":[]}"#.utf8)
        #expect((try? JSONDecoder().decode(TemplateCatalog.self, from: empty))?.isUsable == false)
    }

    @Test func skyColorsAreReadOrLeftOut() throws {
        let rgb = try #require(TemplateSky.rgb("#ff8000"))
        #expect(rgb.red == 1 && abs(rgb.green - 128.0 / 255) < 1e-9 && rgb.blue == 0)
        for bad in [nil, "", "#fff", "ff8000", "#gg0000"] {
            #expect(TemplateSky.rgb(bad) == nil)
        }
    }

    // MARK: The full guided questions

    /// The same reply from a backend that asks about the cast and the feel.
    private func guided() throws -> TemplateCatalog {
        let art = "/v1/templates/art/{style}"
        let more = """
            {"id": "hero", "prompt": "Who is the hero?", "options": [], "default": "", "step": "cast", "max": 1, "choices": [
              {"id": "space/rocket", "name": "rocket", "art": "\(art)/space/rocket.png"},
              {"id": "more/robot", "name": "robot", "art": "\(art)/more/robot.png"}]},
            {"id": "catch", "prompt": "What do you collect?", "options": [], "default": "", "step": "cast", "max": 2, "plays": ["dodge", "pop"], "choices": [
              {"id": "space/star", "name": "star", "art": "\(art)/space/star.png"},
              {"id": "more/gem", "name": "gem", "art": "\(art)/more/gem.png"},
              {"id": "more/coin", "name": "coin", "art": "\(art)/more/coin.png"}]},
            {"id": "dodge", "prompt": "What gets in the way?", "options": [], "default": "", "step": "cast", "max": 1, "plays": ["dodge"], "choices": [
              {"id": "space/asteroid", "name": "asteroid", "art": "\(art)/space/asteroid.png"},
              {"id": "more/crab", "name": "crab", "art": "\(art)/more/crab.png"}]},
            {"id": "level", "prompt": "How hard is it?", "options": [], "default": "normal", "step": "feel", "max": 1, "choices": [
              {"id": "easy", "name": "Easy", "summary": "Slow."}, {"id": "normal", "name": "Just right"}, {"id": "tricky", "name": "Tricky"}]},
            {"id": "surprise", "prompt": "Any surprises?", "options": [], "default": "golden", "step": "feel", "max": 1, "choices": [
              {"id": "golden", "name": "Golden star", "plays": ["pop"]}, {"id": "heart", "name": "Extra heart", "plays": ["dodge"]},
              {"id": "none", "name": "No surprise"}]},
            {"id": "weather", "prompt": "What is the weather?", "options": [], "default": "sun", "step": "feel", "choices": [
              {"id": "sun", "name": "Sun"}, {"id": "rain", "name": "Rain"}]},
            """
        let json = catalogJSON.replacingOccurrences(of: "\"questions\": [", with: "\"questions\": [" + more)
        return try JSONDecoder().decode(TemplateCatalog.self, from: Data(json.utf8))
    }

    private func question(_ id: String, in c: TemplateCatalog) throws -> TemplateCatalog.Question {
        try #require(c.questions.first { $0.id == id })
    }

    @Test func pagesFollowWhatTheBackendAsks() throws {
        let old = try catalog(), new = try guided()
        #expect(old.steps == [.play, .world, .look])
        #expect(new.steps == TemplateStep.allCases)
        #expect(CreateGuidedPolicy.neighbor(of: .world, by: 1, in: old) == .look)
        #expect(CreateGuidedPolicy.neighbor(of: .world, by: 1, in: new) == .cast)
        #expect(CreateGuidedPolicy.neighbor(of: .play, by: -1, in: new) == nil)
        #expect(CreateGuidedPolicy.neighbor(of: .look, by: 1, in: new) == nil)
        // Tapping has nothing to dodge, and a question this version can't
        // send isn't asked.
        #expect(new.extras(on: .cast, for: new.play("dodge")).map(\.id) == ["hero", "catch", "dodge"])
        #expect(new.extras(on: .cast, for: new.play("pop")).map(\.id) == ["hero", "catch"])
        #expect(new.extras(on: .feel, for: new.play("pop")).map(\.id) == ["level", "surprise"])
    }

    @Test func everythingStartsAnswered() throws {
        let c = try guided()
        let s = TemplateSelection()
        let play = s.readyMadePlay(in: c), pack = s.readyMadePack(in: c)
        #expect(s.shown(try question("hero", in: c), play: play, pack: pack, in: c) == ["space/rocket"])
        #expect(s.shown(try question("level", in: c), play: play, pack: pack, in: c) == ["normal"])
        // The usual surprise is a star to tap; dodging gets the heart.
        #expect(s.shown(try question("surprise", in: c), play: play, pack: pack, in: c) == ["heart"])
        #expect(s.cast("catch", play: play, pack: pack, in: c).map(\.name) == ["star"])
        #expect(s.cast("dodge", play: c.play("pop"), pack: pack, in: c).isEmpty)
        #expect(!s.isRecast(play: play, pack: pack, in: c))
        // And none of it is sent: the backend has the same defaults.
        let request = try #require(CreateGuidedPolicy.request(s, title: "", catalog: c))
        #expect(request.template == BackendAPI.TemplatePick(play: "dodge", pack: "space"))
    }

    @Test func answersAreSentOnlyWhereTheyMeanSomething() throws {
        let c = try guided()
        var s = TemplateSelection()
        s.pickPlay("dodge", in: c)
        let play = c.play("dodge"), pack = c.pack("space")
        s.pick("more/robot", of: try question("hero", in: c), play: play, pack: pack, in: c)
        s.pick("more/gem", of: try question("catch", in: c), play: play, pack: pack, in: c)
        s.pick("more/crab", of: try question("dodge", in: c), play: play, pack: pack, in: c)
        s.pick("tricky", of: try question("level", in: c), play: play, pack: pack, in: c)
        s.pick("brutal", of: try question("level", in: c), play: play, pack: pack, in: c)
        #expect(s.isRecast(play: play, pack: pack, in: c))

        let body = BackendAPI.CreateGameBody(
            ingest_id: nil, elements: [], intent: "",
            template: CreateGuidedPolicy.request(s, title: "", catalog: c)?.template)
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        let sent = try #require(json["template"] as? [String: Any])
        #expect(sent["hero"] as? String == "more/robot")
        #expect(sent["catch"] as? [String] == ["space/star", "more/gem"])
        #expect(sent["dodge"] as? String == "more/crab")
        #expect(sent["level"] as? String == "tricky")
        #expect(sent["surprise"] == nil)

        // Tapping has nothing to dodge; coming back finds the pick again.
        s.pickPlay("pop", in: c)
        #expect(CreateGuidedPolicy.request(s, title: "", catalog: c)?.template.dodge == nil)
        s.pickPlay("dodge", in: c)
        #expect(CreateGuidedPolicy.request(s, title: "", catalog: c)?.template.dodge == "more/crab")
    }

    @Test func severalAnswersKeepAtLeastOneAndAtMostTheLimit() throws {
        let c = try guided()
        let q = try question("catch", in: c), play = c.play("dodge"), pack = c.pack("space")
        var s = TemplateSelection()
        func shown() -> [String] { s.shown(q, play: play, pack: pack, in: c) }
        s.pick("space/star", of: q, play: play, pack: pack, in: c)
        #expect(shown() == ["space/star"])
        s.pick("more/gem", of: q, play: play, pack: pack, in: c)
        s.pick("more/coin", of: q, play: play, pack: pack, in: c)
        #expect(shown() == ["more/gem", "more/coin"])
        s.pick("more/gem", of: q, play: play, pack: pack, in: c)
        #expect(shown() == ["more/coin"])
    }

    @Test func aCreatorsOwnGameSendsOnlyWhatTheySaid() throws {
        let c = try guided()
        var s = TemplateSelection()
        #expect(CreateGuidedPolicy.ownRequest(s, catalog: c) == nil)
        s.pick("easy", of: try question("level", in: c), play: nil, pack: nil, in: c)
        #expect(CreateGuidedPolicy.ownRequest(s, catalog: c)
                == BackendAPI.TemplatePick(answers: { $0 == "level" ? ["easy"] : [] }))
        s.pick(nil, of: try question("level", in: c), play: nil, pack: nil, in: c)
        s.pickPack("ocean", in: c)
        #expect(CreateGuidedPolicy.ownRequest(s, catalog: c) == BackendAPI.TemplatePick(pack: "ocean"))
        s.pickPack(nil, in: c)
        #expect(CreateGuidedPolicy.ownRequest(s, catalog: c) == nil)
    }
}
