import SwiftUI

/// What a sheet on Create is about.
enum CreateSheet: Identifiable, Equatable {
    case picture(UUID)
    case question(String)
    case title
    case story
    case consent

    var id: String {
        switch self {
        case .picture(let id): "picture.\(id)"
        case .question(let id): "question.\(id)"
        case .title: "title"
        case .story: "story"
        case .consent: "consent"
        }
    }
}

/// The recommended game and every part of it, one line each. A tap on a
/// line changes that part; the rest stays recommended.
struct CreateRecommendedGame: View {
    let game: CreateGame
    let draft: CreateDraft
    let onOpen: (CreateSheet) -> Void
    let onReset: () -> Void

    @State private var showsMore = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Row: Identifiable {
        var id: String
        var title: String
        var icon: String
        var value: String
        var members: [CreateCastMember] = []
        var sheet: CreateSheet
        var isChanged = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text(draft.isLucky ? "Feeling lucky" : draft.isChanged ? "Your game" : "Recommended for you")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("create.recommended")
                Spacer(minLength: 8)
                if draft.isChanged {
                    Button("Reset", action: onReset)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ArcadePulseTheme.playOrange)
                        .frame(minHeight: ArcadePulseTheme.minimumTarget)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Go back to the recommended game")
                        .accessibilityIdentifier("create.reset")
                }
            }
            CreateGamePreview(game: game, title: title)
            if draft.hasOwnThings, let pitch = game.pitch {
                Text(pitch)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.pitch")
            }
            Text(game.recommendation.reason)
                .font(.subheadline)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("create.reason")
            list(mainRows)
            Button { showsMore.toggle() } label: {
                HStack {
                    Text(showsMore ? "Fewer choices" : "More choices")
                    Image(systemName: showsMore ? "chevron.up" : "chevron.down")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: ArcadePulseTheme.minimumTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("create.more")
            if showsMore { list(moreRows) }
        }
    }

    private var title: String {
        let typed = CreateContentPolicy.cleaned(draft.story.title)
        if !typed.isEmpty { return typed }
        return game.usualTitle ?? game.suggestedTitle ?? [game.play?.name, game.members(.place).isEmpty ? game.pack?.name : nil]
            .compactMap { $0 }.joined(separator: " • ")
    }

    // MARK: The lines

    private var mainRows: [Row] {
        [question("play", "Play"), question("hero", "Hero"), question("catch", "Collect"),
         question("dodge", "Avoid"), question("pack", "World"), question("level", "Difficulty"),
         question("style", "Look")].compactMap { $0 }
    }

    private var moreRows: [Row] {
        let typed = CreateContentPolicy.cleaned(draft.story.title)
        let hasStory = CreateContentPolicy.hasStory(draft.story, hasPictures: !draft.pictures.isEmpty)
        return [question("trail", "Places"), question("meet", "Friends"), question("length", "Length"),
                question("surprise", "Surprise"), question("progress", "Progress")].compactMap { $0 } + [
            Row(id: "title", title: "Name", icon: "textformat",
                value: typed.isEmpty ? game.suggestedTitle ?? "We'll name it" : typed, sheet: .title, isChanged: !typed.isEmpty),
            Row(id: "story", title: "Your story", icon: "text.book.closed",
                value: hasStory || game.told.isEmpty
                    ? CreateContentPolicy.storySummary(draft.story, hasPictures: !draft.pictures.isEmpty) : game.told[0],
                sheet: .story, isChanged: hasStory),
        ]
    }

    private func question(_ id: String, _ title: String) -> Row? {
        var row = Row(id: id, title: title, icon: TemplateIcon.name(for: id), value: "",
                      sheet: .question(id), isChanged: draft.isChanged(id))
        switch id {
        case "play":
            row.icon = TemplateIcon.name(for: game.play?.id ?? "")
            row.value = game.play?.name ?? ""
        case "pack":
            row.icon = "globe.americas.fill"
            let places = game.members(.place).count
            row.value = places == 0 ? game.pack?.name ?? ""
                : places == 1 ? "Your photo of a place" : "\(places) of your photos"
        case "style":
            row.icon = "paintpalette.fill"
            row.value = game.style?.name ?? ""
        default:
            guard let asked = game.catalog.question(id), Set(TemplateCatalog.extraQuestions).contains(id),
                  game.catalog.choices(asked, for: game.play).count > 1 else { return nil }
            if let role = CreateDraft.castRoles[id] {
                row.icon = role.icon
                row.members = game.members(role)
                let names = row.members.map(\.name)
                if id == "trail", names.isEmpty {
                    let picked = game.selection.picked(asked, play: game.play, in: game.catalog)
                    row.value = picked.isEmpty ? "Follows the world" : picked.count == 1 ? "1 place" : "\(picked.count) places"
                } else {
                    row.value = game.isFromIdea(id) && names.isEmpty ? "From your idea"
                        : names.isEmpty ? "Decided for you" : names.joined(separator: ", ")
                }
            } else {
                let shown = game.selection.shown(asked, play: game.play, pack: game.pack, in: game.catalog).first
                row.icon = TemplateIcon.name(for: shown ?? "")
                row.value = asked.choices?.first { $0.id == shown }?.name ?? ""
            }
        }
        return row
    }

    private func list(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                Button { onOpen(row.sheet) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: row.icon)
                            .foregroundStyle(ArcadePulseTheme.playOrange)
                            .frame(width: 26)
                        // Large text gets the value under its name.
                        let line = dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                        line {
                            Text(row.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            value(of: row)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(row.title)
                .accessibilityValue(row.value + (row.isChanged ? ", changed by you" : ""))
                .accessibilityIdentifier("create.row.\(row.id)")
                if row.id != rows.last?.id { Divider().overlay(ArcadePulseTheme.subtleBorder).padding(.leading, 52) }
            }
        }
        .background(ArcadePulseTheme.surface,
                    in: RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// Who or what a part has now, shown and named where there is room.
    private func value(of row: Row) -> some View {
        HStack(spacing: 8) {
            ForEach(row.members.prefix(3)) { member in
                CreateCastPicture(member: member, style: game.style, size: 32)
            }
            if row.members.count < 2 {
                Text(row.value.prefix(1).uppercased() + row.value.dropFirst())
                    .font(.subheadline)
                    .foregroundStyle(row.isChanged ? ArcadePulseTheme.playOrange : ArcadePulseTheme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            } else if row.members.count > 3 {
                Text("+\(row.members.count - 3)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
            }
        }
    }
}

/// One of the cast, small: the creator's own picture or a ready-made one.
struct CreateCastPicture: View {
    let member: CreateCastMember?
    let style: TemplateCatalog.Style?
    let size: CGFloat

    var body: some View {
        switch member {
        case .art(let item)?:
            TemplateArt(art: item.art, style: style, size: size)
        case .picture(_, let image, let isCutout, _, _)?:
            if isCutout {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .modifier(CreateLookEdge(style: style?.id, width: max(1, size / 32)))
            } else {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size / 6, style: .continuous))
            }
        case nil:
            EmptyView()
        }
    }
}

/// Hints at a look on a cut-out picture: a sticker's white rim or a glow.
/// The generator draws the real one.
private struct CreateLookEdge: ViewModifier {
    let style: String?
    let width: CGFloat

    func body(content: Content) -> some View {
        switch style {
        case "sticker":
            content
                .shadow(color: .white, radius: 0, x: width, y: width)
                .shadow(color: .white, radius: 0, x: -width, y: -width)
        case "neon":
            content.shadow(color: ArcadePulseImmersiveFeedStyle.cyan, radius: width * 3)
        default:
            content
        }
    }
}

/// The game as it would be made now: its place, with everyone in it.
struct CreateGamePreview: View {
    let game: CreateGame
    let title: String

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let k: CGFloat = horizontalSizeClass == .regular ? 1.5 : 1
        let hazards = game.members(.hazard)
        let goodies = game.members(.goodie)
        let along = game.members(.friend) + game.members(.scenery)
        ZStack {
            pieces(goodies, 48 * k, at: [(-112, -38), (62, -46), (-46, -58), (124, -14)], k)
            pieces(hazards, 46 * k, at: goodies.isEmpty ? [(-100, -30), (96, -36)] : [(118, -62), (-134, 14)], k)
            pieces(along, 46 * k, at: [(-104, 66), (100, 66), (-152, 70), (148, 70), (-62, 74), (62, 74)], k)
            CreateCastPicture(member: game.members(.hero).first, style: game.style, size: 92 * k)
                .offset(y: 44 * k)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 212 * k)
        .background { CreateGameScene(game: game) }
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
        .clipShape(RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous)
                .strokeBorder(ArcadePulseTheme.subtleBorder, lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay {
            // One element for VoiceOver, exactly the size of the card.
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(game.spoken(title: title))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("create.preview")
                .allowsHitTesting(false)
        }
    }

    private func pieces(_ members: [CreateCastMember], _ size: CGFloat, at spots: [(CGFloat, CGFloat)],
                        _ k: CGFloat) -> some View {
        ForEach(Array(zip(members, spots).enumerated()), id: \.offset) { _, placed in
            CreateCastPicture(member: placed.0, style: game.style, size: size)
                .offset(x: placed.1.0 * k, y: placed.1.1 * k)
        }
    }
}

/// One question and all its answers: the creator's pictures first, then the
/// ready-made ones.
struct CreateQuestionSheet: View {
    let id: String
    let game: CreateGame
    let onPick: (String) -> Void
    let onToggle: (UUID) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let catalog = game.catalog
        VStack(alignment: .leading, spacing: 20) {
            switch id {
            case "play":
                let ways = game.sorted("play", catalog.plays.map(\.id), keeping: [game.play?.id ?? ""])
                TemplateQuestion(prompt) {
                    CreateFittingGrid(fitting: ways.fitting, others: ways.others, columns: columns(150)) { id in
                        if let way = catalog.play(id) {
                            TemplatePlayCard(play: way, summary: game.pitch(playing: way), isOn: way.id == game.play?.id) { onPick(way.id) }
                        }
                    }
                }
            case "pack":
                if !game.pictures.isEmpty { placeQuestion }
                let worlds = game.sorted("pack", catalog.packs.map(\.id), keeping: [game.pack?.id ?? ""])
                TemplateQuestion(prompt, detail: game.members(.place).isEmpty ? nil : "Used where your photos aren't.") {
                    CreateFittingGrid(fitting: worlds.fitting, others: worlds.others, columns: columns(100)) { id in
                        if let world = catalog.pack(id) {
                            TemplateWorldCard(pack: world, style: game.style, hero: game.pictures.isEmpty ? nil : game.members(.hero).first,
                                              isOn: world.id == game.pack?.id) { onPick(world.id) }
                        }
                    }
                }
            case "style":
                let looks = catalog.styles(for: game.play)
                TemplateQuestion(prompt) {
                    CreateFittingGrid(fitting: game.sorted("style", looks.map(\.id)).fitting, others: [], columns: columns(140)) { id in
                        if let look = looks.first(where: { $0.id == id }) {
                            TemplateLookCard(look: look, pack: game.pack, hero: game.members(.hero).first,
                                             isOn: look.id == game.style?.id) { onPick(look.id) }
                        }
                    }
                }
            default:
                if let question = catalog.question(id) {
                    if let role = CreateDraft.castRoles[id] {
                        castQuestion(question, role: role)
                    } else {
                        TemplateQuestion(prompt) {
                            TemplateOptionRow(
                                question: question, choices: catalog.choices(question, for: game.play),
                                shown: game.selection.shown(question, play: game.play, pack: game.pack, in: catalog).first,
                                summary: { game.summary(of: $0) }, onPick: onPick)
                        }
                    }
                }
            }
        }
    }

    private var prompt: String { game.catalog.prompt(id, or: "What would you like?") }

    /// A picture can be the place in any game.
    @ViewBuilder
    private var placeQuestion: some View {
        if game.catalog.allowed.places > 0 {
            TemplateQuestion("Play inside your own photo", detail: "Up to \(game.catalog.allowed.places).") {
                pictureGrid(.place)
            }
        }
    }

    @ViewBuilder
    private func castQuestion(_ question: TemplateCatalog.Question, role: CreateContentRole) -> some View {
        let choices = game.catalog.choices(question, for: game.play)
        let mine = game.members(role).contains { if case .picture = $0 { true } else { false } }
        // Pictures that have the part have it alone, except among friends.
        let shown: [String] = mine && !["meet", "trail"].contains(question.id) ? []
            : game.isFromIdea(question.id) ? []
            : game.selection.shown(question, play: game.play, pack: game.pack, in: game.catalog)
        let first = game.pictures.isEmpty ? shown : Array(shown.prefix(question.id == "catch" ? 1 : shown.count))
        if !game.pictures.isEmpty && CreateRecommender.offers(role, for: game.play, in: game.catalog) {
            TemplateQuestion(prompt, detail: role == .hero ? nil : "Your pictures, up to \(CreateRecommender.most(role, in: game.catalog)).") {
                pictureGrid(role)
            }
        }
        // The world's own cast comes first, unless their pictures say more.
        let ids = game.sorted(question.id, ownFirst(choices, question.id).map(\.id), keeping: first)
        TemplateQuestion(
            game.pictures.isEmpty ? prompt : ids.others.isEmpty ? "Or something ready-made" : "Or something that goes with your photos",
            detail: (question.max ?? 1) > 1 && (game.pictures.isEmpty || question.id != "catch")
                ? "Pick up to \(question.max ?? 1)." : nil
        ) {
            CreateFittingGrid(fitting: ids.fitting, others: ids.others, columns: columns(92)) { id in
                if let choice = choices.first(where: { $0.id == id }) {
                    TemplateCastCard(choice: choice, style: game.style, isOn: first.contains(choice.id),
                                     id: "create.\(question.id).\(choice.id)") { onPick(choice.id) }
                }
            }
        }
    }

    private func pictureGrid(_ role: CreateContentRole) -> some View {
        LazyVGrid(columns: columns(92), spacing: 10) {
            ForEach(Array(game.pictures.enumerated()), id: \.element.id) { index, picture in
                let isOn = game.recommendation.roles[picture.id] == role
                Button { onToggle(picture.id) } label: {
                    CreatePictureThumbnail(picture: picture, role: role)
                        .frame(height: 92)
                        .modifier(TemplateCardStyle(isOn: isOn))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(picture.name(as: role) ?? "Picture \(index + 1)")
                .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("create.\(role.rawValue).picture.\(index + 1)")
            }
        }
    }

    /// The world's own cast comes first, where a creator sees it.
    private func ownFirst(_ choices: [TemplateCatalog.Choice], _ question: String) -> [TemplateCatalog.Choice] {
        let own = game.pack?.art(for: question) ?? []
        return choices.filter { own.contains($0.art ?? "") } + choices.filter { !own.contains($0.art ?? "") }
    }

    private func columns(_ minimum: CGFloat) -> [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : minimum), spacing: 10, alignment: .top)]
    }
}

/// The frame every sheet on Create shares.
struct CreateSheetFrame<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content()
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ArcadePulseTheme.canvas)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("create.sheet.done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Asked right before the creator's pictures leave the device.
struct CreateConsentSheet: View {
    let count: Int
    let onAgree: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(count == 1 ? "Send your picture to make the game?" : "Send your \(count) pictures to make the game?")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                point("They are uploaded to the service that makes your game, and they show in it.")
                point("A video stays on your device. Only one still from it is sent.")
                point("Sharing the game with others is a separate step after you play.")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("create.sourceConsent.disclosure")
            Button(action: onAgree) {
                Text("I have permission to use them. Make my game")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ArcadePulseTheme.playGradient(),
                                in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("create.sourceConsent")
        }
    }

    private func point(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.shield")
            .font(.subheadline)
            .foregroundStyle(ArcadePulseTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
