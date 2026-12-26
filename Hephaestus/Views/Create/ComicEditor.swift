import SwiftUI

// MARK: - While posting a game

/// The choice on the publish form: off by default, and turning it on opens
/// the comic, so nobody shows a picture they haven't just looked at.
struct ComicPublishChoice: View {
    let gameID: String
    @Binding var draft: ComicDraft
    @Binding var isOn: Bool

    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Tell its story as a comic", isOn: $isOn)
                .font(.body.weight(.semibold))
                .accessibilityIdentifier("create.publish.comic")
                .onChange(of: isOn) { _, on in if on { isEditing = true } }
            Text(isOn
                 ? "Everyone will see the pictures and words you leave in it."
                 : "Show people your own pictures and words, and why you made it. Off, they stay private.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if isOn {
                Button { isEditing = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "book")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Choose pictures and words").font(.subheadline.weight(.semibold))
                            Text(ComicPolicy.choiceSummary(draft))
                                .font(.caption)
                                .foregroundStyle(ArcadePulseTheme.textSecondary)
                                .accessibilityIdentifier("create.publish.comic.summary")
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(ArcadePulseTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .frame(minHeight: ArcadePulseTheme.minimumTarget)
                    .background(ArcadePulseTheme.raisedSurface,
                                in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("create.publish.comic.edit")
            }
        }
        .sheet(isPresented: $isEditing) {
            NavigationStack {
                ComicEditor(gameID: gameID, title: draft.title ?? "Your game", draft: $draft)
                    .navigationTitle("Your comic")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isEditing = false }
                                .accessibilityIdentifier("comic.edit.done")
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }
}

// MARK: - For a game that is already posted

/// Makes, changes or takes down the comic of the author's own posted game.
struct PostedComicSheet: View {
    let gameID: String
    let title: String
    /// Told after something people see has changed.
    var onChanged: () -> Void = {}

    @State private var loaded: ComicDraft?
    @State private var draft: ComicDraft?
    @State private var loadError: String?
    @State private var message: String?
    @State private var isSending = false
    @State private var asksToTakeDown = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let current = draft {
                    ComicEditor(gameID: gameID, title: title,
                                draft: Binding(get: { draft ?? current }, set: { draft = $0 }))
                        .disabled(isSending)
                        .safeAreaInset(edge: .bottom, spacing: 0) { sendBar(current) }
                } else if let loadError {
                    ContentUnavailableView {
                        Label("No comic to edit", systemImage: "book.closed")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(ArcadePulseRecoveryButtonStyle())
                    }
                } else {
                    ProgressView("Opening your comic…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ArcadePulseTheme.canvas)
            .navigationTitle("Your comic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("comic.posted.close")
                }
                if let status = loaded?.status, ["pending", "approved", "rejected"].contains(status) {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Take down", role: .destructive) { asksToTakeDown = true }
                            .disabled(isSending)
                            .accessibilityIdentifier("comic.posted.takeDown")
                    }
                }
            }
            .confirmationDialog("Take your comic down?", isPresented: $asksToTakeDown, titleVisibility: .visible) {
                Button("Take it down", role: .destructive) { Task { await takeDown() } }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("Your pictures and words stop showing right away. The game stays posted.")
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func sendBar(_ current: ComicDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let line = message ?? ComicPolicy.statusLine(current.status) {
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("comic.posted.status")
            }
            Button { Task { await send() } } label: {
                Group {
                    if isSending { ProgressView() } else { Text("Send for review") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ArcadePulseRecoveryButtonStyle())
            .disabled(isSending || !canSend)
            .accessibilityHint("Everyone can see what you left in it once it's approved.")
            .accessibilityIdentifier("comic.posted.send")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(ArcadePulseTheme.canvas)
    }

    /// Sending the same comic again would only take it down for a review.
    private var canSend: Bool {
        guard let draft, draft.canSend else { return false }
        guard let loaded, ["pending", "approved"].contains(loaded.status) else { return true }
        return draft.differs(from: loaded)
    }

    private func load() async {
        loadError = nil
        do {
            let reply = try await BackendAPI.shared.fetchComicDraft(gameID: gameID)
            loaded = reply
            draft = reply
        } catch APIError.badStatus(404) {
            loadError = "Comics aren't ready for this game yet."
        } catch {
            loadError = FeedErrorPresentation.message(for: error)
        }
    }

    private func send() async {
        guard let sent = draft, canSend else { return }
        isSending = true
        defer { isSending = false }
        do {
            let status = try await BackendAPI.shared.saveComic(gameID: gameID, comic: sent.choice)
            draft?.status = status
            loaded = draft
            message = status == "approved"
                ? "People can see your comic now."
                : "Sent for review. Your comic shows once it's approved."
            onChanged()
        } catch let refused as ComicRejection {
            message = refused.message
        } catch {
            message = "Your comic couldn't be sent. Check your connection and try again."
        }
    }

    private func takeDown() async {
        isSending = true
        defer { isSending = false }
        do {
            try await BackendAPI.shared.removeComic(gameID: gameID)
            draft?.status = ""
            loaded?.status = ""
            message = "Your comic is down. People see the one made from your game."
            onChanged()
        } catch {
            message = "Your comic couldn't be taken down. Check your connection and try again."
        }
    }
}

// MARK: - The comic, panel by panel

/// Choosing what goes in: why they made it, then every picture and line
/// they gave, each of which can be left out, changed or moved. Preview shows
/// the page exactly as people will see it.
struct ComicEditor: View {
    let gameID: String
    let title: String
    @Binding var draft: ComicDraft

    private enum Page: String, CaseIterable, Identifiable {
        case choose = "Choose", preview = "Preview"
        var id: String { rawValue }
    }

    @State private var page: Page = .choose

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Your comic", selection: $page) {
                    ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("comic.edit.page")
                switch page {
                case .choose: choose
                case .preview: preview
                }
            }
            .frame(maxWidth: 614)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ArcadePulseTheme.canvas)
        .foregroundStyle(ArcadePulseTheme.textPrimary)
    }

