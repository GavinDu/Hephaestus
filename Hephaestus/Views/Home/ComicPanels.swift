import SwiftUI

/// The printed-page look of a comic: ink on paper, with a color for who
/// wrote each line. Ink on every one of these papers is above 11:1.
enum ComicStyle {
    static let ink = Color(red: 0.13, green: 0.09, blue: 0.20)
    static let paper = Color(red: 0.985, green: 0.965, blue: 0.92)
    static let authorCaption = Color(red: 1.0, green: 0.886, blue: 0.44)
    static let helperCaption = Color(red: 0.914, green: 0.886, blue: 0.98)
    static let helperInk = Color(red: 0.34, green: 0.20, blue: 0.70)
    static let border: CGFloat = 3
    static let gutter: CGFloat = 8

    static func caption(_ writer: GameComic.Panel.Writer?) -> Color {
        switch writer {
        case .author: authorCaption
        case .helper: helperCaption
        case nil: .white
        }
    }
}

// MARK: - Pictures

/// Loads a panel's picture. An author's originals are private until their
/// comic is approved, so requests to the backend carry the session; no other
/// host ever gets it.
enum ComicImageLoader {
    static let maximumBytes = 8 << 20

    static func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        let base = BackendConfig.baseURL
        if url.scheme == base.scheme, url.host == base.host, url.port == base.port {
            BackendConfig.applyAuthentication(to: &request)
        }
        return request
    }

    static func load(_ url: URL) async -> UIImage? {
        guard let image = await fetch(request(for: url)) else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }

    /// A copy just large enough for a cover as wide as an iPhone, so a feed
    /// of moving comics doesn't hold every original.
    static func loadSmall(_ request: URLRequest) async -> UIImage? {
        guard let image = await fetch(request) else { return nil }
        guard let small = smallSize(of: image.size) else { return await image.byPreparingForDisplay() ?? image }
        return await image.byPreparingThumbnail(ofSize: small) ?? image
    }

    /// The size of that copy, or nil when the picture is small enough. A cover
    /// is as wide as the screen and nearly square, so what counts is the
    /// shorter side: an upright picture held to its longer one was blurred.
    static func smallSize(of size: CGSize) -> CGSize? {
        let shorter = min(size.width, size.height)
        guard shorter > coverSide else { return nil }
        let scale = coverSide / shorter
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    static let coverSide: CGFloat = 1200

    private static func fetch(_ request: URLRequest) async -> UIImage? {
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= maximumBytes else { return nil }
        return UIImage(data: data)
    }
}

struct ComicRemoteImage<Content: View>: View {
    let url: URL?
    var alignment: Alignment = .center
    var onShown: ((Bool) -> Void)?
    @ViewBuilder let content: (Image?) -> Content

    @State private var image: UIImage?

    var body: some View {
        // The clear layer keeps the view, and so the loading, alive while
        // there is nothing to show yet.
        ZStack(alignment: alignment) {
            Color.clear
            content(image.map { Image(uiImage: $0) })
        }
            .task(id: url) {
                guard let url else {
                    image = nil
                    onShown?(false)
                    return
                }
                let loaded = await ComicImageLoader.load(url)
                guard !Task.isCancelled else { return }
                image = loaded
                onShown?(loaded != nil)
            }
    }
}

/// The dotted, sunny ground that game art and wordless covers stand on, in
/// the game's own two colors.
struct ComicGround: View {
    let gameID: String

