import SwiftUI

private struct HomeCreatorRequest: Identifiable {
    let id: String
}

private struct HomeComicEdit: Identifiable {
    let id: String
    let title: String
}

/// Home: a gallery of comics. A row of creator circles on top, then a wall
/// of covers, one per game. A cover opens the comic that tells the game's
/// story, with Play, like / comment / share / save under it. Discover keeps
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
    @State private var openComicID: String?
    /// The game the open comic belongs to, so a feed that reloads
    /// underneath can't empty the page.
    @State private var openedGame: FeedGame?
    @State private var editingComic: HomeComicEdit?
    /// Comments the viewer added or deleted here since the feed was loaded.
    @State private var commentChanges: [String: Int] = [:]
    /// Unread inbox rows; nil while signed out, or until the backend shows
    /// that it has an inbox. The button is there only when it leads somewhere.
    @State private var unreadActivity: Int?
    @State private var showsActivity = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var viewerID: String { BackendConfig.currentUserID }
    private var visibleGames: [FeedGame] { games.filter { !hiddenIDs.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    header
                    creatorRow
                    scopePicker
                    content
                }
                .frame(maxWidth: 1_100)
                .frame(maxWidth: .infinity)
            }
            .background(ArcadePulseTheme.canvas)
            .scrollContentBackground(.hidden)
            .refreshable {
                await load()
                await refreshActivityCount()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $openComicID) { comicPage($0) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshActivityCount() } }
            }
            .onChange(of: scope) { _, _ in Task { await load() } }
            .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
                unreadActivity = nil
                Task { await refreshActivityCount() }
                if !HomePostPolicy.scopes(signedIn: !viewerID.isEmpty).contains(scope) { scope = .forYou }
                Task { await load() }
            }
        }
        // On the stack itself: coming back from a comic doesn't load the
        // gallery again, and the rest also comes up over an open comic.
        .task { await load() }
        .task { await refreshActivityCount() }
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
        .sheet(item: $commentsGame) { game in
            CommentsSheet(game: game) { change in commentChanges[game.id, default: 0] += change }
        }
        .sheet(isPresented: $showsActivity) {
            ActivityInboxView { unread in unreadActivity = unread }
        }
        .sheet(item: $editingComic) { edit in
            PostedComicSheet(gameID: edit.id, title: edit.title) { Task { await load() } }
        }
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
        .preferredColorScheme(.dark)
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 0) {
            wordmark
            if let unreadActivity {
                ActivityInboxButton(unread: unreadActivity) { showsActivity = true }
                    .padding(.trailing, 10)
            }
        }
    }

    /// The app name across the top, which scrolls away like Instagram's.
    private var wordmark: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundStyle(LinearGradient(
                    colors: [ArcadePulseTheme.playOrange, ArcadePulseTheme.neonMagenta],
                    startPoint: .top, endPoint: .bottom))
            Text("Hephaestus")
                .font(.system(.title, design: .rounded).weight(.heavy))
                .foregroundStyle(ArcadePulseTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home.title")
    }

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
            LazyVGrid(columns: columns, alignment: .center, spacing: 22) {
                ForEach(Array(visibleGames.enumerated()), id: \.element.id) { position, game in
                    ComicCoverTile(game: game, likeCount: likeCount(game),
                                   position: position, isWatched: isGalleryWatched) {
                        openedGame = game
                        openComicID = game.id
                    }
                    .onAppear {
                        if game.id == visibleGames.last?.id { Task { await loadMore() } }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    /// Covers play only while nothing stands in front of them.
    private var isGalleryWatched: Bool {
        scenePhase == .active && openComicID == nil && playerRequest == nil && commentsGame == nil
            && reportingGame == nil && creatorRequest == nil && editingComic == nil && !showsActivity
    }

    /// Two covers side by side on iPhone, more on iPad, and one at the
    /// largest text sizes.
    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.adaptive(minimum: 280, maximum: 480), spacing: 14, alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 200 : 138, maximum: 280),
                         spacing: 14, alignment: .top)]
    }

    private func likeCount(_ game: FeedGame) -> Int? {
        HomePostPolicy.likeCount(served: game.likeCount, servedLiked: game.viewerLiked ?? false,
                                 nowLiked: likedIDs.contains(game.id))
    }

    @ViewBuilder
    private func comicPage(_ id: String) -> some View {
        if let game = games.first(where: { $0.id == id }) ?? openedGame {
            comicPage(game)
        }
    }

    private func comicPage(_ game: FeedGame) -> some View {
        let isMine = !viewerID.isEmpty && game.ownerID == viewerID
        return ScrollView {
            HomePostCard(
                game: game,
                isLiked: likedIDs.contains(game.id),
                isSaved: savedIDs.contains(game.id),
                isFollowing: followedIDs.contains(game.ownerID ?? ""),
                likeCount: likeCount(game),
                commentCount: HomePostPolicy.commentCount(
                    served: game.commentCount, change: commentChanges[game.id] ?? 0),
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
                onNotInterested: { notInterested(game) },
                onPlayOriginal: {
                    if let origin = game.remixOf {
                        play(gameID: origin.game_id, title: origin.title, posterURL: nil)
                    }
                },
                onEditComic: isMine ? { editingComic = HomeComicEdit(id: game.id, title: game.title) } : nil
            )
            // One readable column on iPad.
            .frame(maxWidth: 614)
            .frame(maxWidth: .infinity)
        }
        .background(ArcadePulseTheme.canvas)
        .scrollContentBackground(.hidden)
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("home.comic")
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
            commentChanges.removeAll()
            seedViewerState(from: response.games, replacing: true)
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = FeedErrorPresentation.message(for: error)
        }
        isLoading = false
    }

    /// Reads only the unread number. A backend without an inbox hides the
    /// button; a passing failure keeps what was last known.
    private func refreshActivityCount() async {
        let viewer = viewerID
        guard !viewer.isEmpty else {
            unreadActivity = nil
            return
        }
        do {
            let response = try await BackendAPI.shared.fetchActivity(limit: 1)
            guard viewer == viewerID else { return }
            unreadActivity = response.unread_count
        } catch {
            guard viewer == viewerID, ActivityInboxPolicy.meansUnsupported(error) else { return }
            unreadActivity = nil
        }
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
        play(gameID: game.id, title: game.title, posterURL: game.previewPosterURL)
    }

    private func play(gameID: String, title: String, posterURL: String?) {
        PlayerWebViewPool.prewarm(gameID: gameID)
        RecentGames.record(gameID: gameID, title: title)
        playerRequest = PixiPlayerRequest(gameID: gameID, title: title,
                                          tappedAt: Date(), posterURL: posterURL)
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
        openComicID = nil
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
