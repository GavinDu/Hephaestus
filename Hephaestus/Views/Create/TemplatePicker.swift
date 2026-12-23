import SwiftUI

/// The short questions of a ready-made game: how it plays, which world it
/// happens in and how it looks. Everything starts answered, so a creator
/// changes only what they want to.
struct TemplatePicker: View {
    let catalog: TemplateCatalog
    @Binding var selection: TemplateSelection
    @Binding var title: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let play = selection.readyMadePlay(in: catalog)
        let pack = selection.readyMadePack(in: catalog)
        VStack(alignment: .leading, spacing: 20) {
            TemplatePlayRow(catalog: catalog, selected: play) { selection.pickPlay($0, in: catalog) }

            TemplateQuestion(catalog.prompt("pack", or: "Where does it happen?")) {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(catalog.packs) { world in
                        TemplateWorldCard(
                            pack: world,
                            style: selection.style(for: play, in: catalog),
                            isOn: world.id == pack?.id
                        ) { selection.pickPack(world.id, in: catalog) }
                    }
                }
            }

            TemplateStyleRow(catalog: catalog, play: play, selection: $selection)

            TemplateQuestion("What is it called?") {
                TextField(
                    "Name your game",
                    text: $title,
                    prompt: Text(play.flatMap { pack?.titles[$0.id] } ?? "Name your game")
                        .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity))
                )
                .submitLabel(.done)
                .modifier(ArcadePulseCreatePublishFieldStyle())
                .onChange(of: title) { _, newValue in
                    let bounded = CreateContentPolicy.bounded(newValue, max: CreateContentPolicy.maxTitle)
                    if bounded != newValue { title = bounded }
                }
                .accessibilityLabel("Name your game")
                .accessibilityHint("Optional. It already has a name.")
                .accessibilityIdentifier("create.guided.title")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create.guided")
    }

    private var columns: [GridItem] {
        // Three worlds side by side on a phone; large text gets room.
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : 100), spacing: 10)]
    }
}

/// How the creator's own game plays and looks, when they care to say.
struct TemplateOwnContentPicker: View {
    let catalog: TemplateCatalog
    @Binding var selection: TemplateSelection

    var body: some View {
        let play = catalog.play(selection.playID)
        VStack(alignment: .leading, spacing: 20) {
            TemplatePlayRow(catalog: catalog, selected: play, openLabel: "Decide for me") {
                selection.pickPlay($0, in: catalog)
            }
            TemplateStyleRow(catalog: catalog, play: play, selection: $selection)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

private struct TemplateQuestion<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TemplatePlayRow: View {
    let catalog: TemplateCatalog
    let selected: TemplateCatalog.Play?
    /// The label for leaving it open, when that is allowed.
    var openLabel: String?
    let onPick: (String?) -> Void

    var body: some View {
        TemplateQuestion(catalog.prompt("play", or: "How do you play?")) {
            TemplateFlow(spacing: 8) {
                if let openLabel {
                    TemplateChip(title: openLabel, isOn: selected == nil) { onPick(nil) }
                        .accessibilityIdentifier("create.play.open")
                }
                ForEach(catalog.plays) { play in
                    TemplateChip(title: play.name, isOn: play.id == selected?.id) { onPick(play.id) }
                        .accessibilityHint(play.summary)
                        .accessibilityIdentifier("create.play.\(play.id)")
                }
            }
            Text(selected?.summary ?? "Your idea decides how it plays.")
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct TemplateStyleRow: View {
    let catalog: TemplateCatalog
    let play: TemplateCatalog.Play?
    @Binding var selection: TemplateSelection

    var body: some View {
        let chosen = selection.style(for: play, in: catalog)
        TemplateQuestion(catalog.prompt("style", or: "How does it look?")) {
            TemplateFlow(spacing: 8) {
                ForEach(catalog.styles(for: play)) { style in
                    TemplateChip(title: style.name, isOn: style.id == chosen?.id) {
                        selection.pickStyle(style.id, for: play, in: catalog)
                    }
                    .accessibilityHint(style.summary)
                    .accessibilityIdentifier("create.look.\(style.id)")
                }
            }
        }
    }
}

private struct TemplateChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isOn ? .bold : .medium))
                .foregroundStyle(isOn ? ArcadePulseTheme.onElectricViolet : .white)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
                .background(isOn ? ArcadePulseTheme.electricViolet : ArcadePulseTheme.raisedSurface,
                            in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One world, shown with the pictures its game really uses in the look
/// that is picked.
private struct TemplateWorldCard: View {
    let pack: TemplateCatalog.Pack
    let style: TemplateCatalog.Style?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    art(pack.goodies.first, size: 26).offset(x: -34, y: -22)
                    art(pack.hazards.first, size: 26).offset(x: 34, y: -22)
                    art(pack.hero, size: 54).offset(y: 6)
                }
                .frame(height: 78)
                .frame(maxWidth: .infinity)
                .background(sky, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(pack.name)
                    .font(.footnote.weight(isOn ? .bold : .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(ArcadePulseTheme.surface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? ArcadePulseTheme.playOrange : ArcadePulseTheme.subtleBorder,
                                  lineWidth: isOn ? 3 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pack.name)
        .accessibilityHint("Play as the \(pack.hero.name)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.world.\(pack.id)")
    }

    private var sky: Color {
        TemplateSky.color(style?.sky) ?? TemplateSky.color(pack.sky) ?? ArcadePulseTheme.raisedSurface
    }

    @ViewBuilder
    private func art(_ item: TemplateCatalog.Item?, size: CGFloat) -> some View {
        if let item, let url = TemplateCatalog.artURL(item, style: style?.id ?? "drawn", base: BackendConfig.baseURL) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Color.clear
            }
            .frame(width: size, height: size)
        }
    }
}

/// `#rrggbb` as the catalog sends it.
enum TemplateSky {
    static func rgb(_ hex: String?) -> (red: Double, green: Double, blue: Double)? {
        guard let hex, hex.count == 7, hex.hasPrefix("#"),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
    }

    static func color(_ hex: String?) -> Color? {
        rgb(hex).map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
    }
}

/// Lays chips out in rows, wrapping, so every option is in view at once.
nonisolated struct TemplateFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = place(subviews, width: width)
        return CGSize(width: proposal.width ?? (frames.map(\.maxX).max() ?? 0),
                      height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            // A chip wider than the row wraps its own text.
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}
