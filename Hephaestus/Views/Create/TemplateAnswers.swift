import SwiftUI

/// One question: what it asks, and its answers.
struct TemplateQuestion<Content: View>: View {
    let title: String
    let detail: String?
    let content: Content

    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The symbol that goes with an answer the app knows; a new one from a
/// later backend gets a plain sparkle.
enum TemplateIcon {
    private static let names = [
        "dodge": "arrow.left.arrow.right", "catch": "basket.fill", "survive": "shield.fill",
        "pop": "hand.tap.fill", "whack": "hand.raised.fill",
        "easy": "tortoise.fill", "normal": "figure.walk", "tricky": "hare.fill",
        "quick": "bolt.fill", "regular": "clock.fill", "long": "hourglass",
        "golden": "star.fill", "heart": "heart.fill", "none": "circle.slash",
        "rainbow": "rainbow", "path": "figure.run",
    ]

    static func name(for answer: String) -> String { names[answer] ?? "sparkles" }
}

/// The border every picture card shares.
private struct TemplateCardStyle: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .background(isOn ? ArcadePulseTheme.raisedSurface : ArcadePulseTheme.surface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? ArcadePulseTheme.playOrange : ArcadePulseTheme.subtleBorder,
                                  lineWidth: isOn ? 3 : 1)
            }
            .contentShape(Rectangle())
    }
}

/// A ready-made picture in the look that is picked.
struct TemplateArt: View {
    let art: String?
    let style: TemplateCatalog.Style?
    let size: CGFloat

    var body: some View {
        if let art, let url = TemplateCatalog.artURL(art, style: style?.id ?? "drawn", base: BackendConfig.baseURL) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Color.clear
            }
            .frame(width: size, height: size)
        }
    }
}

/// A world's painted scene, cut to the ground where play happens. Its sky
/// color stands in while it loads, and on a backend that paints none.
struct TemplateScene: View {
    let pack: TemplateCatalog.Pack?
    let style: TemplateCatalog.Style?
    /// How much of the ground to leave below the card's edge, as a part of
    /// the whole scene. A wide card shows a thin slice, and wants the
    /// horizon in it.
    var sink: CGFloat = 0

    var body: some View {
        let sink = self.sink
        return sky.overlay {
            if let art = pack?.backdrop,
               let url = TemplateCatalog.artURL(art, style: style?.id ?? "drawn", base: BackendConfig.baseURL) {
                AsyncImage(url: url) { image in
                    // Drawn, not laid out: the scene is far taller than its
                    // card, and a clipped view that tall still covers what
                    // is above it for touch and VoiceOver.
                    Canvas { context, size in
                        let scene = context.resolve(image)
                        let height = size.width * scene.size.height / max(scene.size.width, 1)
                        context.draw(scene, in: CGRect(
                            x: 0, y: size.height - height * (1 - sink), width: size.width, height: height))
                    }
                } placeholder: {
                    Color.clear
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var sky: Color {
        TemplateSky.color(style?.sky) ?? TemplateSky.color(pack?.sky) ?? ArcadePulseTheme.raisedSurface
    }
}

struct TemplatePlayCard: View {
    let play: TemplateCatalog.Play
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: TemplateIcon.name(for: play.id))
                        .font(.headline)
                        .foregroundStyle(ArcadePulseTheme.playOrange)
                        .frame(width: 26)
                    Text(play.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                }
                Text(play.summary)
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(play.name)
        .accessibilityHint(play.summary)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.play.\(play.id)")
    }
}

/// One world, shown with the scene and the pictures its game really uses.
struct TemplateWorldCard: View {
    let pack: TemplateCatalog.Pack
    let style: TemplateCatalog.Style?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    TemplateArt(art: pack.goodies.first?.art, style: style, size: 26).offset(x: -34, y: -22)
                    TemplateArt(art: pack.hazards.first?.art, style: style, size: 26).offset(x: 34, y: -22)
                    TemplateArt(art: pack.hero.art, style: style, size: 54).offset(y: 10)
                }
                .frame(height: 88)
                .frame(maxWidth: .infinity)
                .background { TemplateScene(pack: pack, style: style) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(pack.name)
                    .font(.footnote.weight(isOn ? .bold : .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pack.name)
        .accessibilityHint("Play as the \(pack.hero.name)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.world.\(pack.id)")
    }
}

/// One look, shown on the creator's own hero and world.
struct TemplateLookCard: View {
    let look: TemplateCatalog.Style
    let pack: TemplateCatalog.Pack?
    let hero: TemplateCatalog.Item?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                TemplateArt(art: hero?.art, style: look, size: 64)
                    .offset(y: 8)
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .background { TemplateScene(pack: pack, style: look) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(look.name)
                    .font(.footnote.weight(isOn ? .bold : .semibold))
                    .foregroundStyle(.white)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(look.name)
        .accessibilityHint(look.summary)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.look.\(look.id)")
    }
}

/// The cast to choose from, in one row that scrolls sideways so the whole
/// cast fits on a page.
struct TemplateCastRow: View {
    let question: TemplateCatalog.Question
    let choices: [TemplateCatalog.Choice]
    let style: TemplateCatalog.Style?
    let shown: [String]
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(choices) { choice in
                    let isOn = shown.contains(choice.id)
                    Button { onPick(choice.id) } label: {
                        VStack(spacing: 4) {
                            TemplateArt(art: choice.art, style: style, size: 52)
                            Text(choice.name.capitalized)
                                .font(.caption2.weight(isOn ? .bold : .medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .frame(width: 82)
                        .frame(minHeight: 96)
                        .modifier(TemplateCardStyle(isOn: isOn))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(choice.name)
                    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("create.\(question.id).\(choice.id)")
                }
            }
            // The picked card's border sits on its edge.
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("create.\(question.id)")
    }
}

/// Two or three answers side by side, with a line on the one that is picked.
struct TemplateOptionRow: View {
    let question: TemplateCatalog.Question
    let choices: [TemplateCatalog.Choice]
    let shown: String?
    let onPick: (String) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            row {
                ForEach(choices) { choice in
                    let isOn = choice.id == shown
                    Button { onPick(choice.id) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: TemplateIcon.name(for: choice.id))
                                .font(.title3)
                                .foregroundStyle(isOn ? ArcadePulseTheme.playOrange : .white)
                                .frame(height: 24)
                            Text(choice.name)
                                .font(.footnote.weight(isOn ? .bold : .semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .modifier(TemplateCardStyle(isOn: isOn))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(choice.name)
                    .accessibilityHint(choice.summary ?? "")
                    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("create.\(question.id).\(choice.id)")
                }
            }
            if let summary = choices.first(where: { $0.id == shown })?.summary, !summary.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Answers as chips, with one that leaves the question open.
struct TemplateChipRow: View {
    struct Chip: Identifiable {
        var id: String
        var name: String
        var summary: String?
    }

    let title: String
    let prefix: String
    let chips: [Chip]
    let picked: String?
    var openCaption: String?
    let onPick: (String?) -> Void

    var body: some View {
        TemplateQuestion(title) {
            TemplateFlow(spacing: 8) {
                TemplateChip(title: "Decide for me", isOn: picked == nil) { onPick(nil) }
                    .accessibilityIdentifier("\(prefix).open")
                ForEach(chips) { chip in
                    TemplateChip(title: chip.name, isOn: chip.id == picked) { onPick(chip.id) }
                        .accessibilityHint(chip.summary ?? "")
                        .accessibilityIdentifier("\(prefix).\(chip.id)")
                }
            }
            if let caption = picked == nil ? openCaption : chips.first(where: { $0.id == picked })?.summary,
               !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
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
