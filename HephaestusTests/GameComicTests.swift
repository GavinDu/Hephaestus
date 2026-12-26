import Foundation
import Testing
@testable import Hephaestus

/// A game's comic: what the backend sends, how it is laid out and read
/// aloud, and what its author chooses to show.
@MainActor
struct GameComicTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func panel(_ kind: GameComic.Panel.Kind = .photo, _ text: String? = nil,
                       from writer: GameComic.Panel.Writer? = nil, aspect: Double? = nil) -> GameComic.Panel {
        .init(kind: kind, imageURL: kind == .words ? nil : URL(string: "https://example.com/p.jpg"),
              aspect: aspect, text: text, writer: writer)
    }

    // MARK: What the backend sends

    @Test func readsAnAuthorsComic() throws {
        let comic = try decode(GameComic.self, """
        {"source":"author","why":"  For my brother. ","panels":[
          {"kind":"photo","image_url":"/v1/games/g1/comic/1/asset_1","aspect":0.79},
          {"kind":"photo","image_url":"/v1/games/g1/comic/1/asset_2","text":"Boo!","from":"creator","speech":true},
          {"kind":"art","image_url":"/v1/games/g1/assets/el_3","text":"Then the shadows came.","from":"ai"},
          {"kind":"hologram","image_url":"/x","text":"Still told.","from":"someone new"},
          {"kind":"words"}]}
        """)
        #expect(comic.isAuthors)
        #expect(comic.why == "For my brother.")
        #expect(comic.panels.map(\.kind) == [.photo, .photo, .art, .words])
        #expect(comic.panels[0].aspect == 0.79)
        #expect(comic.panels[0].imageURL?.absoluteString.hasSuffix("/v1/games/g1/comic/1/asset_1") == true)
        #expect(comic.panels[1].writer == .author && comic.panels[1].isSpeech)
        #expect(comic.panels[2].writer == .helper)
        // A writer nobody knows is never passed off as the author.
        #expect(comic.panels[3].writer == nil)
    }

    @Test func aComicMadeFromTheGameNeverClaimsAWhy() throws {
        let comic = try decode(GameComic.self,
                               #"{"source":"game","why":"private","panels":[{"kind":"poster","image_url":"/p.png"}]}"#)
        #expect(!comic.isAuthors)
        #expect(comic.why == nil)
    }

    // MARK: Layout

    @Test func theCoverStandsAloneThenWideAndPairedRowsTakeTurns() {
        let short = panel(.photo, "Short line.")
        #expect(ComicPolicy.rows([], stacked: false).isEmpty)
        #expect(ComicPolicy.rows([short], stacked: false) == [[0]])
        #expect(ComicPolicy.rows(Array(repeating: short, count: 5), stacked: false) == [[0], [1], [2, 3], [4]])
        #expect(ComicPolicy.rows(Array(repeating: short, count: 7), stacked: false) == [[0], [1], [2, 3], [4], [5, 6]])
        // Large text needs the whole width.
        #expect(ComicPolicy.rows(Array(repeating: short, count: 4), stacked: true) == [[0], [1], [2], [3]])
    }

    @Test func aLongLineOrOneWithNoPictureNeverSharesARow() {
        let short = panel(.photo, "Short line.")
        let long = panel(.photo, String(repeating: "a", count: ComicPolicy.mostTextInHalf + 1))
        #expect(ComicPolicy.rows([short, short, short, long], stacked: false) == [[0], [1], [2], [3]])
        #expect(ComicPolicy.rows([short, short, panel(.words, "Told."), short], stacked: false) == [[0], [1], [2], [3]])
    }

    @Test func picturesKeepTheirShapeWithinWhatAPhoneCanShow() {
        #expect(ComicPolicy.pictureAspect(panel(aspect: 1.5), isCover: false) == 1.5)
        #expect(ComicPolicy.pictureAspect(panel(aspect: 0.2), isCover: true) == 0.8)
        #expect(ComicPolicy.pictureAspect(panel(aspect: 9), isCover: false) == 1.9)
        #expect(ComicPolicy.pictureAspect(panel(aspect: nil), isCover: true) == 1)
        #expect(ComicPolicy.pictureAspect(panel(aspect: .nan), isCover: false) == 1.4)
    }

    @Test func everyPanelCountsAndOneAloneIsNotBadged() {
        #expect(ComicPolicy.panelCount(GameComic(isAuthors: true, panels: [panel()])) == 1)
        #expect(ComicPolicy.panelCount(GameComic(isAuthors: true, panels: [panel()], why: "For Theo.")) == 2)
        #expect(ComicPolicy.panelBadge(1) == nil)
        #expect(ComicPolicy.panelBadge(6) == "6 panels")
    }

    // MARK: Words

    @Test func theBylineOnlyCreditsWhatTheAuthorGave() {
        let photo = panel(), told = panel(.art, "I made this.", from: .author), helped = panel(.art, "And then.", from: .helper)
        #expect(ComicPolicy.byline(GameComic(isAuthors: true, panels: [photo, photo, told]), name: "Ada") == "Story and pictures by Ada")
        #expect(ComicPolicy.byline(GameComic(isAuthors: true, panels: [photo, helped]), name: "Ada") == "Picture by Ada")
        #expect(ComicPolicy.byline(GameComic(isAuthors: true, panels: [told]), name: "Ada") == "Story by Ada")
        #expect(ComicPolicy.byline(GameComic(isAuthors: false, panels: [told]), name: "Ada") == "By Ada")
        #expect(ComicPolicy.byline(GameComic(isAuthors: true, panels: [photo], why: "Hi"), name: nil) == "Story and picture by you")
    }

    @Test func theLegendNamesOnlyTheWritersOnThePage() {
        let both = GameComic(isAuthors: true, panels: [panel(.photo, "Mine", from: .author), panel(.art, "Ours", from: .helper)])
        #expect(ComicPolicy.legend(both, name: "Ada").map(\.title) == ["Ada's own words", "Added by the story helper"])
        #expect(ComicPolicy.legend(both, name: nil).first?.title == "Your own words")
        #expect(ComicPolicy.legend(GameComic(isAuthors: true, panels: [panel()]), name: "Ada").isEmpty)
        // Words with no known writer explain nothing.
        #expect(ComicPolicy.legend(GameComic(isAuthors: false, panels: [panel(.art, "Hm")]), name: "Ada").isEmpty)
    }

    @Test func voiceOverSaysWhereYouAreAndWhoIsTalking() {
        #expect(ComicPolicy.spoken(panel(.photo, "Boo!", from: .author), number: 2, of: 6, name: "Ada")
                == "Panel 2 of 6. Ada's own picture. Ada wrote: Boo!")
        #expect(ComicPolicy.spoken(panel(.art, "And then.", from: .helper), number: 3, of: 6, name: "Ada")
                == "Panel 3 of 6. Art from the game. The story helper added: And then.")
        #expect(ComicPolicy.spoken(panel(.words, "Told."), number: 1, of: 1, name: "Ada") == "Panel 1 of 1. Told.")
        #expect(ComicPolicy.coverLabel(title: "Pip", creator: "Ada", panels: 6, likes: 2) == "Pip, a comic by Ada, 6 panels, 2 likes")
        #expect(ComicPolicy.coverLabel(title: "Pip", creator: "Ada", panels: 1, likes: 0) == "Pip, a comic by Ada")
    }

    // MARK: Choosing

    private func draft(status: String = "") throws -> ComicDraft {
        ComicDraft(try decode(ComicDraftReply.self, """
        {"game_id":"g1","title":"Pip","status":"\(status)","why":"","limits":{"panels":3,"text":140,"why":280},
         "panels":[
          {"kind":"photo","image_url":"/v1/games/g1/comic/draft/asset_1","picture":"asset_1"},
          {"kind":"photo","image_url":"/v1/games/g1/comic/draft/asset_2","picture":"asset_2","text":"The hill is big.","from":"ai"},
          {"kind":"words","text":"\\"Boo!\\"","from":"creator","speech":true}],
         "pictures":[
          {"kind":"photo","image_url":"/v1/games/g1/comic/draft/asset_1","picture":"asset_1"},
          {"kind":"photo","image_url":"/v1/games/g1/comic/draft/asset_2","picture":"asset_2"},
          {"kind":"photo","image_url":"/v1/games/g1/comic/draft/asset_3","picture":"asset_3","label":"cat"},
          {"kind":"art","image_url":"/v1/games/g1/assets/el_1","picture":"art:el_1"}]}
        """))
    }

    @Test func aPictureLeftOutBeforeIsOfferedButOff() throws {
        let draft = try draft()
        #expect(draft.items.map(\.picture) == ["asset_1", "asset_2", nil, "asset_3"])
        #expect(draft.items.map(\.isIncluded) == [true, true, true, false])
        #expect(draft.photoCount == 2)
        #expect(ComicPolicy.choiceSummary(draft) == "3 panels, 2 of your own pictures")
    }

    @Test func onlyWhatIsLeftOnIsSent() throws {
        var draft = try draft()
        draft.items[0].isIncluded = false
        draft.why = "  For\n Theo "
        let sent = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft.choice)) as? [String: Any])
        let panels = try #require(sent["panels"] as? [[String: Any]])
        #expect(panels.count == 2)
        #expect(panels[0]["picture"] as? String == "asset_2")
        #expect(panels[1]["picture"] == nil)
        #expect(panels[1]["speech"] as? Bool == true)
        #expect(sent["why"] as? String == "For Theo")
        #expect(draft.preview.panels.count == 2)
        #expect(draft.preview.isAuthors)
    }

    @Test func aHelpersLineIsTheirsOnlyOnceChanged() throws {
        var draft = try draft()
        #expect(draft.items[1].writer == .helper)
        draft.items[1].text = " the hill is BIG. "
        #expect(draft.items[1].writer == .helper)
        draft.items[1].text = "What a hill!"
        #expect(draft.items[1].writer == .author)
        draft.items[1].text = " "
        #expect(draft.items[1].writer == nil)
    }

    @Test func nothingOrTooMuchIsNotSent() throws {
        var draft = try draft()
        #expect(draft.canSend)
        draft.items[3].isIncluded = true
        #expect(!draft.canSend && draft.hasTooMany)
        for index in draft.items.indices { draft.items[index].isIncluded = false }
        #expect(!draft.canSend && !draft.hasTooMany)
        #expect(ComicPolicy.choiceSummary(draft) == "Nothing chosen yet")
    }

    @Test func movingAPanelStopsAtTheEnds() throws {
        var draft = try draft()
        let before = draft
        draft.move(draft.items[0].id, by: -1)
        #expect(!draft.differs(from: before))
        draft.move(draft.items[0].id, by: 1)
        #expect(draft.items.map(\.picture) == ["asset_2", "asset_1", nil, "asset_3"])
        #expect(draft.differs(from: before))
    }

    @Test func aRefusalSaysWhatToChange() {
        func refusal(_ status: Int, _ code: String) -> ComicRejection? {
            ComicRejection.from(status: status, body: Data(#"{"error":"\#(code)","message":"internal words"}"#.utf8))
        }
        #expect(refusal(400, "invalid_comic") == .wordsRefused)
        #expect(refusal(422, "comic_picture_refused") == .pictureRefused)
        #expect(refusal(503, "comic_pictures_unavailable") == .picturesUnavailable)
        #expect(refusal(500, "invalid_comic") == nil)
        #expect(refusal(400, "something_else") == nil)
    }

    // MARK: Pictures

    /// An author's private originals need the session; nobody else's server
    /// may ever get it.
    @Test func theSessionOnlyGoesToTheBackend() throws {
        let ours = BackendConfig.baseURL.appendingPathComponent("v1/games/g1/comic/draft/asset_1")
        var signed = URLRequest(url: ours)
        BackendConfig.applyAuthentication(to: &signed)
        #expect(ComicImageLoader.request(for: ours).allHTTPHeaderFields == signed.allHTTPHeaderFields)
        let theirs = try #require(URL(string: "https://example.com/v1/games/g1/comic/draft/asset_1"))
        #expect((ComicImageLoader.request(for: theirs).allHTTPHeaderFields ?? [:]).isEmpty)
    }
}