    @ViewBuilder
    private var preview: some View {
        if !draft.preview.panels.isEmpty {
            ComicStrip(gameID: gameID, title: title, comic: draft.preview, creatorName: nil)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("comic.edit.preview")
        } else {
            Text("Leave at least one picture or line in to see your comic.")
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    @ViewBuilder
    private var choose: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Why did you make it?").font(.headline)
            field("What do you want people to feel or know?", text: $draft.why, most: draft.maxWhy, lines: 2...6)
                .accessibilityLabel("Why did you make it?")
                .accessibilityIdentifier("comic.edit.why")
        }
        Text(draft.hasTooMany ? ComicPolicy.choiceSummary(draft) : "Only what you leave on is shown.")
            .font(.subheadline)
            .foregroundStyle(ArcadePulseTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        ForEach($draft.items) { $item in
            let index = draft.items.firstIndex { $0.id == item.id } ?? 0
            row($item, number: index + 1, isFirst: index == 0, isLast: index == draft.items.count - 1)
        }
    }

    private func row(_ item: Binding<ComicDraft.Item>, number: Int, isFirst: Bool, isLast: Bool) -> some View {
        let value = item.wrappedValue
        let name = ComicPolicy.itemName(value)
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: item.isIncluded) {
                HStack(spacing: 12) {
                    if value.shown.hasPicture {
                        ComicPicture(panel: value.shown, gameID: gameID)
                            .frame(width: 76, height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .accessibilityHidden(true)
                    }
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityLabel("Panel \(number), \(name)")
            .accessibilityIdentifier("comic.edit.include.\(number)")
            if value.isIncluded {
                field(value.shown.hasPicture ? "What's happening here?" : "What happens?",
                      text: item.text, most: draft.maxText, lines: 1...4)
                    .accessibilityLabel("Words for panel \(number)")
                    .accessibilityIdentifier("comic.edit.text.\(number)")
                if value.writer == .helper {
                    Label("Added by the story helper. Change it and it's yours.", systemImage: "sparkles")
                        .font(.caption)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 4) {
                    if value.shown.hasPicture && value.line != nil {
                        Toggle(isOn: item.isSpeech) {
                            Label("Someone says it", systemImage: "bubble.left")
                                .font(.footnote.weight(.semibold))
                        }
                        .toggleStyle(.button)
                        .tint(.white)
                        .frame(minHeight: ArcadePulseTheme.minimumTarget)
                        .accessibilityIdentifier("comic.edit.speech.\(number)")
                    }
                    Spacer(minLength: 0)
                    moveButton("Move up", symbol: "arrow.up", number: number, isOff: isFirst) {
                        draft.move(value.id, by: -1)
                    }
                    moveButton("Move down", symbol: "arrow.down", number: number, isOff: isLast) {
                        draft.move(value.id, by: 1)
                    }
                }
            }
        }
        .padding(12)
        .background(ArcadePulseTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ArcadePulseTheme.subtleBorder, lineWidth: 1))
    }

    private func moveButton(_ label: String, symbol: String, number: Int, isOff: Bool,
                            action: @escaping () -> Void) -> some View {
        Button { withAnimation { action() } } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isOff ? 0.3 : 1)
        .disabled(isOff)
        .accessibilityLabel("\(label), panel \(number)")
    }

    private func field(_ prompt: String, text: Binding<String>, most: Int, lines: ClosedRange<Int>) -> some View {
        TextField(prompt, text: text,
                  prompt: Text(prompt).foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)),
                  axis: .vertical)
            .lineLimit(lines)
            .modifier(ArcadePulseCreatePublishFieldStyle())
            .onChange(of: text.wrappedValue) { _, new in
                if new.count > most { text.wrappedValue = String(new.prefix(most)) }
            }
    }
}
