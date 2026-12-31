import SwiftUI

/// Whole games made of what the creator added: a few to choose from, and
/// Feel lucky for another one.
struct CreateSuggestionRow: View {
    let suggestions: [CreateSuggestion]
    /// The game on the page.
    let current: CreateGame
    let isLucky: Bool
    let onChoose: (CreateSuggestion) -> Void
    let onLucky: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let header = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            header {
                Text(current.pictures.isEmpty ? "Ideas from your words" : "Ideas from your photos")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("create.ideas")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onLucky) {
                    Label("Feel lucky", systemImage: "dice.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(minHeight: ArcadePulseTheme.minimumTarget)
                        .background(ArcadePulseTheme.playGradient(), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes to another whole game that fits. Your photos and words stay.")
                .accessibilityIdentifier("create.lucky")
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) { cards }
            } else {
                ScrollViewReader { row in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) { cards }
                    }
                    // Another tap shows its game first, wherever the row was.
                    .onChange(of: current.selection) {
                        if isLucky { withAnimation(.snappy) { row.scrollTo(Self.lucky, anchor: .leading) } }
                    }
                }
            }
        }
    }

    private static let lucky = "lucky"

    @ViewBuilder private var cards: some View {
        if isLucky {
            CreateSuggestionCard(game: current, isOn: true, name: Self.lucky) {}
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 212)
                .id(Self.lucky)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
        ForEach(suggestions) { suggestion in
            let isOn = !isLucky && suggestion.game.selection == current.selection
                && suggestion.game.recommendation.roles == current.recommendation.roles && suggestion.game.plot?.id == current.plot?.id
            CreateSuggestionCard(game: suggestion.game, isOn: isOn, name: "\(suggestion.id + 1)") { onChoose(suggestion) }
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 212)
        }
    }
}

/// One suggested game: its place and cast, its name and what happens in it.
private struct CreateSuggestionCard: View {
    let game: CreateGame
    let isOn: Bool
    /// "1", "2", "3", or "lucky" for the one that Feel lucky brought.
    let name: String
    let action: () -> Void

    var body: some View {
        let title = game.suggestedTitle ?? game.play?.name ?? ""
        let pitch = game.pitch ?? game.play?.summary ?? ""
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    CreateCastPicture(member: game.members(.goodie).first, style: game.style, size: 34)
                        .offset(x: -66, y: -14)
                    CreateCastPicture(member: game.members(.hazard).first, style: game.style, size: 34)
                        .offset(x: 66, y: -14)
                    CreateCastPicture(member: game.members(.hero).first, style: game.style, size: 64)
                        .offset(y: 10)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 96)
                .background { CreateGameScene(game: game) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if name == "lucky" {
                        Image(systemName: "dice.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(5)
                            .background(ArcadePulseTheme.playGradient(), in: Circle())
                            .padding(5)
                    }
                }
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(pitch)
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .lineLimit(4)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 208, alignment: .topLeading)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(pitch)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.idea.\(name)")
    }
}

/// Where a game happens: the creator's photo of a place, or the world's
/// painted scene.
struct CreateGameScene: View {
    let game: CreateGame

    var body: some View {
        if case .picture(_, let image, _, _, _)? = game.members(.place).first {
            Color.clear
                .overlay { Image(uiImage: image).resizable().scaledToFill() }
                .overlay { Color.black.opacity(0.12) }
                .clipped()
        } else {
            TemplateScene(pack: game.pack, style: game.style, sink: 0.09)
        }
    }
}

/// Answers in a grid. The ones that go with what the creator added are
/// shown, and the rest wait behind a button.
struct CreateFittingGrid<Card: View>: View {
    let fitting: [String]
    let others: [String]
    let columns: [GridItem]
    @ViewBuilder let card: (String) -> Card

    @State private var showsOthers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(fitting, id: \.self) { card($0) }
            }
            if !others.isEmpty {
                Button { showsOthers.toggle() } label: {
                    HStack {
                        Text(showsOthers ? "Show fewer" : "Show \(others.count) more")
                        Image(systemName: showsOthers ? "chevron.up" : "chevron.down")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("They go less well with what you added.")
                .accessibilityIdentifier("create.sheet.others")
                if showsOthers {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(others, id: \.self) { card($0) }
                    }
                }
            }
        }
    }
}
