import Foundation
import Testing
@testable import Hephaestus

/// The activity inbox, comment counts and remix credit, with replies in the
/// shape the generator sends (docs/social-feed-api.md there).
@MainActor
struct ActivityInboxTests {
    private static let reply = """
    {"activity":[
      {"id":"follow:fake-rae","kind":"follow","actor":{"id":"fake-rae","display_name":"Rae Pixel"},
       "created_at":"2026-12-23T06:06:35.704222Z","unread":true},
      {"id":"comment:c1","kind":"comment","actor":{"id":"fake-juno","display_name":"Juno Plays"},
       "game":{"game_id":"bunny","title":"Bunny Run","owner_id":"fake-mika","preview":{"poster_url":"/v1/games/bunny/previews/1/poster.jpg","status":"failed"}},
       "comment":{"id":"c1","body":"So good,\\n I got 14!"},"created_at":"2026-12-23T06:06:35.611419Z","unread":true},
      {"id":"poke:x","kind":"poke","actor":{"id":"x"},"unread":true},
      {"id":"remix:r1","kind":"remix","actor":{"id":"fake-rae","display_name":"Rae Pixel"},
       "game":{"game_id":"bunny","title":"Bunny Run","owner_id":"fake-mika","preview":{"status":"pending"}},
       "remix":{"game_id":"r1","title":"Remix: Bunny Run","owner_id":"fake-rae","preview":{"status":"pending"}},
       "created_at":"2026-12-23T06:06:34Z","unread":false},
      {"id":"like:bunny:auth-abcd1234","kind":"like","actor":{"id":"auth-abcd1234"},"reaction":"like",
       "game":{"game_id":"bunny","title":"Bunny Run","owner_id":"fake-mika","preview":{"status":"pending"}},"unread":false}
    ],"unread_count":3,"next_cursor":"abc"}
    """

    private func items() throws -> ActivityResponse {
        try JSONDecoder().decode(ActivityResponse.self, from: Data(Self.reply.utf8))
    }

    @Test func readsTheInboxAndSkipsKindsItDoesNotKnow() throws {
        let inbox = try items()
        #expect(inbox.activity.map(\.kind) == [.follow, .comment, .remix, .like])
        #expect(inbox.unread_count == 3)
        #expect(inbox.next_cursor == "abc")
        #expect(inbox.activity[1].game?.id == "bunny")
        #expect(inbox.activity[1].game?.previewPosterURL?.hasSuffix("/v1/games/bunny/previews/1/poster.jpg") == true)
    }

