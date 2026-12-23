import SwiftUI

/// One of the creator's pictures: what it is, what it does in the game,
/// and a way to take it out again.
struct CreatePictureCard: View {
    @Binding var picture: CreatePicture
    let number: Int
    /// Whether a role is still free (a game holds only so many of each).
    let canPick: (CreateContentRole) -> Bool
    let onPickRole: (CreateContentRole?) -> Void
    let onRemove: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Large text gets the full width under the picture.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                Image(uiImage: picture.uploadPreview)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("Picture \(number)")
                    .accessibilityIdentifier("create.picture.\(number).preview")
                VStack(alignment: .leading, spacing: 8) {
                    TextField(
                        "Who or what is this?",
                        text: $picture.caption,
                        prompt: Text("Who or what is this?")
                            .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity))
                    )
                    .submitLabel(.done)
                    .modifier(ArcadePulseCreatePublishFieldStyle())
                    .onChange(of: picture.caption) { _, newValue in
                        let bounded = CreateContentPolicy.bounded(newValue, max: CreateContentPolicy.maxCaption)
                        if bounded != newValue { picture.caption = bounded }
                    }
                    .accessibilityLabel("Picture \(number): who or what is this?")
                    .accessibilityHint("Optional. A name like my cat Mochi is kept in the game.")
                    .accessibilityIdentifier("create.picture.\(number).caption")
                    roleMenu
                }
            }
            if let note = picture.sourceNote {
                Label(note, systemImage: "film")
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if picture.cutout != nil {
                Toggle("Use just the subject, cut out of the background", isOn: $picture.usesCutout)
                    .font(.footnote)
                    .tint(ArcadePulseTheme.electricViolet)
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("create.picture.\(number).subjectCutout")
            }
            Button(role: .destructive, action: onRemove) {
                Label("Remove picture", systemImage: "trash")
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(ArcadePulseTheme.textSecondary)
            .accessibilityLabel("Remove picture \(number)")
            .accessibilityIdentifier("create.picture.\(number).remove")
        }
        .padding(12)
        .background(ArcadePulseTheme.surface,
                    in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var roleMenu: some View {
        Menu {
            Button("Decide for me") { onPickRole(nil) }
            ForEach(CreateContentRole.allCases) { role in
                Button(role.title) { onPickRole(role) }
                    .disabled(!canPick(role))
            }
        } label: {
            HStack(spacing: 6) {
                Text("Role: \(picture.role?.title ?? "Decide for me")")
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(minHeight: ArcadePulseTheme.minimumTarget)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Role of picture \(number)")
        .accessibilityValue(picture.role?.title ?? "Decide for me")
        .accessibilityIdentifier("create.picture.\(number).role")
    }
}

/// The creator's own story: notes about the characters, the beats in
/// order, a title and a mood. All optional, and kept as written.
struct CreateStoryEditor: View {
    @Binding var draft: CreateStoryDraft
    /// A picture can be the hero; without one the hero needs a name.
    let hasPictures: Bool

    @FocusState private var focusedField: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What you write here stays in your game. AI fills in what you leave out and connects your story.")
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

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
                        field(index == 0 ? "For example: Mochi wakes up hungry." : "What happens next?",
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
                        field("For example: Mochi loves fish but is scared of the vacuum.",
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

            section("Title") {
                field("For example: Mochi's Breakfast", text: $draft.title, max: CreateContentPolicy.maxTitle,
                      label: "Game title", id: "create.story.title")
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
