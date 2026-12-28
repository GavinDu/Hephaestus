import SwiftUI

/// One comic on the gallery wall: its cover with the title on it, who made
/// it, and how many people liked it. While it is on screen the cover turns
/// through its own panels. A tap opens the comic.
struct ComicCoverTile: View {
    let game: FeedGame
    let likeCount: Int?
    /// Its place on the wall, which sets when it starts to move.
    var position = 0
    /// False while something else is open over the gallery.
    var isWatched = true
    let onOpen: () -> Void

    @State private var coverShown = false
    /// The cover's picture has loaded, or never will.
    @State private var coverSettled = false
    @State private var beat: ComicReel.Beat = .cover
    @State private var pictures: [Int: UIImage] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct ReelKey: Equatable {
        let comic: GameComic
        let moves: Bool
        let isLargeText: Bool
    }

    private var comic: GameComic { ComicPolicy.comic(for: game) }
    private var creatorName: String {
        HomePostPolicy.creatorName(ownerID: game.ownerID, displayName: game.creatorDisplayName)
    }
    private var moves: Bool {
        isWatched && coverSettled && !reduceMotion && playsAnimatedImages && !ComicReel.isHeldStill()
    }

    var body: some View {
        let comic = self.comic
        let panels = ComicPolicy.panelCount(comic)
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                cover(comic, panels: panels, isLargeText: isLargeText)
                byline
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The same words whatever the cover shows at the moment: VoiceOver
        // reads the story on the comic's own page.
        .accessibilityLabel(ComicPolicy.coverLabel(title: game.title, creator: creatorName,
                                                   panels: panels, likes: likeCount,
                                                   remix: game.remixOf))
        .accessibilityValue(coverShown ? "Cover displayed" : "No cover picture")
        .accessibilityHint("Opens the comic")
        .accessibilityIdentifier("home.cover.\(game.id)")
        .task(id: ReelKey(comic: comic, moves: moves, isLargeText: isLargeText)) {
            await play(comic, isLargeText: isLargeText)
        }
        .onDisappear {
            beat = .cover
            pictures = [:]
        }
    }

    // MARK: Playing

    /// Turns through the comic, round after round, until the tile leaves the
    /// screen or something opens over it. The next picture is ready before
    /// its turn; one that can't be loaded is left out.
    private func play(_ comic: GameComic, isLargeText: Bool) async {
        beat = .cover
        guard moves else { return }
        var beats = ComicReel.beats(comic, isLargeText: isLargeText)
        guard beats.count > 1 else { return }
        var index = 0
        var wait = ComicReel.startDelay(position: position)
        while !Task.isCancelled {
            let shownAt = ContinuousClock.now
            var next = (index + 1) % beats.count
            while beats.count > 1, await !isReady(beats[next], in: comic) {
                guard !Task.isCancelled else { return }
                beats.remove(at: next)
                if next < index { index -= 1 }
                next = (index + 1) % beats.count
            }
            guard beats.count > 1 else { return }
            try? await Task.sleep(until: shownAt + .seconds(wait), clock: .continuous)
            guard !Task.isCancelled else { return }
            index = next
            wait = ComicReel.seconds(beats[index], in: comic)
            withAnimation(.easeInOut(duration: ComicReel.turnSeconds)) { beat = beats[index] }
        }
    }

    private func isReady(_ beat: ComicReel.Beat, in comic: GameComic) async -> Bool {
        guard case .panel(let index) = beat, comic.panels[index].hasPicture,
              !isCoversOwn(index), pictures[index] == nil else { return true }
        guard let url = comic.panels[index].imageURL,
              let picture = await ComicImageLoader.loadSmall(ComicReel.request(for: url)),
              !Task.isCancelled else { return false }
        pictures[index] = picture
        return true
    }

    /// Panel 0 has the picture that the cover already shows.
    private func isCoversOwn(_ index: Int) -> Bool { index == 0 && comic.panels[0].hasPicture }

    private var showsCoverPicture: Bool {
        switch beat {
        case .cover: true
        case .panel(let index): isCoversOwn(index)
        case .why: false
        }
    }

    // MARK: Drawing

    private func cover(_ comic: GameComic, panels: Int, isLargeText: Bool) -> some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    // The cover never goes away, so turning back to it never
                    // waits for a picture.
                    coverPicture(comic, isLargeText: isLargeText)
                    if !showsCoverPicture {
                        ComicReelFrame(beat: beat, comic: comic, gameID: game.id, picture: picture(for: beat))
                            .id(beat)
                            .transition(.asymmetric(insertion: .move(edge: .trailing),
                                                    removal: .move(edge: .leading)))
                            .zIndex(1)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ComicStyle.ink, lineWidth: 2.5))
            .overlay(alignment: .topLeading) { title }
            .overlay(alignment: .bottomTrailing) {
                if beat == .cover, let badge = ComicPolicy.panelBadge(panels) {
                    ComicTag(text: badge, font: .caption2.weight(.bold)).padding(8)
                }
            }
            .padding(5)
            .background(ComicStyle.paper, in: RoundedRectangle(cornerRadius: 6))
    }

    private func coverPicture(_ comic: GameComic, isLargeText: Bool) -> some View {
        // The first panel is the cover; one of words alone borrows the
        // first picture there is.
        let art = comic.panels.first(where: \.hasPicture) ?? comic.panels[0]
        let staysOnCover = ComicReel.beats(comic, isLargeText: isLargeText).count == 1
        return VStack(spacing: 0) {
            ComicPicture(panel: art, gameID: game.id, isTile: true, isAlive: moves) { shown in
                coverShown = shown
                coverSettled = true
            }
            .onAppear { if !art.hasPicture { coverSettled = true } }
            .modifier(ComicDrift(isMoving: moves && showsCoverPicture && art.kind != .art,
                                 seconds: staysOnCover ? 6 : ComicReel.coverSeconds + 3,
                                 repeats: staysOnCover, anchor: art.kind == .poster ? .bottom : .center))
            .clipped()
            if beat == .panel(0), let text = comic.panels[0].text {
                ComicReelWords(text: text, writer: comic.panels[0].writer, isSpeech: comic.panels[0].isSpeech)
            }
        }
    }

    private func picture(for beat: ComicReel.Beat) -> UIImage? {
        if case .panel(let index) = beat { pictures[index] } else { nil }
    }

    /// Whole on the cover, one small line while the panels play.
    @ViewBuilder
    private var title: some View {
        if beat == .cover {
            ComicTitlePlate(title: game.title, font: .system(.headline, design: .rounded).weight(.heavy),
                            lineLimit: 3)
                .padding(8)
                .transition(.opacity)
        } else {
            ComicTitlePlate(title: game.title, font: .system(.caption, design: .rounded).weight(.heavy),
                            lineLimit: 1)
                .padding(8)
                .transition(.opacity)
        }
    }

    private var byline: some View {
        HStack(spacing: 7) {
            HomeAvatar(name: creatorName, avatarURL: game.creatorAvatarURL, size: 24)
            Text(creatorName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ArcadePulseTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let likeCount, likeCount > 0 {
                Label("\(likeCount)", systemImage: "heart.fill")
                    .labelStyle(ComicLikesLabelStyle())
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize()
            }
        }
    }
}

private struct ComicLikesLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(ArcadePulseTheme.neonMagenta)
            configuration.title
        }
    }
}
