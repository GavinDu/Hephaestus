import SwiftUI

/// Everything found in the creator's photos and videos, each cut out on its
/// own, and how it belongs together. A tap opens any of it to name it, give
/// it another part or take it out.
struct CreateFindings: View {
    let game: CreateGame
    let onOpen: (UUID) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let links = game.linkLines
        // One thing in one photo is on the page already.
        if !links.isEmpty || game.pictures.contains(where: \.isPart) {
            VStack(alignment: .leading, spacing: 10) {
                Text("What we found in them")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("create.found")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { index, picture in tile(picture, number: index + 1) }
                    }
                }
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(links.enumerated()), id: \.offset) { _, line in
                            Label(line, systemImage: "link")
                                .font(.subheadline)
                                .foregroundStyle(ArcadePulseTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("create.found.links")
                }
            }
        }
    }

    private var found: [CreatePicture] { game.pictures.filter { $0.cutout != nil || game.recommendation.roles[$0.id] == .place } }

    private func tile(_ picture: CreatePicture, number: Int) -> some View {
        let role = game.recommendation.roles[picture.id]
        let name = game.shortName(picture.id)
        let size: CGFloat = dynamicTypeSize.isAccessibilitySize ? 110 : 72
        return Button { onOpen(picture.id) } label: {
            VStack(spacing: 4) {
                CreatePictureThumbnail(picture: picture, role: role)
                    .frame(width: size, height: size)
                    .background(ArcadePulseTheme.raisedSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let role {
                    Text(role.title)
                        .font(.caption2)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(width: size + 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(name)
        .accessibilityValue(role?.title ?? "")
        .accessibilityHint("Name it, change what it does, or take it out.")
        .accessibilityIdentifier("create.found.\(number)")
    }
}
