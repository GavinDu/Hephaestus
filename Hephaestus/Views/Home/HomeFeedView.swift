import SwiftUI

private struct HomeCreatorRequest: Identifiable {
    let id: String
}

/// Home: an Instagram-style feed of playable games. A row of creator
/// circles on top, then one post per game you scroll through, each with
/// the creator, the poster (tap to play, double-tap to like), like /
/// comment / share / save, the likes line and the caption. Discover keeps
/// the full-screen one-game-at-a-time feed.
struct HomeFeedView: View {
    var onOpenProfile: (() -> Void)?

    @State private var scope: SocialFeedScope = .forYou
    @State private var games: [FeedGame] = []
    @State private var nextCursor: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var likedIDs = Set<String>()
    @State private var savedIDs = Set<String>()
    @State private var followedIDs = Set<String>()
    @State private var hiddenIDs = Set<String>()
    @State private var pending = Set<String>()
    @State private var actionError: String?
    @State private var loadGeneration = 0
    @State private var playerRequest: PixiPlayerRequest?
    @State private var commentsGame: FeedGame?
    @State private var reportingGame: FeedGame?
    @State private var creatorRequest: HomeCreatorRequest?
    @State private var openProfileAfterCreatorDismiss = false

    private var viewerID: String { BackendConfig.currentUserID }
    private var visibleGames: [FeedGame] { games.filter { !hiddenIDs.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    creatorRow
                    scopePicker
                    content
                }
                // One readable column on iPad, like Instagram's.
                .frame(maxWidth: 614)
                .frame(maxWidth: .infinity)
            }
            .background(ArcadePulseTheme.canvas)
            .scrollContentBackground(.hidden)
            .refreshable { await load() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(LinearGradient(
                                colors: [ArcadePulseTheme.playOrange, ArcadePulseTheme.neonMagenta],
                                startPoint: .top, endPoint: .bottom))
                        Text("Hephaestus")
                            .font(.system(.title2, design: .rounded).weight(.heavy))
                            .foregroundStyle(ArcadePulseTheme.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home.title")
                }
            }
            .toolbarBackground(ArcadePulseTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .onChange(of: scope) { _, _ in Task { await load() } }
            .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
                if !HomePostPolicy.scopes(signedIn: !viewerID.isEmpty).contains(scope) { scope = .forYou }
                Task { await load() }
            }
            .alert("Couldn't update this post", isPresented: Binding(
                get: { actionError != nil }, set: { if !$0 { actionError = nil } }
            )) {
                Button("OK", role: .cancel) { actionError = nil }
            } message: {
                Text(actionError ?? "Try again.")
            }
            .fullScreenCover(item: $playerRequest) { request in
                PixiPlayerSheet(gameID: request.gameID, title: request.title,
                                holdPosterURL: request.posterURL, tappedAt: request.tappedAt)
            }
            .sheet(item: $commentsGame) { game in CommentsSheet(game: game) }
            .sheet(item: $reportingGame) { game in ReportGameSheet(game: game) }
            .sheet(item: $creatorRequest, onDismiss: {
                if openProfileAfterCreatorDismiss {
                    openProfileAfterCreatorDismiss = false
                    onOpenProfile?()
                }
            }) { request in
                CreatorProfileSheet(creatorID: request.id, onRequestSignIn: onOpenProfile == nil ? nil : {
                    openProfileAfterCreatorDismiss = true
                    creatorRequest = nil
                })
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Sections

    @ViewBuilder
    private var creatorRow: some View {
        let bubbles = HomePostPolicy.creatorBubbles(visibleGames, viewerID: viewerID)
        if !bubbles.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(bubbles) { bubble in
                        Button { creatorRequest = HomeCreatorRequest(id: bubble.id) } label: {
                            VStack(spacing: 6) {
                                HomeAvatar(name: bubble.name, avatarURL: bubble.avatarURL, size: 62, ringed: true)
                                Text(bubble.name)
                                    .font(.caption)
                                    .foregroundStyle(ArcadePulseTheme.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 74)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("View profile for \(bubble.name)")
                        .accessibilityIdentifier("home.creator.\(bubble.id)")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .accessibilityIdentifier("home.creators")
            Divider().overlay(ArcadePulseTheme.subtleBorder)
        }
    }

    @ViewBuilder
    private var scopePicker: some View {
        let scopes = HomePostPolicy.scopes(signedIn: !viewerID.isEmpty)
        if scopes.count > 1 {
            Picker("Home feed", selection: $scope) {
                ForEach(scopes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .accessibilityIdentifier("home.scope")
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && games.isEmpty {
            ProgressView("Loading your feed…")
                .tint(ArcadePulseTheme.textPrimary)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 280)
                .accessibilityIdentifier("home.loading")
        } else if let errorMessage, games.isEmpty {
            VStack(spacing: 14) {
                Label(errorMessage, systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await load() }
                } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                        .frame(minWidth: 160, minHeight: 48)
                }
                .buttonStyle(ArcadePulseRecoveryButtonStyle())
                .accessibilityIdentifier("home.retry")
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 280)
            .accessibilityIdentifier("home.error")
        } else if visibleGames.isEmpty {
            let title: String = scope == .following ? "No posts from people you follow" : "No games yet"
            let hint: String = scope == .following
                ? "Follow creators from For You to see their games here."
                : "New games will show up here."
            ContentUnavailableView(title, systemImage: "gamecontroller", description: Text(hint))
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .frame(minHeight: 280)
                .accessibilityIdentifier("home.empty")
        } else {
            ForEach(visibleGames) { game in
                HomePostCard(
                    game: game,
                    isLiked: likedIDs.contains(game.id),
                    isSaved: savedIDs.contains(game.id),
                    isFollowing: followedIDs.contains(game.ownerID ?? ""),
                    likeCount: HomePostPolicy.likeCount(
                        served: game.likeCount, servedLiked: game.viewerLiked ?? false,
                        nowLiked: likedIDs.contains(game.id)),
                    viewerID: viewerID,
                    onPlay: { play(game) },
                    onToggleLike: { toggleLike(game) },
                    onToggleSave: { toggleSave(game) },
                    onFollow: { follow(game) },
                    onComments: { commentsGame = game },
                    onCreator: {
                        if let owner = game.ownerID, !owner.isEmpty {
                            creatorRequest = HomeCreatorRequest(id: owner)
                        }
                    },
                    onReport: { reportingGame = game },
                    onNotInterested: { notInterested(game) }
                )
                .onAppear {
                    if game.id == visibleGames.last?.id { Task { await loadMore() } }
                }
                Divider().overlay(ArcadePulseTheme.subtleBorder)
            }
            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    // MARK: Data

    private func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        do {
            let response = try await BackendAPI.shared.fetchFeed(scope: scope)
            guard generation == loadGeneration else { return }
            games = response.games
            nextCursor = response.next_cursor
            hiddenIDs.removeAll()
            seedViewerState(from: response.games, replacing: true)
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = FeedErrorPresentation.message(for: error)
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor, !cursor.isEmpty else { return }
        let generation = loadGeneration
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let response = try? await BackendAPI.shared.fetchFeed(scope: scope, cursor: cursor),
              generation == loadGeneration else { return }
        let known = Set(games.map(\.id))
        let fresh = response.games.filter { !known.contains($0.id) }
        games.append(contentsOf: fresh)
        nextCursor = response.next_cursor
        seedViewerState(from: fresh, replacing: false)
    }

    private func seedViewerState(from loaded: [FeedGame], replacing: Bool) {
        if replacing {
            likedIDs.removeAll(); savedIDs.removeAll(); followedIDs.removeAll()
        }
        for game in loaded {
            if game.viewerLiked == true { likedIDs.insert(game.id) }
            if game.viewerSaved == true { savedIDs.insert(game.id) }
            if game.viewerFollowing == true, let owner = game.ownerID { followedIDs.insert(owner) }
        }
    }

    // MARK: Actions

    private func play(_ game: FeedGame) {
        PlayerWebViewPool.prewarm(gameID: game.id)
        RecentGames.record(gameID: game.id, title: game.title)
        playerRequest = PixiPlayerRequest(gameID: game.id, title: game.title,
                                          tappedAt: Date(), posterURL: game.previewPosterURL)
    }

    /// Social writes need an account; a guest is sent to Profile to sign in.
    private func requireAccount() -> Bool {
        guard viewerID.isEmpty else { return true }
        if let onOpenProfile { onOpenProfile() } else { actionError = "Sign in from Profile to like, save and follow." }
        return false
    }

    private func toggleLike(_ game: FeedGame) {
        guard requireAccount(), pending.insert("like:" + game.id).inserted else { return }
        let shouldLike = !likedIDs.contains(game.id)
        if shouldLike { likedIDs.insert(game.id) } else { likedIDs.remove(game.id) }
        Task {
            defer { pending.remove("like:" + game.id) }
            do {
                try await BackendAPI.shared.setReaction(game.id, reaction: shouldLike ? "like" : nil)
            } catch {
                if shouldLike { likedIDs.remove(game.id) } else { likedIDs.insert(game.id) }
                actionError = FeedSocialErrorPresentation.message(action: "Liking this game", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }

    private func toggleSave(_ game: FeedGame) {
        guard requireAccount(), pending.insert("save:" + game.id).inserted else { return }
        let shouldSave = !savedIDs.contains(game.id)
        if shouldSave { savedIDs.insert(game.id) } else { savedIDs.remove(game.id) }
        Task {
            defer { pending.remove("save:" + game.id) }
            do {
                try await BackendAPI.shared.setSaved(game.id, saved: shouldSave)
            } catch {
                if shouldSave { savedIDs.remove(game.id) } else { savedIDs.insert(game.id) }
                actionError = FeedSocialErrorPresentation.message(action: "Saving this game", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }

    private func follow(_ game: FeedGame) {
        guard let owner = game.ownerID, !owner.isEmpty, requireAccount(),
              pending.insert("follow:" + owner).inserted else { return }
        Task {
            defer { pending.remove("follow:" + owner) }
            do {
                try await BackendAPI.shared.setFollowing(owner, following: true)
                followedIDs.insert(owner)
            } catch {
                actionError = FeedSocialErrorPresentation.message(action: "Following this creator", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }

    private func notInterested(_ game: FeedGame) {
        guard requireAccount() else { return }
        hiddenIDs.insert(game.id)
        Task {
            do {
                try await BackendAPI.shared.markNotInterested(gameID: game.id)
            } catch {
                hiddenIDs.remove(game.id)
                actionError = FeedSocialErrorPresentation.message(action: "Hiding this game", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }
}
