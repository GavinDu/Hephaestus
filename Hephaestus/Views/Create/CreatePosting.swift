import CryptoKit
import Foundation
import SwiftUI

// MARK: - Who sees a new game

/// Chosen before a game is made, so making it is the only step. Everyone,
/// unless its creator says otherwise.
enum CreateAudience: String, CaseIterable, Identifiable {
    case everyone, onlyMe

    var id: String { rawValue }
    var title: String { self == .everyone ? "Everyone" : "Only me" }
    var symbol: String { self == .everyone ? "globe" : "lock" }
}

/// The words around making and posting. The button says that it posts, since
/// nothing asks again afterwards.
enum CreatePostWords {
    static func makeButton(_ audience: CreateAudience, remix: Bool = false) -> String {
        let what = remix ? "my remix" : "my game"
        return audience == .everyone ? "Make and post \(what)" : "Make \(what)"
    }

    /// What a tap on the button makes public.
    static func makeNote(_ audience: CreateAudience, pictures: Int, remix: Bool = false) -> String {
        guard audience == .everyone else { return "Only you can see it. You can post it later." }
        if remix { return "It goes to Discover with a link to the original. Anyone can play and remix it." }
        let shown = switch pictures {
        case 0: "its comic"
        case 1: "a comic of your picture and words"
        default: "a comic of your \(pictures) pictures and words"
        }
        return "It goes to Discover with \(shown). Anyone can play and remix it."
    }

    static func making(_ audience: CreateAudience) -> String {
        audience == .everyone
            ? "It goes to Discover by itself when it's ready. You can leave this page."
            : "You'll find it in My Projects too."
    }

    static let outOfReach = "We can't reach the game maker right now. Your game goes on being made, and we keep looking."

    static func status(_ standing: GameStanding) -> String {
        switch standing {
        case .posted: "It's in Discover with its comic. Anyone can play it."
        case .waiting: PublishedPostWords.message(what: "game", waits: true)
        case .takenDown: "It was taken down after a check, so only you can see it."
        case .hidden: "You took it down. Only you can see it."
        case .notPosted: "Only you can see it."
        }
    }
}

/// Where a finished game stands with everyone else.
enum GameStanding: Equatable {
    /// `hidden` was posted once and taken back by its creator.
    case posted, waiting, takenDown, hidden, notPosted

    init(isPosted: Bool, visibility: String?, moderation: String?) {
        if !isPosted {
            self = .notPosted
        } else if moderation == "rejected" {
            self = .takenDown
        } else if visibility != "public" {
            self = .hidden
        } else if moderation == "pending" {
            self = .waiting
        } else {
            self = .posted
        }
    }
}

// MARK: - One tap, one game

/// Names each request to make a game. Sent again unchanged, after a lost
/// answer or a second tap, it keeps its name, and the backend answers with the
/// game it already made instead of making and posting another.
struct CreateRequestName {
    private var id = ""
    private var content = ""

    mutating func name(for body: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let digest = (try? encoder.encode(body)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        if id.isEmpty || digest == nil || digest != content {
            id = UUID().uuidString
            content = digest ?? ""
        }
        return id
    }

    /// The backend said how it ended, so the next one is a new game.
    mutating func finish() { self = CreateRequestName() }
}

/// Follows a game while it is made. The backend goes on by itself, and posts
/// it too, so a lost connection here is something to wait out, never a reason
/// to say that it failed.
@MainActor
enum GameMaking {
    enum End {
        case ready(GameDetail?)
        case failed(String)
        /// It can't be followed from here any more, for example signed out.
        case lost(String)
    }

    /// Whether asking again later can still get an answer.
    static func isPassing(_ error: Error) -> Bool {
        if case .badStatus(let status) = error as? APIError { return status == 429 || status >= 500 || status == -1 }
        return error is URLError
    }

