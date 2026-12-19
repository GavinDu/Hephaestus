import Foundation
import Testing
@testable import Hephaestus

/// One-screen Create: a typed idea or a picked picture goes straight to a
/// game, and the creator's idea line rides on the published card.
@MainActor
struct CreateOneScreenIdeaTests {
    @Test func makeNeedsAnIdeaOrAConsentedPicture() {
        #expect(!CreateMakePolicy.canMake(idea: "", hasImage: false, hasSourceConsent: false, isPreparingSource: false))
        #expect(!CreateMakePolicy.canMake(idea: "   \n", hasImage: false, hasSourceConsent: false, isPreparingSource: false))
        #expect(CreateMakePolicy.canMake(idea: "a cat who catches fish", hasImage: false, hasSourceConsent: false, isPreparingSource: false))
        // A picture is never sent without consent, even with an idea typed.
        #expect(!CreateMakePolicy.canMake(idea: "a cat", hasImage: true, hasSourceConsent: false, isPreparingSource: false))
        #expect(CreateMakePolicy.canMake(idea: "", hasImage: true, hasSourceConsent: true, isPreparingSource: false))
        // Not while the picture is still being prepared.
        #expect(!CreateMakePolicy.canMake(idea: "a cat", hasImage: true, hasSourceConsent: true, isPreparingSource: true))
    }

    @Test func ideaIsBoundedAndFoldedForThePublishForm() {
        let long = String(repeating: "a", count: 400)
        #expect(CreateMakePolicy.bounded(long).count == CreateMakePolicy.maxIdeaCharacters)
        #expect(CreateMakePolicy.bounded("short") == "short")
        #expect(CreateMakePolicy.initialIdeaLine(typedIdea: "  a cat\nwho catches fish \n") == "a cat who catches fish")
        #expect(CreateMakePolicy.initialIdeaLine(typedIdea: " \n ") == "")
    }

    @Test func ideaOnlyCreateOmitsIngestID() throws {
        let body = BackendAPI.CreateGameBody(ingest_id: nil, elements: [], intent: "a frog who eats flies")
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect(json["ingest_id"] == nil)
        #expect(json["intent"] as? String == "a frog who eats flies")
        #expect(json["auto_confirm"] as? Bool == true)
    }

    @Test func publishSendsTheIdeaOnlyWhenKept() throws {
        let kept = BackendAPI.PublishBody(caption: "", topics: [], remix_parent_id: nil, idea: "a cat who catches fish")
        let keptJSON = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(kept)) as? [String: Any])
        #expect(keptJSON["idea"] as? String == "a cat who catches fish")

        let off = BackendAPI.PublishBody(caption: "", topics: [], remix_parent_id: nil)
        let offJSON = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(off)) as? [String: Any])
        #expect(offJSON["idea"] == nil)

        // The remix permission and the idea line travel together.
        let both = BackendAPI.PublishBody(caption: "", topics: [], remix_parent_id: nil,
                                          allow_remixes: true, idea: "a frog who eats flies")
        let bothJSON = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(both)) as? [String: Any])
        #expect(bothJSON["allow_remixes"] as? Bool == true)
        #expect(bothJSON["idea"] as? String == "a frog who eats flies")
    }

    @Test func feedCardCarriesTheIdeaLineAndPoster() throws {
        let json = """
        {
          "games": [{"game_id":"g1","title":"Cat Catch"}],
          "cards": [{
            "game_id":"g1","title":"Cat Catch","idea":"a cat who\\ncatches fish",
            "creator":{"id":"c1","display_name":"Maya"},
            "preview":{"poster_url":"https://cdn.example.test/poster.jpg","aspect":0.462,"dominant_color":"#223344","status":"failed"},
            "viewer":{"liked":false,"saved":false,"following":false}
          }]
        }
        """.data(using: .utf8)!
        let game = try #require(try JSONDecoder().decode(FeedResponse.self, from: json).games.first)
        #expect(game.idea == "a cat who catches fish")
        // A poster made at publish has no clip; the poster still shows.
        #expect(game.previewPosterURL == "https://cdn.example.test/poster.jpg")
        #expect(game.previewClipURL == nil)
        #expect(FeedIdeaPresentation.visual(game.idea) == "\u{201C}a cat who catches fish\u{201D}")
        #expect(FeedIdeaPresentation.accessibilityLabel(game.idea) == "Idea: a cat who catches fish")

        // Round trip through the local cache keeps it.
        let cached = try JSONDecoder().decode(FeedGame.self, from: JSONEncoder().encode(game))
        #expect(cached.idea == "a cat who catches fish")
    }

    @Test func blankOrMissingIdeaShowsNoLine() throws {
        let game = try JSONDecoder().decode(FeedGame.self, from: Data(#"{"game_id":"g2","title":"x","idea":"   "}"#.utf8))
        #expect(game.idea == nil)
        #expect(FeedIdeaPresentation.visual(nil) == nil)
    }
}
