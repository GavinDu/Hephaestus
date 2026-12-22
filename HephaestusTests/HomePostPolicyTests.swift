import Foundation
import Testing
@testable import Hephaestus

/// The Instagram-style Home feed shows only real backend values.
@MainActor
struct HomePostPolicyTests {
    private func game(_ json: String) throws -> FeedGame {
        try JSONDecoder().decode(FeedGame.self, from: Data(json.utf8))
    }

    @Test func likesLineReadsLikeInstagramAndHidesZero() {
        #expect(HomePostPolicy.likesLine(nil) == nil)
        #expect(HomePostPolicy.likesLine(0) == nil)
        #expect(HomePostPolicy.likesLine(1) == "1 like")
        #expect(HomePostPolicy.likesLine(12) == "12 likes")
        #expect(HomePostPolicy.likesLine(1204) == "1,204 likes")
    }

    @Test func likeCountMovesWithTheViewersHeart() {
        #expect(HomePostPolicy.likeCount(served: 4, servedLiked: false, nowLiked: true) == 5)
        #expect(HomePostPolicy.likeCount(served: 4, servedLiked: true, nowLiked: false) == 3)
        #expect(HomePostPolicy.likeCount(served: 4, servedLiked: true, nowLiked: true) == 4)
        #expect(HomePostPolicy.likeCount(served: nil, servedLiked: false, nowLiked: true) == 1)
        #expect(HomePostPolicy.likeCount(served: nil, servedLiked: false, nowLiked: false) == nil)
        #expect(HomePostPolicy.likeCount(served: 0, servedLiked: true, nowLiked: false) == 0)
    }

    @Test func creatorNameUsesChosenNameThenIDAndNeverInventsOne() {
        #expect(HomePostPolicy.creatorName(ownerID: "fake-mika", displayName: "Mika Draws") == "Mika Draws")
        #expect(HomePostPolicy.creatorName(ownerID: "fake-mika", displayName: "  ") == "fake-mika")
        #expect(HomePostPolicy.creatorName(ownerID: nil, displayName: "Anyone") == "Mini game")
        #expect(HomePostPolicy.creatorName(ownerID: " ", displayName: nil) == "Mini game")
    }

    @Test func initials() {
        #expect(HomePostPolicy.initials("Mika Draws") == "MD")
        #expect(HomePostPolicy.initials("otto") == "O")
        #expect(HomePostPolicy.initials("fake-rae") == "FR")
        #expect(HomePostPolicy.initials("Otto Makes Games") == "OM")
        #expect(HomePostPolicy.initials("!!") == "?")
    }

    @Test func mediaKeepsInstagramsPortraitAndWideLimits() {
        #expect(HomePostPolicy.mediaAspect(nil) == 0.8)
        #expect(HomePostPolicy.mediaAspect(0.462) == 0.8)
        #expect(HomePostPolicy.mediaAspect(1.0) == 1.0)
        #expect(HomePostPolicy.mediaAspect(3.0) == 1.91)
        #expect(HomePostPolicy.mediaAspect(-1) == 0.8)
    }

    @Test func ageSincePublishing() {
        let now = HomePostPolicy.parseDate("2026-12-19T12:00:00Z")!
        #expect(HomePostPolicy.age(publishedAt: "2026-12-19T11:59:30Z", now: now) == "now")
        #expect(HomePostPolicy.age(publishedAt: "2026-12-19T11:54:59.500Z", now: now) == "5m")
        #expect(HomePostPolicy.age(publishedAt: "2026-12-19T09:00:00Z", now: now) == "3h")
        #expect(HomePostPolicy.age(publishedAt: "2026-12-17T12:00:00Z", now: now) == "2d")
        #expect(HomePostPolicy.age(publishedAt: "2026-11-19T12:00:00Z", now: now) == "4w")
        #expect(HomePostPolicy.age(publishedAt: "2026-12-20T12:00:00Z", now: now) == nil)
        #expect(HomePostPolicy.age(publishedAt: "yesterday", now: now) == nil)
        #expect(HomePostPolicy.age(publishedAt: nil, now: now) == nil)
    }

    @Test func captionFallsBackToTheIdea() {
        #expect(HomePostPolicy.caption(caption: "My first game!", idea: "a bunny") == "My first game!")
        #expect(HomePostPolicy.caption(caption: "  ", idea: "a bunny catches carrots") == "a bunny catches carrots")
        #expect(HomePostPolicy.caption(caption: nil, idea: nil) == nil)
    }

    @Test func creatorBubblesAreUniqueInFeedOrderWithoutTheViewer() throws {
        let games = try [
            game(#"{"game_id":"a","owner_id":"fake-mika","creator_display_name":"Mika Draws"}"#),
            game(#"{"game_id":"b","owner_id":"me"}"#),
            game(#"{"game_id":"c","owner_id":"fake-mika"}"#),
            game(#"{"game_id":"d"}"#),
            game(#"{"game_id":"e","owner_id":"fake-juno"}"#),
        ]
        let bubbles = HomePostPolicy.creatorBubbles(games, viewerID: "me")
        #expect(bubbles.map(\.id) == ["fake-mika", "fake-juno"])
        #expect(bubbles.first?.name == "Mika Draws")
        #expect(HomePostPolicy.creatorBubbles(games, viewerID: "me", limit: 1).count == 1)
    }

    @Test func followOnlyForSignedInViewersOnOthersGames() {
        #expect(HomePostPolicy.offersFollow(viewerID: "me", ownerID: "fake-mika", isFollowing: false))
        #expect(!HomePostPolicy.offersFollow(viewerID: "me", ownerID: "fake-mika", isFollowing: true))
        #expect(!HomePostPolicy.offersFollow(viewerID: "me", ownerID: "me", isFollowing: false))
        #expect(!HomePostPolicy.offersFollow(viewerID: "", ownerID: "fake-mika", isFollowing: false))
        #expect(!HomePostPolicy.offersFollow(viewerID: "me", ownerID: nil, isFollowing: false))
    }

    @Test func followingNeedsAnAccount() {
        #expect(HomePostPolicy.scopes(signedIn: false) == [.forYou])
        #expect(HomePostPolicy.scopes(signedIn: true) == [.forYou, .following])
    }

    @Test func profilePostsReadTheirNestedPoster() throws {
        let post = try game(#"{"game_id":"g1","title":"Dragon","preview":{"poster_url":"https://cdn.example.test/p.jpg","aspect":0.46,"status":"failed"}}"#)
        #expect(post.previewPosterURL == "https://cdn.example.test/p.jpg")
        #expect(post.previewAspect == 0.46)
        let insecure = try game(#"{"game_id":"g2","preview":{"poster_url":"http://cdn.example.test/p.jpg"}}"#)
        #expect(insecure.previewPosterURL == nil)
    }

    @Test func posterIsDescribedOnlyByItsGame() {
        #expect(HomePostPolicy.posterLabel(title: "Dragon Dodges") == "Poster for Dragon Dodges")
        #expect(HomePostPolicy.posterLabel(title: "  ") == "Game poster")
        #expect(HomePostPolicy.posterValue(shown: true) == "Poster displayed")
        #expect(HomePostPolicy.posterValue(shown: false) == "No poster")
    }
}
