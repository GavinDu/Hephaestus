import CoreGraphics
import Foundation
import Testing
@testable import Hephaestus

/// A gallery cover that plays its comic: what it shows, in which order, and
/// for how long.
@MainActor
struct ComicReelTests {
    private func panel(_ text: String? = nil, _ kind: GameComic.Panel.Kind = .art) -> GameComic.Panel {
        .init(kind: kind, imageURL: kind == .words ? nil : URL(string: "https://example.com/p.png"), text: text)
    }

    @Test func aCoverTurnsThroughEveryPanelAndTheReason() {
        let comic = GameComic(isAuthors: true, panels: [panel(), panel("One."), panel(), panel("Three.", .words)], why: "For Theo.")
        #expect(ComicReel.beats(comic, isLargeText: false) == [.cover, .panel(1), .panel(2), .panel(3), .why])
    }

    @Test func aLineOnTheCoverIsReadBeforeTheStoryGoesOn() {
        let comic = GameComic(isAuthors: false, panels: [panel("A cat.", .poster), panel("Help!")])
        #expect(ComicReel.beats(comic, isLargeText: false) == [.cover, .panel(0), .panel(1)])
    }

    @Test func onePictureHasNothingToTurnTo() {
        #expect(ComicReel.beats(GameComic(isAuthors: true, panels: [panel()]), isLargeText: false) == [.cover])
    }

    /// Words that wouldn't fit a cover are read on the comic's own page.
    @Test func largeTextStaysOnTheCover() {
        let comic = GameComic(isAuthors: true, panels: [panel(), panel("One.")], why: "For Theo.")
        #expect(ComicReel.beats(comic, isLargeText: true) == [.cover])
    }

    @Test func longerWordsStayLongerButNotForever() {
        let comic = GameComic(isAuthors: true, panels: [
            panel(), panel("Hi."), panel(String(repeating: "word ", count: 12)), panel(String(repeating: "word ", count: 90)),
        ], why: String(repeating: "word ", count: 56))
        let seconds = (1...3).map { ComicReel.seconds(.panel($0), in: comic) }
        #expect(seconds[0] < seconds[1] && seconds[1] < seconds[2])
        #expect(seconds[0] >= 2.4 && seconds[2] == 6)
        #expect(ComicReel.seconds(.why, in: comic) == 8)
    }

    @Test func onlyAWidePictureIsLookedAcross() {
        #expect(ComicReel.looksAcross(CGSize(width: 1200, height: 800)))
        #expect(!ComicReel.looksAcross(CGSize(width: 800, height: 800)))
        #expect(!ComicReel.looksAcross(CGSize(width: 800, height: 1200)))
        #expect(!ComicReel.looksAcross(.zero))
    }

    @Test func neighborsNeverStartTogether() {
        let starts = (0..<4).map { ComicReel.startDelay(position: $0) }
        #expect(Set(starts).count == 4 && starts == starts.sorted())
        #expect(ComicReel.startDelay(position: 4) == starts[0])
    }

    @Test func panelsAreLeftAloneInLowDataMode() throws {
        let url = BackendConfig.baseURL.appendingPathComponent("v1/games/g1/assets/hero")
        #expect(!ComicReel.request(for: url).allowsConstrainedNetworkAccess)
        #expect(ComicImageLoader.request(for: url).allowsConstrainedNetworkAccess)
    }

    @Test func onlyATestHoldsCoversStill() {
        #expect(ComicReel.isHeldStill(arguments: ["app", "--ui-test-still-comics"]))
        #expect(!ComicReel.isHeldStill(arguments: ["app"]))
    }

    /// A cover fills the width of the screen, so an upright picture is held to
    /// its width and not to its height.
    @Test func aCoverPictureIsAsWideAsTheScreen() {
        #expect(ComicImageLoader.smallSize(of: CGSize(width: 1053, height: 2279)) == nil)
        #expect(ComicImageLoader.smallSize(of: CGSize(width: 2400, height: 4800)) == CGSize(width: 1200, height: 2400))
        #expect(ComicImageLoader.smallSize(of: CGSize(width: 1600, height: 1200)) == nil)
    }
}