    @Test func rowsReadAsSentences() throws {
        let rows = try items().activity
        #expect(rows.map { ActivityInboxPolicy.sentence($0) } == [
            "started following you.",
            "commented on Bunny Run: So good, I got 14!",
            "remixed your game Bunny Run.",
            "liked your game Bunny Run."
        ])
        #expect(ActivityInboxPolicy.actorName(rows[0]) == "Rae Pixel")
        #expect(ActivityInboxPolicy.actorName(rows[3]) == "Player 1234")
        let now = HomePostPolicy.parseDate("2026-12-23T09:30:00Z")!
        #expect(ActivityInboxPolicy.spokenLabel(rows[0], now: now) == "New. Rae Pixel started following you. 3h")
        #expect(ActivityInboxPolicy.spokenLabel(rows[3], now: now) == "Player 1234 liked your game Bunny Run.")
    }

    @Test func aRowOpensWhatItIsAbout() throws {
        let opened = try items().activity.map { item -> String in
            switch ActivityInboxPolicy.destination(item) {
            case .creator(let id): "creator \(id)"
            case .comments(let game): "comments \(game.id)"
            case .play(let game): "play \(game.id)"
            }
        }
        #expect(opened == ["creator fake-rae", "comments bunny", "play r1", "play bunny"])
    }

    @Test func seenGoesBackExactlyAsTheBackendWroteIt() throws {
        let rows = try items().activity
        #expect(ActivityInboxPolicy.seenThrough(rows) == "2026-12-23T06:06:35.704222Z")
        #expect(ActivityInboxPolicy.seenThrough([rows[3]]) == nil)
        #expect(ActivityInboxPolicy.seenThrough([]) == nil)
    }

    @Test func badge() {
        #expect(ActivityInboxPolicy.badge(0) == nil)
        #expect(ActivityInboxPolicy.badge(8) == "8")
        #expect(ActivityInboxPolicy.badge(99) == "99")
        #expect(ActivityInboxPolicy.badge(500) == "99+")
        #expect(ActivityInboxPolicy.spokenBadge(0) == "Nothing new")
        #expect(ActivityInboxPolicy.spokenBadge(8) == "8 new")
    }

    /// An older backend sends its web page for an address it doesn't know.
    @Test func aBackendWithoutAnInboxIsToldApartFromAPassingFailure() {
        var webPage: Error?
        do {
            _ = try JSONDecoder().decode(ActivityResponse.self, from: Data("<!doctype html><title>Play</title>".utf8))
        } catch { webPage = APIError.decoding(error) }
        #expect(webPage.map { ActivityInboxPolicy.meansUnsupported($0) } == true)
        #expect(ActivityInboxPolicy.meansUnsupported(APIError.badStatus(404)))
        #expect(!ActivityInboxPolicy.meansUnsupported(APIError.badStatus(503)))
        #expect(!ActivityInboxPolicy.meansUnsupported(APIError.badStatus(401)))
        #expect(!ActivityInboxPolicy.meansUnsupported(URLError(.timedOut)))
    }

    @Test func feedCardsCarryCommentCountsAndRemixCredit() throws {
        let feed = """
        {"games":[{"game_id":"r1","title":"Remix: Bunny Run","owner_id":"fake-rae","remix_parent_id":"bunny"},
                  {"game_id":"old","title":"Old","owner_id":"fake-rae","remix_parent_id":"bunny"}],
         "cards":[
          {"game_id":"r1","title":"Remix: Bunny Run","creator":{"id":"fake-rae"},"preview":{"status":"pending"},
           "stats":{"likes":2,"comments":3},"viewer":{"liked":false,"saved":false,"following":false},
           "remix_of":{"game_id":"bunny","title":"Bunny Run","creator":{"id":"fake-mika","display_name":"Mika Draws"}}},
          {"game_id":"old","title":"Old","creator":{"id":"fake-rae"},"preview":{"status":"pending"},
           "stats":{"likes":2},"viewer":{"liked":false,"saved":false,"following":false}}]}
        """
        let games = try JSONDecoder().decode(FeedResponse.self, from: Data(feed.utf8)).games
        #expect(games[0].commentCount == 3)
        #expect(HomePostPolicy.remixLine(games[0].remixOf) == "Remixed from Bunny Run by Mika Draws")
        // An older backend sends neither; the raw parent id is not shown.
        #expect(games[1].commentCount == nil)
        #expect(HomePostPolicy.remixLine(games[1].remixOf) == nil)
        // Both survive the app's own copy of a game.
        let copy = try JSONDecoder().decode(FeedGame.self, from: JSONEncoder().encode(games[0]))
        #expect(copy.commentCount == 3)
        #expect(copy.remixOf == games[0].remixOf)
    }

    @Test func commentAndRemixLines() {
        #expect(HomePostPolicy.commentsLine(nil) == "View comments")
        #expect(HomePostPolicy.commentsLine(0) == "View comments")
        #expect(HomePostPolicy.commentsLine(1) == "View 1 comment")
        #expect(HomePostPolicy.commentsLine(1204) == "View all 1,204 comments")
        #expect(HomePostPolicy.commentCount(served: 2, change: 1) == 3)
        #expect(HomePostPolicy.commentCount(served: 1, change: -2) == 0)
        #expect(HomePostPolicy.commentCount(served: nil, change: 1) == nil)
        let unnamed = RemixOrigin(game_id: "bunny", title: "Bunny Run", creator: .init(id: "fake-mika"))
        #expect(HomePostPolicy.remixLine(unnamed) == "Remixed from Bunny Run")
    }

    @Test func theMadeUpAccountNeedsTheFakeBackend() {
        #expect(BackendConfig.fakeUserID("fake-mika", usesFakeBackend: true) == "fake-mika")
        #expect(BackendConfig.fakeUserID("fake-mika", usesFakeBackend: false) == nil)
        #expect(BackendConfig.fakeUserID("apple:001", usesFakeBackend: true) == nil)
        #expect(BackendConfig.fakeUserID("fake-a\r\nb", usesFakeBackend: true) == nil)
        #expect(BackendConfig.fakeUserID(nil, usesFakeBackend: true) == nil)
    }
}
