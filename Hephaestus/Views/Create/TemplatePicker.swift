import SwiftUI

/// The guided flow: one page of questions at a time, with the game shown
/// as it comes together. Everything starts answered, so a creator changes
/// only what they want to and can make the game from any page.
struct TemplatePicker: View {
    let catalog: TemplateCatalog
    @Binding var step: TemplateStep
    @Binding var selection: TemplateSelection
    @Binding var title: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var play: TemplateCatalog.Play? { selection.readyMadePlay(in: catalog) }
    private var pack: TemplateCatalog.Pack? { selection.readyMadePack(in: catalog) }
    private var style: TemplateCatalog.Style? { selection.style(for: play, in: catalog) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            TemplateStepBar(steps: catalog.steps, step: $step)
            TemplatePreview(catalog: catalog, selection: selection, title: previewTitle)
            VStack(alignment: .leading, spacing: 20) {
                switch step {
                case .play: playPage
                case .world: worldPage
                case .cast: castPage
                case .feel: feelPage
                case .look: lookPage
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create.guided")
    }

    private var playPage: some View {
        TemplateQuestion(catalog.prompt("play", or: "How do you play?")) {
            LazyVGrid(columns: columns(150), spacing: 10) {
                ForEach(catalog.plays) { way in
                    TemplatePlayCard(play: way, isOn: way.id == play?.id) {
                        selection.pickPlay(way.id, in: catalog)
                    }
                }
            }
        }
    }

    private var worldPage: some View {
        TemplateQuestion(catalog.prompt("pack", or: "Where does it happen?")) {
            // Three worlds side by side on a phone; large text gets room.
            LazyVGrid(columns: columns(100), spacing: 10) {
                ForEach(catalog.packs) { world in
                    TemplateWorldCard(pack: world, style: style, isOn: world.id == pack?.id) {
                        selection.pickPack(world.id, in: catalog)
                    }
                }
            }
        }
    }

    private var castPage: some View {
        ForEach(catalog.extras(on: .cast, for: play), id: \.id) { question in
            let shown = selection.shown(question, play: play, pack: pack, in: catalog)
            TemplateQuestion(question.prompt, detail: (question.max ?? 1) > 1 ? "Pick up to \(question.max ?? 1)." : nil) {
                TemplateCastRow(
                    question: question,
                    choices: ownFirst(question),
                    style: style,
                    shown: shown
                ) { selection.pick($0, of: question, play: play, pack: pack, in: catalog) }
            }
        }
    }

    private var feelPage: some View {
        ForEach(catalog.extras(on: .feel, for: play), id: \.id) { question in
            TemplateQuestion(question.prompt) {
                TemplateOptionRow(
                    question: question,
                    choices: catalog.choices(question, for: play),
                    shown: selection.shown(question, play: play, pack: pack, in: catalog).first
                ) { selection.pick($0, of: question, play: play, pack: pack, in: catalog) }
            }
        }
    }

    @ViewBuilder
    private var lookPage: some View {
        TemplateQuestion(catalog.prompt("style", or: "How does it look?")) {
            LazyVGrid(columns: columns(140), spacing: 10) {
                ForEach(catalog.styles(for: play)) { look in
                    TemplateLookCard(
                        look: look,
                        pack: pack,
                        hero: selection.cast("hero", play: play, pack: pack, in: catalog).first,
                        isOn: look.id == style?.id
                    ) { selection.pickStyle(look.id, for: play, in: catalog) }
                }
            }
        }
        TemplateQuestion("What is it called?") {
            TextField(
                "Name your game",
                text: $title,
                prompt: Text(ownTitle ?? "We'll name it for you")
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

    /// The name the game gets by itself, when the app knows it.
    private var ownTitle: String? {
        selection.isRecast(play: play, pack: pack, in: catalog) ? nil : play.flatMap { pack?.titles[$0.id] }
    }

    private var previewTitle: String {
        let typed = CreateContentPolicy.cleaned(title)
        return typed.isEmpty ? (ownTitle ?? "Your game") : typed
    }

    /// The world's own cast comes first, where a creator sees it.
    private func ownFirst(_ question: TemplateCatalog.Question) -> [TemplateCatalog.Choice] {
        let own = pack?.art(for: question.id) ?? []
        let choices = catalog.choices(question, for: play)
        return choices.filter { own.contains($0.art ?? "") } + choices.filter { !own.contains($0.art ?? "") }
    }

    private func columns(_ minimum: CGFloat) -> [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : minimum), spacing: 10, alignment: .top)]
    }
}

/// The same questions for a creator's own game, when they care to say.
/// Anything left open is decided by their idea, pictures and story.
struct TemplateOwnContentPicker: View {
    let catalog: TemplateCatalog
    @Binding var selection: TemplateSelection

    var body: some View {
        let play = catalog.play(selection.playID)
        let pack = catalog.pack(selection.packID)
        VStack(alignment: .leading, spacing: 20) {
            TemplateChipRow(
                title: catalog.prompt("play", or: "How do you play?"), prefix: "create.play",
                chips: catalog.plays.map { .init(id: $0.id, name: $0.name, summary: $0.summary) },
                picked: play?.id, openCaption: "Your idea decides how it plays."
            ) { selection.pickPlay($0, in: catalog) }
            if !catalog.extras(on: .feel, for: nil).isEmpty {
                // Older backends keep a world for ready-made games.
                TemplateChipRow(
                    title: catalog.prompt("pack", or: "Where does it happen?"), prefix: "create.world",
                    chips: catalog.packs.map { .init(id: $0.id, name: $0.name) },
                    picked: pack?.id, openCaption: "Your idea decides where."
                ) { selection.pickPack($0, in: catalog) }
            }
            ForEach(catalog.extras(on: .feel, for: play), id: \.id) { question in
                TemplateChipRow(
                    title: question.prompt, prefix: "create.\(question.id)",
                    chips: catalog.choices(question, for: play).map {
                        .init(id: $0.id, name: $0.name, summary: $0.summary)
                    },
                    picked: selection.picked(question, play: play, in: catalog).first
                ) { selection.pick($0, of: question, play: play, pack: pack, in: catalog) }
            }
            TemplateChipRow(
                title: catalog.prompt("style", or: "How does it look?"), prefix: "create.look",
                chips: catalog.styles(for: play).map { .init(id: $0.id, name: $0.name, summary: $0.summary) },
                picked: selection.styleID
            ) { selection.pickStyle($0, for: play, in: catalog) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// Where the creator is, and a way to jump to any page.
private struct TemplateStepBar: View {
    let steps: [TemplateStep]
    @Binding var step: TemplateStep
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let current = steps.firstIndex(of: step) ?? 0
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, page in
                Button { step = page } label: {
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(index <= current ? AnyShapeStyle(ArcadePulseTheme.playGradient())
                                  : AnyShapeStyle(ArcadePulseTheme.raisedSurface))
                            .frame(height: 6)
                        if !dynamicTypeSize.isAccessibilitySize {
                            Text(page.name)
                                .font(.caption.weight(index == current ? .bold : .medium))
                                .foregroundStyle(index == current ? .white : ArcadePulseTheme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Step \(index + 1) of \(steps.count), \(page.name)")
                .accessibilityAddTraits(index == current ? .isSelected : [])
                .accessibilityIdentifier("create.step.\(page.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The game so far: its place, its cast and its look, with the very
/// pictures it will use.
private struct TemplatePreview: View {
    let catalog: TemplateCatalog
    let selection: TemplateSelection
    let title: String

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let play = selection.readyMadePlay(in: catalog)
        let pack = selection.readyMadePack(in: catalog)
        let style = selection.style(for: play, in: catalog)
        let hero = selection.cast("hero", play: play, pack: pack, in: catalog).first
        let goodies = selection.cast("catch", play: play, pack: pack, in: catalog)
        let hazard = selection.cast("dodge", play: play, pack: pack, in: catalog).first
        let wide = horizontalSizeClass == .regular
        let k: CGFloat = wide ? 1.5 : 1
        ZStack {
            piece(goodies.first, style, 40 * k).offset(x: -92 * k, y: -18 * k)
            piece(goodies.dropFirst().first, style, 40 * k).offset(x: 96 * k, y: 12 * k)
            piece(hazard, style, 40 * k).offset(x: goodies.isEmpty ? -92 * k : 44 * k, y: -12 * k)
            piece(hero, style, 74 * k).offset(y: 34 * k)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 158 * k)
        .background { TemplateScene(pack: pack, style: style, sink: 0.09) }
        .overlay(alignment: .topLeading) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.62), in: Capsule())
                .padding(10)
        }
        .overlay(alignment: .bottomTrailing) {
            let feel = catalog.extras(on: .feel, for: play).compactMap { question in
                selection.shown(question, play: play, pack: pack, in: catalog).first
            }
            if !feel.isEmpty {
                HStack(spacing: 8) {
                    ForEach(feel, id: \.self) { Image(systemName: TemplateIcon.name(for: $0)) }
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.62), in: Capsule())
                .padding(10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous)
                .strokeBorder(ArcadePulseTheme.subtleBorder, lineWidth: 1)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.4), value: selection)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay {
            // One element for VoiceOver, exactly the size of the card.
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(spoken(hero: hero, goodies: goodies, hazard: hazard, pack: pack, style: style))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("create.preview")
                .allowsHitTesting(false)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func piece(_ item: TemplateCatalog.Item?, _ style: TemplateCatalog.Style?, _ size: CGFloat) -> some View {
        if let item {
            TemplateArt(art: item.art, style: style, size: size)
                .id(item.art)
                .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
        }
    }

    private func spoken(hero: TemplateCatalog.Item?, goodies: [TemplateCatalog.Item], hazard: TemplateCatalog.Item?,
                        pack: TemplateCatalog.Pack?, style: TemplateCatalog.Style?) -> String {
        var parts = ["Your game so far: \(title)."]
        if let hero { parts.append("You are the \(hero.name).") }
        if !goodies.isEmpty { parts.append("You collect the \(goodies.map(\.name).joined(separator: " and the ")).") }
        if let hazard { parts.append("The \(hazard.name) gets in the way.") }
        if let pack { parts.append("It happens in \(pack.name).") }
        if let style { parts.append("Look: \(style.name).") }
        return parts.joined(separator: " ")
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
