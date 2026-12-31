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
        "quest": "map.fill", "wander": "leaf.fill",
        "escape": "key.fill", "chase": "hare.fill", "treasure": "map.fill", "mystery": "magnifyingglass",
        "night": "flame.fill", "course": "figure.run", "rescue": "lifepreserver.fill", "boss": "crown.fill",
        "friends": "person.2.fill",
    ]

    static func name(for answer: String) -> String { names[answer] ?? "sparkles" }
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

/// The border every picture card shares.
struct TemplateCardStyle: ViewModifier {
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
    /// What it would be with the creator's own cast.
    let summary: String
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
                Text(summary)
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
        .accessibilityHint(summary)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.play.\(play.id)")
    }
}

/// One world, shown with the scene and the pictures its game really uses.
struct TemplateWorldCard: View {
    let pack: TemplateCatalog.Pack
    let style: TemplateCatalog.Style?
    /// The creator's own hero, who plays in any world.
    var hero: CreateCastMember? = nil
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    TemplateArt(art: pack.goodies.first?.art, style: style, size: 26).offset(x: -34, y: -22)
                    TemplateArt(art: pack.hazards.first?.art, style: style, size: 26).offset(x: 34, y: -22)
                    Group {
                        if hero != nil { CreateCastPicture(member: hero, style: style, size: 54) }
                        else { TemplateArt(art: pack.hero.art, style: style, size: 54) }
                    }
                    .offset(y: 10)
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
        .accessibilityHint("Play as \(hero?.spokenName ?? "the \(pack.hero.name)")")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.world.\(pack.id)")
    }
}

/// One look, shown on the creator's own hero and world.
struct TemplateLookCard: View {
    let look: TemplateCatalog.Style
    let pack: TemplateCatalog.Pack?
    let hero: CreateCastMember?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                CreateCastPicture(member: hero, style: look, size: 64)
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

/// One of the cast to choose from.
struct TemplateCastCard: View {
    let choice: TemplateCatalog.Choice
    let style: TemplateCatalog.Style?
    let isOn: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                TemplateArt(art: choice.art, style: style, size: 56)
                Text(choice.name.capitalized)
                    .font(.caption.weight(isOn ? .bold : .medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 100)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(id)
    }
}

/// One of many answers that need a line each to tell apart.
struct TemplateAnswerCard: View {
    let choice: TemplateCatalog.Choice
    let style: TemplateCatalog.Style?
    let summary: String?
    let isOn: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                if choice.art == nil {
                    Image(systemName: TemplateIcon.name(for: choice.id))
                        .font(.title3)
                        .foregroundStyle(ArcadePulseTheme.playOrange)
                } else {
                    TemplateArt(art: choice.art, style: style, size: 56)
                }
                Text(choice.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                if let summary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name)
        .accessibilityHint(summary ?? "")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(id)
    }
}

/// Two or three answers side by side, with a line on the one that is picked.
struct TemplateOptionRow: View {
    let question: TemplateCatalog.Question
    let choices: [TemplateCatalog.Choice]
    let shown: String?
    var summary: (TemplateCatalog.Choice) -> String? = { $0.summary }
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
                    .accessibilityHint(summary(choice) ?? "")
                    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("create.\(question.id).\(choice.id)")
                }
            }
            if let summary = choices.first(where: { $0.id == shown }).flatMap(summary), !summary.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