    var body: some View {
        LinearGradient(colors: ArcadePulseTheme.fallbackPalette(gameID: gameID),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { context, size in
                    let step: CGFloat = 13
                    var row = 0
                    var y: CGFloat = 0
                    while y < size.height + step {
                        // Dots shrink towards the top, like a printed shade.
                        let radius = 1 + 2.6 * (y / max(size.height, 1))
                        var x: CGFloat = row.isMultiple(of: 2) ? 0 : step / 2
                        while x < size.width + step {
                            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                                width: radius * 2, height: radius * 2)),
                                         with: .color(.white.opacity(0.16)))
                            x += step
                        }
                        y += step
                        row += 1
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

/// A panel's picture, filling whatever room it is given.
struct ComicPicture: View {
    let panel: GameComic.Panel
    let gameID: String
    /// A cover in the feed, where art gets more air.
    var isTile = false
    /// Room left above a game's character for a title.
    var topRoom: CGFloat = 0
    /// A picture that is already here, instead of loading the panel's.
    var loaded: UIImage?
    /// Which part stays in view when the picture is wider than its room.
    var side: Alignment?
    /// Lets a character of the game move in its panel.
    var isAlive = false
    var onShown: ((Bool) -> Void)?

    private var alignment: Alignment { side ?? (panel.kind == .poster ? .bottom : .center) }

    var body: some View {
        ComicGround(gameID: gameID)
            // The hero of a game stands low in its scene, so a poster keeps
            // its lower part.
            .overlay(alignment: alignment) {
                if let loaded {
                    placed(Image(uiImage: loaded))
                } else if panel.hasPicture {
                    ComicRemoteImage(url: panel.imageURL, alignment: alignment, onShown: onShown) { image in
                        if let image { placed(image) }
                    }
                }
            }
            .clipped()
    }

    @ViewBuilder
    private func placed(_ image: Image) -> some View {
        switch panel.kind {
        case .art:
            image.resizable().scaledToFit()
                .comicSpriteLife(isAlive)
                .padding(isTile ? 34 : 14)
                .padding(.top, max(topRoom - 34, 0))
        default:
            image.resizable().scaledToFill()
        }
    }
}

// MARK: - Words

/// The title on a cover: a strip of paper stuck on a little crooked.
struct ComicTitlePlate: View {
    let title: String
    var font: Font = .system(.title2, design: .rounded).weight(.heavy)
    var lineLimit = 4

    var body: some View {
        Text(title)
            .font(font)
            .foregroundStyle(ComicStyle.ink)
            .lineLimit(lineLimit)
            .minimumScaleFactor(lineLimit == 1 ? 0.7 : 1)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(ComicStyle.authorCaption)
            .overlay(Rectangle().strokeBorder(ComicStyle.ink, lineWidth: 2))
            .background(ComicStyle.ink.offset(x: 3, y: 3))
            .rotationEffect(.degrees(-1.2))
    }
}

/// A small label on a picture.
struct ComicTag: View {
    let text: String
    var font: Font = .caption.weight(.bold)

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(ComicStyle.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(ComicStyle.paper, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ComicStyle.ink, lineWidth: 1.5))
    }
}

/// A speech bubble whose tail points up at the picture above it.
struct ComicBubbleShape: Shape {
    nonisolated static let tail: CGFloat = 14

    nonisolated func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY + Self.tail,
                          width: rect.width, height: max(rect.height - Self.tail, 0))
        let bubble = Path(roundedRect: body, cornerRadius: min(18, body.height / 2))
        var tail = Path()
        let x = body.minX + min(body.width * 0.3, 70)
        tail.move(to: CGPoint(x: x, y: body.minY + 6))
        tail.addLine(to: CGPoint(x: x + 20, y: rect.minY))
        tail.addLine(to: CGPoint(x: x + 22, y: body.minY + 6))
        tail.closeSubpath()
        return bubble.union(tail)
    }
}

/// One line of the story. Its paper says who wrote it, and the generator's
/// lines also say so in words, so the color is never the only sign.
struct ComicWords: View {
    let text: String
    let writer: GameComic.Panel.Writer?
    let isSpeech: Bool
    /// Smaller print, for a cover in the feed that is playing.
    var isCompact = false