    /// Nil when the page that asked is gone.
    static func follow(_ jobID: String, onStatus: (String) -> Void = { _ in },
                       onReach: (Bool) -> Void = { _ in }) async -> End? {
        var confirmed = false
        var wait = Duration.milliseconds(750)
        while !Task.isCancelled {
            try? await Task.sleep(for: wait)
            wait = .seconds(2)
            do {
                let job = try await BackendAPI.shared.fetchJob(id: jobID)
                guard !Task.isCancelled else { return nil }
                onReach(true)
                switch job.status {
                case "awaiting_confirm":
                    // Only a backend from before auto_confirm waits here.
                    if !confirmed {
                        try await BackendAPI.shared.confirmGame(id: job.game_id)
                        confirmed = true
                    }
                    onStatus(job.status)
                case "done":
                    let detail = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id)
                    return Task.isCancelled ? nil : .ready(detail)
                case "failed":
                    let detail = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id)
                    guard !Task.isCancelled else { return nil }
                    // A restart can fail the job of a game that was ready.
                    if detail?.status == "ready" { return .ready(detail) }
                    // A failed play check has its own words; the job's error
                    // text is never shown.
                    return .failed(PlayCheckPresentation.failureMessage(detail?.play_check)
                                   ?? CreateErrorPresentation.failedJobMessage())
                default:
                    onStatus(job.status)
                }
            } catch {
                guard !Task.isCancelled else { return nil }
                guard isPassing(error) else {
                    return .lost(CreateErrorPresentation.message(for: error, stage: confirmed ? .confirm : .poll))
                }
                onReach(false)
                wait = .seconds(4)
            }
        }
        return nil
    }
}

// MARK: - Choosing the audience

/// A small menu beside the note under Make. Leaving it alone posts the game.
struct CreateAudienceMenu: View {
    @Binding var audience: CreateAudience

