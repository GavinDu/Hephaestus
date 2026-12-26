import SwiftUI

/// One comic on the gallery wall: its cover with the title on it, who made
/// it, and how many people liked it. A tap opens the comic.
struct ComicCoverTile: View {
    let game: FeedGame
    let likeCount: Int?
    let onOpen: () -> Void

    @State private var coverShown = false

    private var comic: GameComic { ComicPolicy.comic(for: game) }
    private var creatorName: String {
        HomePostPolicy.creatorName(ownerID: game.ownerID, displayName: game.creatorDisplayName)
    }

    var body: some View {
        let comic = self.comic
        let panels = ComicPolicy.panelCount(comic)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                cover(comic, panels: panels)
                byline
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ComicPolicy.coverLabel(title: game.title, creator: creatorName,
                                                   panels: panels, likes: likeCount,
                                                   remix: game.remixOf))
        .accessibilityValue(coverShown ? "Cover displayed" : "No cover picture")
        .accessibilityHint("Opens the comic")
        .accessibilityIdentifier("home.cover.\(game.id)")
    }

    private func cover(_ comic: GameComic, panels: Int) -> some View {
        // The first panel is the cover; one of words alone borrows the
        // first picture there is.
        let art = comic.panels.first(where: \.hasPicture) ?? comic.panels[0]
        return Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { ComicPicture(panel: art, gameID: game.id, isTile: true) { coverShown = $0 } }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ComicStyle.ink, lineWidth: 2.5))
            .overlay(alignment: .topLeading) {
                ComicTitlePlate(title: game.title, font: .system(.headline, design: .rounded).weight(.heavy),
                                lineLimit: 3)
                    .padding(8)
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = ComicPolicy.panelBadge(panels) {
                    ComicTag(text: badge, font: .caption2.weight(.bold)).padding(8)
                }
            }
            .padding(5)
            .background(ComicStyle.paper, in: RoundedRectangle(cornerRadius: 6))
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
