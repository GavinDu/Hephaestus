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
}
