import SwiftUI

/// How a post's idea line reads. The creator typed it on Create, so it is
/// shown in quotes as their own words, on one line.
enum FeedIdeaPresentation {
    static func visual(_ idea: String?) -> String? {
        guard let line = FeedGame.ideaLine(idea) else { return nil }
        return "\u{201C}\(line)\u{201D}"
    }

    static func accessibilityLabel(_ idea: String?) -> String? {
        guard let line = FeedGame.ideaLine(idea) else { return nil }
        return "Idea: \(line)"
    }
}

/// The creator's idea, shown on feed cards and pages under the title.
struct FeedIdeaLine: View {
    let gameID: String
    let idea: String?
    var font: Font = .subheadline.italic()
    var color: Color = .white.opacity(0.94)
    var lineLimit: Int = 1

    var body: some View {
        if let visual = FeedIdeaPresentation.visual(idea),
           let label = FeedIdeaPresentation.accessibilityLabel(idea) {
            Text(visual)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(lineLimit)
                .truncationMode(.tail)
                .accessibilityLabel(label)
                .accessibilityIdentifier("feed.idea.\(gameID)")
        }
    }
}
