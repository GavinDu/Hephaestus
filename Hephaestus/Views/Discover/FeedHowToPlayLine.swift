import SwiftUI

/// How a game plays, shown under its idea line: "Tap game · Tap the
/// drifting flies", with a symbol, so a viewer knows to tap or drag before
/// they open it. Games with no genre, mechanic or hint show nothing.
struct FeedHowToPlayLine: View {
    let gameID: String
    let howItPlays: HowItPlays?
    var color: Color = .white.opacity(0.9)

    var body: some View {
        if let howItPlays, let line = howItPlays.line {
            Label(line, systemImage: howItPlays.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityLabel("How to play: \(line)")
                .accessibilityIdentifier("feed.howToPlay.\(gameID)")
        }
    }
}
