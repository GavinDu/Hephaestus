import SwiftUI

/// Pure rules for a cover that plays its comic in the gallery: what it
/// shows in which order, and how long each moment stays.
enum ComicReel {
    enum Beat: Hashable {
        /// The cover as it stands: picture, title and number of panels.
        case cover
        /// One panel with its words. Panel 0 is the cover's own picture.
        case panel(Int)
        /// Why the author made it.
        case why
    }

    static let coverSeconds = 2.6
    static let turnSeconds = 0.45

    /// One round through the comic, starting at the cover. A comic that is
    /// one picture without words has nothing to turn to, and at the largest
    /// text sizes the words wouldn't fit on a cover, so both stay on it.
    static func beats(_ comic: GameComic, isLargeText: Bool) -> [Beat] {
        var beats: [Beat] = [.cover]
        guard !isLargeText else { return beats }
        for (index, panel) in comic.panels.enumerated() where index > 0 || panel.text != nil {
            beats.append(.panel(index))
        }
        if comic.why != nil { beats.append(.why) }
        return beats
    }

    /// Long enough to read the words twice as slowly as most people do, and
    /// never so long that the gallery stands still.
    static func seconds(_ beat: Beat, in comic: GameComic) -> Double {
        switch beat {
        case .cover: coverSeconds
        case .panel(let index):
            min(2.4 + 0.045 * Double(comic.panels[index].text?.count ?? 0), 6)
        case .why: min(2.8 + 0.045 * Double(comic.why?.count ?? 0), 8)
        }
    }

    /// A wide picture would lose its sides on a tall cover, and with them
    /// who the story is about, so the view moves across it instead.
    static func looksAcross(_ size: CGSize) -> Bool {
        size.height > 0 && size.width / size.height > 1.05
    }

    /// Neighbors start one after the other, so the wall never turns as one.
    static func startDelay(position: Int) -> Double {
        1.2 + 0.9 * Double(max(position, 0) % 4)
    }

    /// A picture behind the cover is an extra, so it is not fetched in Low
    /// Data Mode. The cover then keeps to what it has.
    static func request(for url: URL) -> URLRequest {
        var request = ComicImageLoader.request(for: url)
        request.allowsConstrainedNetworkAccess = false
        return request
    }

    /// UI tests ask for still covers: the test runner waits for a screen
    /// that holds still before it touches anything.
    static func isHeldStill(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        return arguments.contains("--ui-test-still-comics")
        #else
        return false
        #endif
    }
}

// MARK: - Motion

/// A slow push into a picture. One that has nothing to turn to breathes in
/// and out for as long as it is on screen.
struct ComicDrift: ViewModifier {
    let isMoving: Bool
    let seconds: Double
    var repeats = false
    var anchor: UnitPoint = .center

    @State private var isNear = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isNear ? 1.09 : 1, anchor: anchor)
            .onChange(of: isMoving, initial: true) { _, moving in
                guard moving else {
                    withAnimation(.easeOut(duration: ComicReel.turnSeconds)) { isNear = false }
                    return
                }
                let slow = Animation.easeInOut(duration: seconds)
                withAnimation(repeats ? slow.repeatForever(autoreverses: true) : slow) { isNear = true }
            }
    }
}

/// A wide picture seen from its left side to its right.
private struct ComicLookAcross: View {
    let picture: UIImage
    let seconds: Double

    @State private var isAcross = false

    var body: some View {
        GeometryReader { proxy in
            let scale = max(proxy.size.width / picture.size.width, proxy.size.height / picture.size.height)
            let width = picture.size.width * scale
            let height = picture.size.height * scale
            Image(uiImage: picture)
                .resizable()
                .frame(width: width, height: height)
                .offset(x: isAcross ? proxy.size.width - width : 0, y: (proxy.size.height - height) / 2)
        }
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: seconds * 0.75).delay(0.4)) { isAcross = true }
        }
    }
}

/// A character of the game hops into its panel and keeps moving a little.
private struct ComicSpriteLife: ViewModifier {
    let isAlive: Bool

    @State private var isIn = false
    @State private var isUp = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isAlive && !isIn ? 0.6 : 1)
            .offset(y: isUp ? -7 : 0)
            .rotationEffect(.degrees(isUp ? 3 : 0))
            .onChange(of: isAlive, initial: true) { _, alive in
                guard alive else {
                    // Already standing there, so it has no need to hop in later.
                    isIn = true
                    withAnimation(.easeOut(duration: ComicReel.turnSeconds)) { isUp = false }
                    return
                }
                withAnimation(.spring(duration: 0.5, bounce: 0.45).delay(0.15)) { isIn = true }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true).delay(0.5)) { isUp = true }
            }
    }
}

extension View {
    func comicSpriteLife(_ isAlive: Bool) -> some View { modifier(ComicSpriteLife(isAlive: isAlive)) }
}

// MARK: - One moment

/// A panel, or the author's reason, filling a gallery cover while it plays.
struct ComicReelFrame: View {
    let beat: ComicReel.Beat
    let comic: GameComic
    let gameID: String
    let picture: UIImage?

    /// Where the small title lies while panels play.
    private static let titleRoom: CGFloat = 34

    var body: some View {
        ZStack {
            switch beat {
            case .cover: EmptyView()
            case .panel(let index): panel(comic.panels[index])
            case .why: why
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ComicStyle.paper)
        .clipped()
        // The gutter between two panels, seen while they turn.
        .overlay(alignment: .leading) { ComicStyle.ink.frame(width: 3).offset(x: -3) }
    }

    @ViewBuilder
    private func panel(_ panel: GameComic.Panel) -> some View {
        if let picture {
            VStack(spacing: 0) {
                if panel.kind == .photo, ComicReel.looksAcross(picture.size) {
                    ComicLookAcross(picture: picture, seconds: ComicReel.seconds(beat, in: comic))
                } else {
                    ComicPicture(panel: panel, gameID: gameID, isTile: true, topRoom: Self.titleRoom,
                                 loaded: picture, isAlive: true)
                        .modifier(ComicDrift(isMoving: panel.kind != .art,
                                             seconds: ComicReel.seconds(beat, in: comic)))
                        .clipped()
                }
                if let text = panel.text {
                    ComicReelWords(text: text, writer: panel.writer, isSpeech: panel.isSpeech)
                }
            }
        } else if let text = panel.text {
            ComicGround(gameID: gameID)
                .overlay {
                    ComicWords(text: text, writer: panel.writer, isSpeech: false, isCompact: true)
                        .overlay(Rectangle().strokeBorder(ComicStyle.ink, lineWidth: 2))
                        .padding(12)
                        .padding(.top, 18)
                }
        }
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Why I made this")
                .font(.system(.caption, design: .rounded).weight(.heavy))
                .foregroundStyle(ComicStyle.ink.opacity(0.85))
            Text(comic.why ?? "")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(ComicStyle.ink)
                .minimumScaleFactor(0.75)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        // Clear of the title.
        .padding(.top, Self.titleRoom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ComicStyle.authorCaption)
    }
}

/// The words of the moment, rising under the picture and never over it.
struct ComicReelWords: View {
    let text: String
    let writer: GameComic.Panel.Writer?
    let isSpeech: Bool

    @State private var isIn = false

    var body: some View {
        ComicWords(text: text, writer: writer, isSpeech: isSpeech, isCompact: true)
            .offset(y: isIn ? 0 : 26)
            .opacity(isIn ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.45, bounce: 0.25).delay(0.3)) { isIn = true }
            }
    }
}
