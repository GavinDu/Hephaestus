import Foundation
import Testing
@testable import Hephaestus

/// How a game plays on its feed card, remixes that change gameplay, and
/// the publish-time play check, against the Go backend's JSON.
@MainActor
struct GamePlayInfoTests {
    // A feed game as GET /v1/feed returns it: the Game IR carries genre and
    // mechanic tags and a controls hint; recipe and play_check sit beside it.
    private let tapGameJSON = """
    {
      "game_id": "gen-frog1", "title": "Frog Taps the Flies",
      "game_ir": {
        "game": {"orientation": "portrait"},
        "metadata": {"tags": ["recipe", "genre:tap", "mechanic:whack", "style:neon"]},
        "experience": {"controls": {"scheme": "tap_target", "hint": "Tap the flies,   never the bees"}}
      },
      "recipe": {"recipe": "1", "title": "Frog Taps the Flies", "hero": {"name": "frog"},
                 "goodies": [{"name": "fly", "points": 1}], "hazards": [{"name": "bee"}],
                 "goal": 12, "lives": 3, "genre": "tap", "style": "neon"},
      "play_check": {"status": "passed", "browser": "chromium", "first_reward_ms": 1200,
                     "checked_at": "2026-12-19T13:30:00Z"}
    }
    """

    private func decode(_ json: String) throws -> FeedGame {
        try JSONDecoder().decode(FeedGame.self, from: Data(json.utf8))
    }

    @Test func feedGameReadsHowItPlaysRecipeAndPlayCheck() throws {
        let game = try decode(tapGameJSON)
        #expect(game.orientation == "portrait")
        #expect(game.howItPlays == HowItPlays(genre: "tap", mechanic: "whack", hint: "Tap the flies, never the bees"))
        #expect(game.howItPlays?.line == "Tap game · Tap the flies, never the bees")
        #expect(game.howItPlays?.symbol == "hand.tap.fill")
        #expect(game.recipe?.genre == "tap")
        #expect(game.recipe?.hasHazards == true)
        #expect(game.playCheck?.passed == true)
    }

    @Test func howItPlaysSurvivesTheSavedGameCache() throws {
        let game = try decode(tapGameJSON)
        let cached = try JSONDecoder().decode(FeedGame.self, from: JSONEncoder().encode(game))
        #expect(cached.howItPlays == game.howItPlays)
        #expect(cached.recipe == game.recipe)
        #expect(cached.playCheck == game.playCheck)
    }

    @Test func gamesWithoutTagsOrRecipeShowNothingNew() throws {
        let game = try decode(#"{"game_id": "sample-bobo", "title": "Bobo", "game_ir": {"game": {"orientation": "landscape"}}}"#)
        #expect(game.howItPlays == nil)
        #expect(game.recipe == nil)
        #expect(game.playCheck == nil)
    }

    @Test func labelsForEveryRecipeMechanic() {
        #expect(HowItPlays(genre: "falling", mechanic: "catch", hint: nil).line == "Catch game")
        #expect(HowItPlays(genre: "falling", mechanic: "dodge", hint: nil).label == "Catch and dodge")
        #expect(HowItPlays(genre: "falling", mechanic: "survive", hint: nil).label == "Dodge game")
        #expect(HowItPlays(genre: "tap", mechanic: "pop", hint: nil).label == "Tap game")
        #expect(HowItPlays(genre: nil, mechanic: nil, hint: "Drag to move").line == "Drag to move")
        #expect(HowItPlays(genre: "falling", mechanic: "catch", hint: nil).symbol == "arrow.down.to.line")
    }

    @Test func untouchedRemixSendsNoGameplayChanges() throws {
        let draft = RemixGameplayDraft(parent: try #require(try decode(tapGameJSON).recipe))
        #expect(!draft.changesGameplay)
        #expect(draft.genreChange == nil)
        #expect(draft.changes.isEmpty)
        let body = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(RemixGameBody(parent_game_id: "gen-frog1", genre: draft.genreChange,
                                                     recipe_changes: draft.changes.isEmpty ? nil : draft.changes)))
            as? [String: Any]
        #expect(body?["genre"] == nil)
        #expect(body?["recipe_changes"] == nil)
        #expect(body?["auto_confirm"] as? Bool == true)
    }

    @Test func remixSendsOnlyWhatChanged() throws {
        var draft = RemixGameplayDraft(parent: try #require(try decode(tapGameJSON).recipe))
        draft.genre = "falling"
        draft.pace = "fast"
        draft.goal = 20
        draft.gentleHazards = true
        #expect(draft.genreChange == "falling")
        #expect(draft.changes == RecipeChanges(pace: "fast", goal: 20, lives: nil, risk: "low"))
        let body = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(RemixGameBody(parent_game_id: "gen-frog1", genre: draft.genreChange,
                                                     recipe_changes: draft.changes)))
            as? [String: Any]
        let changes = body?["recipe_changes"] as? [String: Any]
        #expect(body?["genre"] as? String == "falling")
        #expect(changes?["pace"] as? String == "fast")
        #expect(changes?["goal"] as? Int == 20)
        #expect(changes?["risk"] as? String == "low")
        #expect(changes?["lives"] == nil)
    }

    @Test func hazardOnlyGamesCannotBecomeTapGamesAndCountSeconds() {
        let draft = RemixGameplayDraft(parent: GameRecipe(hazards: [.init(name: "storm")]))
        #expect(!draft.allows(genre: "tap"))
        #expect(draft.allows(genre: "falling"))
        #expect(draft.goalRange == RemixGameplayDraft.surviveGoals)
        #expect(draft.goal == 30)
        #expect(draft.goalLabel == "Survive 30 seconds")
        #expect(draft.showsLives)
        #expect(!draft.changesGameplay)
    }

    @Test func goodiesOnlyGamesHaveNoLivesToChange() {
        var draft = RemixGameplayDraft(parent: GameRecipe(goal: 50, goodies: [.init(name: "star")]))
        #expect(draft.goal == 30) // clamped to the catch range the backend accepts
        #expect(!draft.showsLives)
        draft.lives = 5
        draft.gentleHazards = true
        #expect(draft.changes.isEmpty)
    }

    @Test func playCheckLines() {
        let passed = PlayCheckResult(status: "passed", browser: "chromium", first_reward_ms: 1200)
        #expect(PlayCheckPresentation.passedLine(passed) == "Played and checked: first point after 1.2 s.")
        #expect(PlayCheckPresentation.passedLine(PlayCheckResult(status: "passed")) == "Played and checked before publishing.")
        #expect(PlayCheckPresentation.failureMessage(passed) == nil)
        #expect(PlayCheckPresentation.failureMessage(nil) == nil)

        let blank = PlayCheckResult(status: "failed", problems: ["the game showed a blank screen"])
        #expect(PlayCheckPresentation.failureMessage(blank) ==
                "We played your game before publishing and the game showed a blank screen, so it wasn't published. Try again or change your idea.")
        // A worker's own evidence is never shown.
        let odd = PlayCheckResult(status: "failed", problems: ["shell.start_card: stack trace at line 3"])
        #expect(PlayCheckPresentation.failureMessage(odd)?.contains("stack trace") == false)
    }

    @Test func badGameplayChangesHaveTheirOwnMessage() {
        #expect(RemixOfferPolicy.errorMessage(for: APIError.badStatus(400))
                == "Those gameplay changes don't make a playable game. Try different ones.")
    }
}
