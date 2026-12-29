import Foundation
import Testing
@testable import Hephaestus

/// One tap makes a game and posts it: what is sent, what the page says it
/// does, and that a repeated tap is the same request.
@MainActor
struct CreatePostingTests {
    private func body(_ intent: String, audience: CreateAudience = .everyone) -> BackendAPI.CreateGameBody {
        BackendAPI.CreateGameBody(ingest_id: nil, elements: [], intent: intent,
                                  post: audience == .everyone ? .init(idea: intent) : nil)
    }

    private func json(_ value: some Encodable) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    @Test func everyGameIsPostedUnlessItsCreatorKeepsIt() throws {
        #expect(CreateAudience.allCases.first == .everyone)
        let post = try #require(try json(body("a cat who catches fish"))["post"] as? [String: Any])
        #expect(post["idea"] as? String == "a cat who catches fish")
        #expect(post["allow_remixes"] as? Bool == true)
        #expect(try json(body("a cat", audience: .onlyMe))["post"] == nil)
        // No idea typed: nothing is made up for the public card.
        let none = try #require(try json(BackendAPI.CreateGameBody(ingest_id: nil, elements: [], intent: "", post: .init(idea: nil)))["post"] as? [String: Any])
        #expect(none["idea"] == nil)
        // A private game that is posted later gets its comic too.
        #expect(try json(BackendAPI.PublishBody(caption: "", topics: [], remix_parent_id: nil))["default_comic"] as? Bool == true)
        let remix = try json(RemixGameBody(parent_game_id: "g1", post: .init(idea: nil)))
        #expect(remix["post"] != nil)
    }

    @Test func theButtonSaysThatItPosts() {
        #expect(CreatePostWords.makeButton(.everyone) == "Make and post my game")
        #expect(CreatePostWords.makeButton(.onlyMe) == "Make my game")
        #expect(CreatePostWords.makeButton(.everyone, remix: true) == "Make and post my remix")
        let note = CreatePostWords.makeNote(.everyone, pictures: 7)
        #expect(note.contains("Discover") && note.contains("7 pictures") && note.contains("Anyone"))
        #expect(CreatePostWords.makeNote(.everyone, pictures: 1).contains("your picture"))
        #expect(!CreatePostWords.makeNote(.everyone, pictures: 0).contains("picture"))
        #expect(CreatePostWords.makeNote(.onlyMe, pictures: 3).contains("Only you"))
    }

    @Test func aRepeatedRequestKeepsItsName() {
        var name = CreateRequestName()
        let first = name.name(for: body("a cat"))
        #expect(!first.isEmpty && first.count <= 64)
        #expect(name.name(for: body("a cat")) == first)
        // Anything changed on the page is another game.
        let changed = name.name(for: body("a dog"))
        #expect(changed != first)
        #expect(name.name(for: body("a dog", audience: .onlyMe)) != changed)
        // So is the same one again after the first has ended.
        let last = name.name(for: body("a dog"))
        name.finish()
        #expect(name.name(for: body("a dog")) != last)
    }

    @Test func aLostConnectionIsWaitedOut() {
        #expect(GameMaking.isPassing(URLError(.networkConnectionLost)))
        #expect(GameMaking.isPassing(URLError(.timedOut)))
        #expect(GameMaking.isPassing(APIError.badStatus(503)))
        #expect(GameMaking.isPassing(APIError.badStatus(429)))
        #expect(!GameMaking.isPassing(APIError.badStatus(401)))
        #expect(!GameMaking.isPassing(APIError.badStatus(404)))
        #expect(!GameMaking.isPassing(ContentKitRejection.contentRefused))
    }

    @Test func whereAGameStands() throws {
        #expect(GameStanding(isPosted: false, visibility: "private", moderation: nil) == .notPosted)
        #expect(GameStanding(isPosted: true, visibility: "public", moderation: "approved") == .posted)
        #expect(GameStanding(isPosted: true, visibility: "public", moderation: "pending") == .waiting)
        #expect(GameStanding(isPosted: true, visibility: "private", moderation: "approved") == .hidden)
        #expect(GameStanding(isPosted: true, visibility: "private", moderation: "rejected") == .takenDown)

        let detail = try JSONDecoder().decode(GameDetail.self, from: Data(#"""
        {"game_id":"g1","title":"Mochi","status":"ready","visibility":"public","moderation_status":"approved",
         "published_at":"2026-12-29T13:00:00Z","topics":["catch"],"remix_allowed":true}
        """#.utf8))
        #expect(detail.standing == .posted)
        #expect(CreatePostWords.status(detail.standing).contains("Discover"))

        let projects = try JSONDecoder().decode(CreatorProjectsResponse.self, from: Data(#"""
        {"projects":[
          {"game_id":"a","title":"A","status":"generating","visibility":"private","posts_when_ready":true,"created_at":"","updated_at":""},
          {"game_id":"b","title":"B","status":"ready","visibility":"private","created_at":"","updated_at":""},
          {"game_id":"c","title":"C","status":"ready","visibility":"private","moderation_status":"approved","published_version":1,"created_at":"","updated_at":""}
        ],"next_cursor":null}
        """#.utf8)).projects
        #expect(projects[0].displayStatus == "Being made, then posted" && !projects[0].isPlayable)
        #expect(projects[1].standing == .notPosted && projects[1].isPlayable)
        #expect(projects[2].standing == .hidden && projects[2].displayStatus == "Ready · private")
    }

    @Test func aComicThatIsOutOnlyChanges() {
        #expect(ComicPolicy.sendTitle("approved") == "Save changes")
        #expect(ComicPolicy.sendTitle("pending") == "Save changes")
        #expect(ComicPolicy.sendTitle("") == "Show my comic")
    }

    @Test func theIdeaLineFitsWhatTheBackendTakes() {
        let families = String(repeating: "👨‍👩‍👧‍👦", count: 100)
        let line = CreateMakePolicy.initialIdeaLine(typedIdea: families)
        #expect(line.unicodeScalars.count <= CreateMakePolicy.maxIdeaCharacters)
        #expect(!line.isEmpty && line.allSatisfy { $0 == "👨‍👩‍👧‍👦" })
    }
}
