import SwiftUI

/// A creator's games as an Instagram-style profile grid: square-ish poster
/// tiles with no gaps to speak of, the like count in the corner when there
/// is one, and a tap that plays the game.
struct CreatorPosterGrid: View {
    let games: [FeedGame]
    var columns: Int = 3
    let onPlay: (FeedGame) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: max(columns, 1)),
                  spacing: 2) {
            ForEach(games) { game in
                Button { onPlay(game) } label: {
                    Color.clear
                        .aspectRatio(4.0 / 5.0, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay { HomePoster(game: game) }
                        .clipped()
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "gamecontroller.fill")
                                .font(.caption)
                                .foregroundStyle(.white)
                                .shadow(radius: 3)
                                .padding(6)
                        }
                        .overlay(alignment: .bottomLeading) {
                            if let likes = game.likeCount, likes > 0 {
                                Label("\(likes)", systemImage: "heart.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .shadow(radius: 3)
                                    .padding(6)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play \(game.title)")
                .accessibilityIdentifier("creator.game.play.\(game.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("creator.profile.grid")
    }
}
