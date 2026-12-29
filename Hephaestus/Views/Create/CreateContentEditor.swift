import SwiftUI

/// The creator's own story: notes about the characters, the beats in
/// order, and a mood. All optional, and kept as written.
struct CreateStoryEditor: View {
    @Binding var draft: CreateStoryDraft
    /// A picture can be the hero; without one the hero needs a name.
    let hasPictures: Bool
    /// What the game says by itself, with their own cast in it.
    var told: [String] = []
    /// Who the examples are about, and what that one likes and avoids.
    var hero = "Mochi"
    var likes = "fish"
    var avoids = "the vacuum"

    @FocusState private var focusedField: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your story shows in your game and its comic. Notes only help to make the game. AI fills in what you leave out.")
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if draft.beats.isEmpty && !told.isEmpty {
                section("Without a story of yours, it says") {
                    ForEach(told, id: \.self) { line in
                        Text("“\(line)”")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    addButton("Start from these", id: "create.story.useTold") {
                        draft.beats = told.map { CreateStoryBeat(text: CreateContentPolicy.bounded($0, max: CreateContentPolicy.maxBeat)) }
                    }
                }
            }

            if !hasPictures {
                section("Who is the hero?") {
                    field("For example: Mochi the cat", text: $draft.heroName, max: CreateContentPolicy.maxHeroName,
                          label: "Hero's name", id: "create.story.hero")
                }
            }

            section("Story, one moment at a time") {
                ForEach(Array(draft.beats.enumerated()), id: \.element.id) { index, beat in
                    row(remove: "Remove story beat \(index + 1)", id: "create.story.beat.\(index + 1)") {
                        draft.beats.removeAll { $0.id == beat.id }
                    } content: {
                        field(index == 0 ? "For example: \(hero) wakes up hungry." : "What happens next?",
                              text: beatText(beat.id), max: CreateContentPolicy.maxBeat,
                              label: "Story beat \(index + 1)", id: "create.story.beat.\(index + 1)")
                    }
                }
                if draft.beats.count < CreateContentPolicy.maxBeats {
                    addButton(draft.beats.isEmpty ? "Add a story beat" : "Add the next beat",
                              id: "create.story.addBeat") {
                        draft.beats.append(CreateStoryBeat())
                    }
                }
            }

            section("Notes about your characters") {
                ForEach(Array(draft.notes.enumerated()), id: \.element.id) { index, note in
                    row(remove: "Remove note \(index + 1)", id: "create.story.note.\(index + 1)") {
                        draft.notes.removeAll { $0.id == note.id }
                    } content: {
                        field("For example: \(hero) loves \(likes) but is scared of \(avoids).",
                              text: noteText(note.id), max: CreateContentPolicy.maxNote,
                              label: "Note \(index + 1)", id: "create.story.note.\(index + 1)")
                    }
                }
                if draft.notes.count < CreateContentPolicy.maxNotes {
                    addButton(draft.notes.isEmpty ? "Add a note" : "Add another note",
                              id: "create.story.addNote") {
                        draft.notes.append(CreateNote())
                    }
                }
            }

            section("Mood") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CreateContentMood.allCases) { mood in
                            let isOn = draft.mood == mood
                            Button {
                                // Tapping the chosen mood leaves it open again.
                                draft.mood = isOn ? nil : mood
                            } label: {
                                Text(mood.title)
                                    .font(.subheadline.weight(isOn ? .bold : .regular))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: ArcadePulseTheme.minimumTarget)
                            }
                            .buttonStyle(.bordered)
                            .tint(isOn ? ArcadePulseTheme.electricViolet : .secondary)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityIdentifier("create.story.mood.\(mood.rawValue)")
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    // Rows are found by id, so a removed row's field can never write into
    // the one that took its place.
    private func beatText(_ id: UUID) -> Binding<String> {
        Binding(
            get: { draft.beats.first { $0.id == id }?.text ?? "" },
            set: { newValue in
                guard let i = draft.beats.firstIndex(where: { $0.id == id }) else { return }
                draft.beats[i].text = newValue
            })
    }

    private func noteText(_ id: UUID) -> Binding<String> {
        Binding(
            get: { draft.notes.first { $0.id == id }?.text ?? "" },
            set: { newValue in
                guard let i = draft.notes.firstIndex(where: { $0.id == id }) else { return }
                draft.notes[i].text = newValue
            })
    }

    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
    }

    private func field(
        _ example: String, text: Binding<String>, max: Int, label: String, id: String
    ) -> some View {
        TextField(
            label, text: text,
            prompt: Text(example)
                .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)),
            axis: .vertical
        )
        .lineLimit(1...4)
        .submitLabel(.done)
        .focused($focusedField, equals: id)
        .modifier(ArcadePulseCreatePublishFieldStyle())
        .onChange(of: text.wrappedValue) { _, newValue in
            if newValue.contains(where: \.isNewline) {
                // Every field is one line in the game: Return is Done, and
                // pasted lines are joined.
                text.wrappedValue = CreateContentPolicy.bounded(
                    CreateContentPolicy.cleaned(newValue), max: max)
                focusedField = nil
                return
            }
            let bounded = CreateContentPolicy.bounded(newValue, max: max)
            if bounded != newValue { text.wrappedValue = bounded }
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func row<Content: View>(
        remove label: String, id: String, onRemove: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 4) {
            content()
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
                    .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(ArcadePulseTheme.textSecondary)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id + ".remove")
        }
    }

    private func addButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
        }
        .buttonStyle(.bordered)
        .tint(ArcadePulseTheme.electricViolet)
        .accessibilityIdentifier(id)
    }
}