    var body: some View {
        if isSpeech {
            words(alignment: .center)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, isCompact ? 8 : 10)
                .padding(.top, ComicBubbleShape.tail)
                .background(ComicBubbleShape().fill(ComicStyle.caption(writer)))
                .overlay(ComicBubbleShape().stroke(ComicStyle.ink, lineWidth: 2))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .background(ComicStyle.paper.padding(.top, ComicBubbleShape.tail))
                .padding(.top, -ComicBubbleShape.tail)
        } else {
            words(alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, isCompact ? 8 : 9)
                .background(ComicStyle.caption(writer))
        }
    }

    @ViewBuilder
    private func words(alignment: HorizontalAlignment) -> some View {
        if isCompact {
            // The sparkle stands for the story helper; the comic's own page
            // says it in words.
            (writer == .helper
                ? Text("\(Image(systemName: "sparkles")) ").foregroundStyle(ComicStyle.helperInk) + Text(text)
                : Text(text))
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .foregroundStyle(ComicStyle.ink)
                .lineLimit(7)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
        } else {
            fullWords(alignment: alignment)
        }
    }

    private func fullWords(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            if writer == .helper {
                Label("Story helper", systemImage: "sparkles")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ComicStyle.helperInk)
            }
            Text(text)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundStyle(ComicStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ComicFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(ComicStyle.border)
            .background(ComicStyle.paper)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3)
                .strokeBorder(ComicStyle.ink, lineWidth: ComicStyle.border))
    }
}

/// The orange Play button, on a comic's page and under its cover in the feed.
struct ComicPlayButton: View {
    let title: String
    var minHeight = ArcadePulseTheme.playHeight
    var fillsRow = false
    let action: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Label("Play", systemImage: "play.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 22)
                .frame(maxWidth: fillsRow ? .infinity : nil, minHeight: minHeight)
                .background(ArcadePulseTheme.playGradient(highContrast: contrast == .increased), in: Capsule())
                .overlay(Capsule().strokeBorder(ComicStyle.ink, lineWidth: 2))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(title)")
    }
}

// MARK: - The page

/// A whole comic on its sheet of paper: the cover with its title, the
/// panels, why the author made it, and the reader's turn to play. It grows
/// with the reader's text size; words never sit on top of a picture.
struct ComicStrip: View {
    let gameID: String
    let title: String
    let comic: GameComic
    /// Nil when the reader is the author looking at their own choice.
    let creatorName: String?
    var howToPlay: String?
    /// Nil in the preview shown before posting.
    var onPlay: (() -> Void)?
    var onDoubleTapCover: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var total: Int { ComicPolicy.panelCount(comic) }