    var body: some View {
        Menu {
            Picker("Who can see it", selection: $audience) {
                ForEach(CreateAudience.allCases) { choice in
                    Label(choice.title, systemImage: choice.symbol).tag(choice)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: audience.symbol)
                Text(audience.title)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ArcadePulseTheme.textPrimary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: ArcadePulseTheme.minimumTarget)
            .background(ArcadePulseTheme.raisedSurface, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel("Who can see it")
        .accessibilityValue(audience.title)
        .accessibilityIdentifier("create.audience")
    }
}

// MARK: - After it is made

/// Where a finished game stands, and everything its creator can still do
/// about it: nothing here has to be done.
struct MadeGamePost: View {
    let gameID: String
    let title: String
    var remixParentID: String?
    /// The line to post with a game that is still private.
    var idea = ""
    @State var game: GameDetail?
    var onOpenDiscover: (() -> Void)?
    /// Told after what others see has changed.
    var onChanged: () -> Void = {}

    @State private var isWorking = false
    @State private var message: String?
    @State private var editsComic = false
    @State private var editsPost = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let game {
                let standing = game.standing
                Label(CreatePostWords.status(standing), systemImage: symbol(standing))
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.post.status")
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("create.post.error")
                }
                actions(standing)
            } else {
                HStack(spacing: 10) {
                    if message == nil { ProgressView() }
                    Text(message ?? "Looking up where it stands…")
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                }
                if message != nil {
                    button("Try again", "arrow.clockwise", "create.post.reload") { await load() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isWorking)
        .task { if game == nil { await load() } }
        .sheet(isPresented: $editsComic) {
            PostedComicSheet(gameID: gameID, title: title, onChanged: onChanged)
        }
        .sheet(isPresented: $editsPost) {
            PostEditSheet(gameID: gameID) { changed in
                game = changed
                onChanged()
            }
        }
    }

    private func symbol(_ standing: GameStanding) -> String {
        switch standing {
        case .posted: "globe"
        case .waiting: "hourglass"
        case .takenDown, .hidden, .notPosted: "lock"
        }
    }

    @ViewBuilder
    private func actions(_ standing: GameStanding) -> some View {
        switch standing {
        case .posted, .waiting:
            if standing == .posted, let onOpenDiscover {
                button("See it in Discover", "sparkles.rectangle.stack", "create.post.discover") { onOpenDiscover() }
            }
            if standing == .posted, let link = HomeShareLink.url(for: gameID) {
                ShareLink(item: link) { label("Share", "paperplane") }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .accessibilityIdentifier("create.post.share")
            }
            button("Edit its comic", "book", "create.post.comic") { editsComic = true }
            button("Edit its words", "pencil", "create.post.words") { editsPost = true }
            button("Take it down", "lock", "create.post.takeDown") { await show(false) }
        case .hidden:
            button("Put it back in Discover", "globe", "create.post.putBack") { await show(true) }
        case .notPosted:
            Text(CreatePostWords.postNote(remix: remixParentID != nil))
                .font(.footnote)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            button("Post it", "paperplane.fill", "create.post.post") { await post() }
        case .takenDown:
            EmptyView()
        }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .frame(maxWidth: .infinity, minHeight: ArcadePulseTheme.minimumTarget)
    }

    private func button(_ title: String, _ symbol: String, _ id: String,
                        action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: { label(title, symbol) }
            .buttonStyle(.bordered)
            .tint(.white)
            .accessibilityIdentifier(id)
    }

    private func load() async {
        message = nil
        do {
            game = try await BackendAPI.shared.fetchGameDetail(id: gameID)
        } catch {
            guard !Task.isCancelled else { return }
            message = "Couldn't look up where it stands. Check your connection."
        }
    }

    /// A lost answer may have posted it all the same, so where it stands is
    /// always read back. The backend posts a game once.
    private func post() async {
        await change("It couldn't be posted. Try again.") {
            try await BackendAPI.shared.publishPost(
                gameID: gameID, remixParentID: remixParentID, idea: idea.isEmpty ? nil : idea)
        }
    }

    private func show(_ isPublic: Bool) async {
        await change(isPublic ? "It couldn't be put back. Try again." : "It couldn't be taken down. Try again.") {
            try await BackendAPI.shared.setVisibility(gameID: gameID, isPublic: isPublic)
        }
    }

    private func change(_ failure: String, _ work: () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        message = nil
        let before = game?.standing
        try? await work()
        if let now = try? await BackendAPI.shared.fetchGameDetail(id: gameID) { game = now }
        if game?.standing == before { message = failure } else { onChanged() }
    }
}

extension CreatePostWords {
    /// What posting a private game makes public.
    static func postNote(remix: Bool) -> String {
        remix ? "Posting puts it in Discover with a link to the original. Anyone can play and remix it."
            : "Posting puts it in Discover with a comic of your pictures and words. Anyone can play and remix it."
    }
}

// MARK: - Changing the words of a post

/// Everything written on a posted game's card, which nobody has to fill in.
struct PostEditSheet: View {
    let gameID: String
    let onSaved: (GameDetail) -> Void

    @State private var loaded = false
    @State private var idea = ""
    @State private var caption = ""
    @State private var topics = ""
    @State private var allowRemixes = true
    @State private var isSaving = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if loaded {
                    Section("Idea line") {
                        TextField("Your idea, in one line", text: $idea, axis: .vertical)
                            .lineLimit(1...4)
                            .onChange(of: idea) { _, new in
                                let bounded = CreateMakePolicy.bounded(new)
                                if bounded != new { idea = bounded }
                            }
                            .accessibilityIdentifier("post.edit.idea")
                    }
                    Section("Caption") {
                        TextField("Add a caption", text: $caption, axis: .vertical)
                            .lineLimit(1...6)
                            .accessibilityIdentifier("post.edit.caption")
                    }
                    Section("Topics") {
                        TextField("Separated by commas", text: $topics)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("post.edit.topics")
                    }
                    Section {
                        Toggle("Let others remix this game", isOn: $allowRemixes)
                            .accessibilityIdentifier("post.edit.allowRemixes")
                    }
                } else if message == nil {
                    ProgressView()
                }
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("post.edit.message")
                }
            }
            .scrollContentBackground(.hidden)
            .background(ArcadePulseTheme.canvas)
            .disabled(isSaving)
            .navigationTitle("Edit its words")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("post.edit.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(!loaded || isSaving)
                        .accessibilityIdentifier("post.edit.save")
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
        guard !loaded else { return }
        do {
            let game = try await BackendAPI.shared.fetchGameDetail(id: gameID)
            idea = game.idea ?? ""
            caption = game.caption ?? ""
            topics = (game.topics ?? []).joined(separator: ", ")
            allowRemixes = game.remix_allowed ?? false
            loaded = true
        } catch {
            guard !Task.isCancelled else { return }
            message = "Couldn't load its words. Close this and try again."
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            let list = topics.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            onSaved(try await BackendAPI.shared.editPost(
                gameID: gameID, idea: CreateMakePolicy.initialIdeaLine(typedIdea: idea),
                caption: caption, topics: list, allowRemixes: allowRemixes))
            dismiss()
        } catch APIError.badStatus(400) {
            message = "That's too long, or there are more than 10 topics. Shorten it and save again."
        } catch {
            message = "Your changes couldn't be saved. Check your connection and try again."
        }
    }
}
