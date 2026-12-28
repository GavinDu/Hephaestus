import SwiftUI

/// The signed-in creator's own page inside Profile: their public name,
/// counts and published games. Shown only with a session, so the
/// signed-out Profile keeps Account first.
struct MyProfileSection: View {
    let viewerID: String

    @State private var myProfile: MyProfile?
    @State private var creator: CreatorProfile?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var isEditingName = false
    @State private var playerRequest: PixiPlayerRequest?

    static let maximumListedGames = 10

    private var shownName: String? {
        myProfile?.chosenName ?? DisplayNamePolicy.normalized(creator?.display_name ?? "")
    }

    var body: some View {
        Section {
            identityRow
            if let creator {
                metricsRow(creator)
                if creator.posts.isEmpty {
                    Text("No published games yet. Make one in Create; it appears here as soon as you publish it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile.me.emptyGames")
                } else {
                    ForEach(creator.posts.prefix(Self.maximumListedGames)) { game in
                        gameRow(game)
                    }
                }
            } else if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading your profile…").foregroundStyle(.secondary)
                }
            } else if let loadError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(loadError)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile.me.error")
                    Button("Try again") { Task { await load() } }
                        .accessibilityIdentifier("profile.me.retry")
                }
            }
        } header: {
            Text("Your creator profile")
        } footer: {
            Text("Games you haven't published are in My Projects, under Create.")
        }
        .task(id: viewerID) { await load() }
        .sheet(isPresented: $isEditingName) {
            EditDisplayNameSheet(current: shownName) { updated in
                myProfile = updated
                CreatorNameDirectory.shared.remember(
                    userID: updated.user_id, displayName: updated.display_name)
            }
        }
        .fullScreenCover(item: $playerRequest) { req in
            PixiPlayerSheet(gameID: req.gameID, title: req.title)
        }
    }

    private var identityRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(ArcadePulseTheme.electricViolet)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(shownName ?? "Add your name")
                    .font(.headline)
                    .foregroundStyle(shownName == nil ? Color.secondary : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("profile.me.name")
                Text("Shown on your games and comments")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(shownName == nil ? "Add" : "Edit") { isEditingName = true }
                .buttonStyle(.bordered)
                .accessibilityLabel(shownName == nil ? "Add your name" : "Edit your name")
                .accessibilityIdentifier("profile.me.editName")
        }
    }

    private func metricsRow(_ creator: CreatorProfile) -> some View {
        HStack(spacing: 8) {
            metric("Games", creator.post_count)
            metric("Followers", creator.follower_count)
            metric("Following", creator.following_count)
        }
        .accessibilityIdentifier("profile.me.metrics")
    }

    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func gameRow(_ game: FeedGame) -> some View {
        Button {
            playerRequest = PixiPlayerRequest(gameID: game.id, title: game.title)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(ArcadePulseTheme.playOrange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                    if let likes = game.likeCount {
                        Text(likes == 1 ? "1 like" : "\(likes) likes")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityLabel("Play \(game.title)")
        .accessibilityIdentifier("profile.me.game")
    }

    private func load() async {
        let viewer = viewerID
        guard !viewer.isEmpty else { return }
        isLoading = true
        loadError = nil
        defer { if viewer == viewerID { isLoading = false } }
        let name = try? await BackendAPI.shared.fetchMyProfile()
        let creatorResult: Result<CreatorProfile, Error>
        do {
            creatorResult = .success(try await BackendAPI.shared.fetchCreatorProfile(id: viewer))
        } catch {
            creatorResult = .failure(error)
        }
        guard !Task.isCancelled, viewer == viewerID,
              viewer == BackendConfig.currentUserID else { return }
        if let name { myProfile = name }
        switch creatorResult {
        case .success(let profile):
            creator = profile
        case .failure(let error):
            creator = nil
            loadError = MyProfileLoadPolicy.message(for: error)
        }
    }
}

/// Words for a profile read that failed.
enum MyProfileLoadPolicy {
    static func message(for error: Error) -> String {
        if let api = error as? APIError, case let .badStatus(status) = api, status == 401 {
            return "Your session has expired. Sign out and sign in again."
        }
        if let network = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost].contains(network.code) {
            return "You're offline. Reconnect and try again."
        }
        return "Your profile isn't available right now."
    }
}

/// Sets the public name on the signed-in account.
struct EditDisplayNameSheet: View {
    let current: String?
    let onSaved: (MyProfile) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(current: String?, onSaved: @escaping (MyProfile) -> Void) {
        self.current = current
        self.onSaved = onSaved
        _draft = State(initialValue: current ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $draft)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { Task { await save() } }
                        .accessibilityIdentifier("profile.name.field")
                } footer: {
                    Text("Everyone can see this name on your games, your creator page and your comments. Up to \(DisplayNamePolicy.maximumCharacters) characters.")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("profile.name.error")
                    }
                }
            }
            .navigationTitle("Your name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(!DisplayNamePolicy.canSave(
                                draft: draft, current: current, isSaving: isSaving))
                            .accessibilityIdentifier("profile.name.save")
                    }
                }
            }
        }
    }

    private func save() async {
        guard DisplayNamePolicy.canSave(draft: draft, current: current, isSaving: isSaving) else {
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let updated = try await BackendAPI.shared.updateMyProfile(displayName: draft)
            onSaved(updated)
            dismiss()
        } catch {
            errorMessage = DisplayNamePolicy.saveErrorMessage(for: error)
        }
    }
}