    var body: some View {
        VStack(spacing: ComicStyle.gutter) {
            ForEach(ComicPolicy.rows(comic.panels, stacked: dynamicTypeSize.isAccessibilitySize), id: \.self) { row in
                if row == [0] {
                    cover(comic.panels[0])
                } else if row.count == 1 {
                    panel(row[0], isHalf: false)
                } else {
                    HStack(alignment: .top, spacing: ComicStyle.gutter) {
                        ForEach(row, id: \.self) { panel($0, isHalf: true) }
                    }
                    // Both panels take the height of the taller one.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let why = comic.why { whyPanel(why) }
            if let onPlay { turnPanel(onPlay) }
            legend
        }
        .padding(10)
        .background(ComicStyle.paper, in: RoundedRectangle(cornerRadius: 6))
    }

    private func cover(_ panel: GameComic.Panel) -> some View {
        // At the largest text sizes the title and Play get rows of their
        // own, so they never cover the picture or each other.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        return VStack(spacing: 0) {
            if isLarge {
                coverTitle.frame(maxWidth: .infinity, alignment: .leading)
            }
            Color.clear
                .aspectRatio(ComicPolicy.pictureAspect(panel, isCover: true), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { ComicPicture(panel: panel, gameID: gameID) }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { onDoubleTapCover?() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ComicPolicy.spoken(panel, number: 1, of: total, name: creatorName))
                .accessibilityAddTraits(panel.hasPicture ? .isImage : .isStaticText)
                .accessibilityIdentifier("comic.panel.1")
                .overlay(alignment: .topLeading) {
                    if !isLarge { coverTitle }
                }
                .overlay(alignment: .bottomTrailing) {
                    // Reading is an invitation, not a gate: Play is here too.
                    if !isLarge { coverPlay }
                }
            if isLarge { coverPlay }
            Text(ComicPolicy.byline(comic, name: creatorName))
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(ComicStyle.ink)
            if let text = panel.text {
                // The picture's label already reads these words.
                ComicWords(text: text, writer: panel.writer, isSpeech: false)
                    .accessibilityHidden(true)
            }
        }
        .modifier(ComicFrame())
    }

    private var coverTitle: some View {
        ComicTitlePlate(title: title, font: .system(.title, design: .rounded).weight(.heavy))
            .padding(12)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home.post.title.\(gameID)")
    }

    @ViewBuilder
    private var coverPlay: some View {
        if let onPlay {
            ComicPlayButton(title: title, action: onPlay)
                .accessibilityIdentifier("home.post.play.\(gameID)")
                .padding(10)
        }
    }

    private func panel(_ index: Int, isHalf: Bool) -> some View {
        let panel = comic.panels[index]
        return VStack(spacing: 0) {
            if let text = panel.text, !panel.isSpeech || !panel.hasPicture {
                ComicWords(text: text, writer: panel.writer, isSpeech: false)
            }
            if panel.hasPicture {
                Group {
                    if isHalf {
                        Color.clear.frame(minHeight: 150, maxHeight: .infinity)
                    } else {
                        Color.clear
                            .aspectRatio(ComicPolicy.pictureAspect(panel, isCover: false), contentMode: .fit)
                    }
                }
                .frame(maxWidth: .infinity)
                .overlay { ComicPicture(panel: panel, gameID: gameID) }
                .clipped()
            }
            if let text = panel.text, panel.isSpeech, panel.hasPicture {
                ComicWords(text: text, writer: panel.writer, isSpeech: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isHalf ? .infinity : nil, alignment: .top)
        .modifier(ComicFrame())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComicPolicy.spoken(panel, number: index + 1, of: total, name: creatorName))
        .accessibilityIdentifier("comic.panel.\(index + 1)")
    }

    private func whyPanel(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Why I made this")
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(ComicStyle.ink.opacity(0.85))
            Text(why)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(ComicStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let creatorName {
                Text(creatorName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ComicStyle.ink)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(ComicStyle.authorCaption)
        .modifier(ComicFrame())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Panel \(total) of \(total). Why \(creatorName ?? "you") made this: \(why)")
        .accessibilityIdentifier("comic.why")
    }

    private func turnPanel(_ onPlay: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            ComicTitlePlate(title: "Now it's your turn!",
                            font: .system(.title3, design: .rounded).weight(.heavy))
            ComicPlayButton(title: title, action: onPlay)
                .accessibilityIdentifier("comic.play.\(gameID)")
            if let howToPlay {
                ComicTag(text: howToPlay)
                    .accessibilityLabel("How to play: \(howToPlay)")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 12)
        .background { ComicGround(gameID: gameID) }
        .modifier(ComicFrame())
    }

    /// Says what the caption colors mean, on the paper itself.
    @ViewBuilder
    private var legend: some View {
        let entries = ComicPolicy.legend(comic, name: creatorName)
        if !entries.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { ForEach(entries) { legendEntry($0) } }
                VStack(alignment: .leading, spacing: 6) { ForEach(entries) { legendEntry($0) } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
        }
    }

    private func legendEntry(_ entry: ComicPolicy.LegendEntry) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .fill(ComicStyle.caption(entry.writer))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ComicStyle.ink, lineWidth: 1.5))
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(entry.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ComicStyle.ink)
        }
    }
}
