import SwiftUI

private struct HomeCreatorRequest: Identifiable {
    let id: String
}

private struct HomeComicEdit: Identifiable {
    let id: String
    let title: String
}

private struct HomePostEdit: Identifiable {
    let id: String
}

/// A finished run the server checked, and the game it was played in.
private struct FinishedRun: Identifiable {
    let game: FeedGame
    let result: VerifiedRunResult
    var id: String { result.runID }
}

/// Asks before blocking a creator. An alert, and on the scrolling page
/// itself: from the stack around it, a confirmation dialog never came up on
/// iPad.
private struct BlockQuestion: ViewModifier {
    @Binding var game: FeedGame?
    let onBlock: (FeedGame) -> Void

    func body(content: Content) -> some View {
        content
            .alert("Block this creator?", isPresented: Binding(
                get: { game != nil }, set: { if !$0 { game = nil } }
            ), presenting: game) { game in
                Button("Block creator", role: .destructive) { onBlock(game) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("You won't see their games, and they won't see yours.")
            }
    }
}

/// Discover, the app's first tab: a feed of comics, one game after another.
/// A row of creator circles on top, with search and the creator directory
/// above it, then a card per game: its moving cover, with Play, like /
/// comment / share / save and a menu right there. A cover opens the comic
/// that tells the game's whole story.
struct DiscoverView: View {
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
    @State private var editingPost: HomePostEdit?
    /// Comments the viewer added or deleted here since the feed was loaded.
    @State private var commentChanges: [String: Int] = [:]
    /// Unread inbox rows; nil while signed out, or until the backend shows
    /// that it has an inbox. The button is there only when it leads somewhere.
    @State private var unreadActivity: Int?
    @State private var showsActivity = false
    @State private var showsSearch = false
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var showsCreators = false
    @State private var nestedSignInGate = CreatorNestedGuestSignInGate()
    @State private var showsPreferences = false
    @State private var mutedTopics = Set<String>()
    @State private var remixGame: FeedGame?
    @State private var blockingGame: FeedGame?
    @State private var finishedRun: FinishedRun?
    @State private var gameToPlayNext: FeedGame?
    /// Covers already counted as seen since the feed was loaded.
    @State private var seenIDs = Set<String>()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var viewerID: String { BackendConfig.currentUserID }
    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var visibleGames: [FeedGame] {
        games.filter { !hiddenIDs.contains($0.id) && HomePostPolicy.matches($0, query: query) }
    }

    var body: some View {
        // In three steps, because the compiler gives up on one long chain.
        feedSheets(on: postSheets(on: feed))
            .preferredColorScheme(.dark)
    }

    private var feed: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    header
                    searchField
                    if query.isEmpty {
                        creatorRow
                        scopePicker
                    }
                    content
                }
                .frame(maxWidth: 1_100)
                .frame(maxWidth: .infinity)
            }
            .background(ArcadePulseTheme.canvas)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .task(id: query) { await lookFurther() }
            .refreshable {
                await load()
                await refreshActivityCount()
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay { statusBarGround }
            .modifier(asksBeforeBlocking(onComicPage: false))
            .navigationDestination(item: $openComicID) { comicPage($0) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshActivityCount() } }
            }
            .onChange(of: scope) { _, _ in Task { await load() } }
            .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
                unreadActivity = nil
                mutedTopics.removeAll()
                finishedRun = nil
                Task { await refreshActivityCount() }
                if !HomePostPolicy.scopes(signedIn: !viewerID.isEmpty).contains(scope) { scope = .forYou }
                Task { await load() }
            }
        }
        // On the stack itself: coming back from a comic doesn't load the
        // feed again, and the rest also comes up over an open comic.
        .task { await load() }
        .task { await refreshActivityCount() }
    }

    /// What opens for one game.
    private func postSheets(on content: some View) -> some View {
        content
        .alert("Couldn't update this post", isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "Try again.")
        }
        .fullScreenCover(item: $playerRequest) { request in
            PixiPlayerSheet(gameID: request.gameID, title: request.title,
                            holdPosterURL: request.posterURL, tappedAt: request.tappedAt, onFinish: { result in
                if let game = games.first(where: { $0.id == request.gameID }) {
                    finishedRun = FinishedRun(game: game, result: result)
                }
            })
        }
        .sheet(item: $finishedRun, onDismiss: {
            if let game = gameToPlayNext {
                gameToPlayNext = nil
                play(game)
            }
        }) { run in
            let next = HomePostPolicy.game(after: run.game.id, in: visibleGames)
            PlayerResultSheet(
                game: run.game, result: run.result, isLiked: likedIDs.contains(run.game.id),
                onPlayAgain: { gameToPlayNext = run.game },
                onNextGame: next.map { game in { gameToPlayNext = game } },
                onToggleLike: { toggleLike(run.game) })
        }
        .sheet(item: $remixGame) { game in RemixSheet(parent: game) }
        .sheet(item: $commentsGame) { game in
            CommentsSheet(game: game) { change in commentChanges[game.id, default: 0] += change }
        }
        .sheet(item: $editingComic) { edit in
            PostedComicSheet(gameID: edit.id, title: edit.title) { Task { await load() } }
        }
        .sheet(item: $editingPost) { edit in
            PostEditSheet(gameID: edit.id) { _ in Task { await load() } }
        }
        .sheet(item: $reportingGame) { game in ReportGameSheet(game: game) }
    }

    /// What opens from the header, and a creator's profile.
    private func feedSheets(on content: some View) -> some View {
        content
        .sheet(isPresented: $showsActivity) {
            ActivityInboxView { unread in unreadActivity = unread }
        }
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
        .sheet(isPresented: $showsPreferences) {
            FeedPreferencesSheet(
                availableTopics: FeedPreferenceTopicPolicy.availableTopics(
                    feedTopics: games.compactMap(\.topics), mutedTopics: mutedTopics),
                selectedTopics: mutedTopics,
                onSave: { topics in await saveMutedTopics(topics) },
                onReset: { await resetPreferences() })
        }
        .sheet(isPresented: $showsCreators, onDismiss: {
            if nestedSignInGate.consumeAfterDirectoryDismiss() { onOpenProfile?() }
        }) {
            CreatorDiscoverySheet(
                onDone: {
                    nestedSignInGate.cancelForNormalDone()
                    showsCreators = false
                },
                onRequestSignIn: onOpenProfile == nil ? nil : {
                    if nestedSignInGate.requestAfterInnerCreatorDismiss() { showsCreators = false }
                })
        }
    }

    /// Without a navigation bar the feed would scroll under the clock and
    /// the battery, so they keep plain ground of their own.
    private var statusBarGround: some View {
        GeometryReader { page in
            ArcadePulseTheme.canvas
                .frame(height: page.safeAreaInsets.top)
                .offset(y: -page.safeAreaInsets.top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Sections

    private var header: some View {
        // At the largest text sizes the name needs the whole row.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            wordmark
            HStack(spacing: 0) {
                Button(action: toggleSearch) { headerIcon("magnifyingglass") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsSearch ? "Close search" : "Search games")
                    .accessibilityIdentifier("discover.search")
                if let unreadActivity {
                    ActivityInboxButton(unread: unreadActivity) { showsActivity = true }
                }
                Menu {
                    Button { showsCreators = true } label: {
                        Label("Find creators", systemImage: "person.2")
                    }
                    .accessibilityIdentifier("discover.creators")
                    Button { Task { await openPreferences() } } label: {
                        Label("Feed preferences", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("discover.preferences")
                } label: {
                    headerIcon("ellipsis")
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("discover.more")
            }
            .padding(.trailing, 6)
        }
    }

    private func headerIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title2.weight(.semibold))
            .foregroundStyle(ArcadePulseTheme.textPrimary)
            .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var searchField: some View {
        if showsSearch {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityHidden(true)
                TextField("Games, creators or topics", text: $searchText)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(ArcadePulseTheme.textPrimary)
                    .frame(minHeight: ArcadePulseTheme.minimumTarget)
                    .accessibilityIdentifier("discover.search.field")
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                            .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                    .accessibilityIdentifier("discover.search.clear")
                }
            }
            .padding(.leading, 12)
            .background(ArcadePulseTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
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
            Picker("Whose games", selection: $scope) {
                ForEach(scopes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 2)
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
            // Or its name replaces the button's own.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.error")
        } else if visibleGames.isEmpty && isLoadingMore {
            ProgressView("Looking through more games…")
                .tint(ArcadePulseTheme.textPrimary)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 280)
        } else if visibleGames.isEmpty {
            let empty = HomePostPolicy.emptyWords(scope: scope, isSearching: !query.isEmpty)
            ContentUnavailableView(empty.title, systemImage: query.isEmpty ? "gamecontroller" : "magnifyingglass",
                                   description: Text(empty.hint))
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .frame(minHeight: 280)
                .accessibilityIdentifier("home.empty")
        } else {
            LazyVStack(spacing: 14) {
                ForEach(Array(visibleGames.enumerated()), id: \.element.id) { position, game in
                    card(game, feed: HomePostCard.FeedPlace(position: position, isWatched: isFeedWatched) {
                        openedGame = game
                        openComicID = game.id
                    })
                    // Narrower than a comic's page: on an iPad a whole card
                    // fits the screen, also in landscape.
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .onAppear {
                        if game.id == visibleGames.last?.id { Task { await loadMore() } }
                    }
                    .task { await countAsSeen(game) }
                }
            }
            .padding(.bottom, 24)
            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    /// Covers play only while nothing stands in front of them.
    private var isFeedWatched: Bool {
        scenePhase == .active && openComicID == nil && playerRequest == nil && commentsGame == nil
            && reportingGame == nil && creatorRequest == nil && editingComic == nil && editingPost == nil && !showsActivity
            && !showsCreators && !showsPreferences && remixGame == nil && finishedRun == nil && blockingGame == nil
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
        ScrollView {
            card(game)
                // One readable column on iPad.
                .frame(maxWidth: 614)
                .frame(maxWidth: .infinity)
        }
        .background(ArcadePulseTheme.canvas)
        .scrollContentBackground(.hidden)
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .modifier(asksBeforeBlocking(onComicPage: true))
        .accessibilityIdentifier("home.comic")
    }

    /// One game with everything a viewer can do with it, in the feed or on
    /// its comic's own page.
    private func card(_ game: FeedGame, feed: HomePostCard.FeedPlace? = nil) -> HomePostCard {
        let isMine = !viewerID.isEmpty && game.ownerID == viewerID
        return HomePostCard(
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
            onRemix: { remixGame = game },
            onBlock: ForYouPageLayout.canOfferCreatorBlock(ownerID: game.ownerID, viewerID: viewerID)
                ? { if requireAccount() { blockingGame = game } } : nil,
            onPlayOriginal: {
                if let origin = game.remixOf {
                    play(gameID: origin.game_id, title: origin.title, posterURL: nil)
                }
            },
            onEditComic: isMine ? { editingComic = HomeComicEdit(id: game.id, title: game.title) } : nil,
            onEditPost: isMine ? { editingPost = HomePostEdit(id: game.id) } : nil,
            onTakeDown: isMine ? { takeDown(game) } : nil,
            feed: feed
        )
    }

    /// On the feed and on a comic's page, each for itself.
    private func asksBeforeBlocking(onComicPage: Bool) -> BlockQuestion {
        BlockQuestion(
            game: Binding(
                get: { (openComicID != nil) == onComicPage ? blockingGame : nil },
                set: { blockingGame = $0 }),
            onBlock: { block($0) })
    }

    // MARK: Data

    private func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        do {
            // UI tests only: a feed that can't load, without a broken network.
            if ProcessInfo.processInfo.arguments.contains("--ui-test-feed-error-state") {
                throw URLError(.secureConnectionFailed)
            }
            let response = try await BackendAPI.shared.fetchFeed(scope: scope)
            guard generation == loadGeneration else { return }
            games = response.games
            nextCursor = response.next_cursor
            hiddenIDs.removeAll()
            seenIDs.removeAll()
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

    /// A search looks through more of the feed when few covers match so far.
    private func lookFurther() async {
        guard !query.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(300))
        for _ in 0..<5 where visibleGames.count < 12 {
            guard !Task.isCancelled, nextCursor?.isEmpty == false else { return }
            await loadMore()
        }
    }

    /// Tells the feed's ranking that a cover was looked at, once a load and
    /// not for one that only flew past.
    private func countAsSeen(_ game: FeedGame) async {
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled, seenIDs.insert(game.id).inserted else { return }
        await BackendAPI.shared.trackSocialEvent(gameID: game.id, kind: "impression")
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

    private func toggleSearch() {
        showsSearch.toggle()
        searchText = ""
        isSearchFocused = showsSearch
    }

    private func openPreferences() async {
        guard requireAccount() else { return }
        let viewer = viewerID
        do {
            // Opened only with what is saved now, so saving can't undo it.
            let saved = try await BackendAPI.shared.fetchFeedPreferences()
            guard viewer == viewerID else { return }
            mutedTopics = Set(saved.muted_topics.map { $0.lowercased() })
            showsPreferences = true
        } catch {
            guard viewer == viewerID else { return }
            actionError = FeedSocialErrorPresentation.message(action: "Opening your preferences", error: error, signedIn: true)
        }
    }

    private func saveMutedTopics(_ topics: [String]) async -> Bool {
        // UI tests only: a refused save, without touching the backend.
        if ProcessInfo.processInfo.arguments.contains("--ui-test-feed-preferences-failure-state") { return false }
        let viewer = viewerID
        guard (try? await BackendAPI.shared.setMutedTopics(topics)) != nil, viewer == viewerID else { return false }
        mutedTopics = Set(topics.map { $0.lowercased() })
        Task { await load() }
        return true
    }

    private func resetPreferences() async -> Bool {
        if ProcessInfo.processInfo.arguments.contains("--ui-test-feed-preferences-failure-state") { return false }
        let viewer = viewerID
        guard (try? await BackendAPI.shared.resetFeedPreferences()) != nil, viewer == viewerID else { return false }
        mutedTopics.removeAll()
        Task { await load() }
        return true
    }

    private func block(_ game: FeedGame) {
        guard let owner = game.ownerID, !owner.isEmpty, pending.insert("block:" + owner).inserted else { return }
        Task {
            defer { pending.remove("block:" + owner) }
            do {
                try await BackendAPI.shared.blockCreator(owner, blocked: true)
                games.removeAll { $0.ownerID == owner }
                openComicID = nil
            } catch {
                actionError = FeedSocialErrorPresentation.message(action: "Blocking this creator", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }

    /// The author's own post, out of sight for everyone at once. It can be
    /// put back from My Projects.
    private func takeDown(_ game: FeedGame) {
        hiddenIDs.insert(game.id)
        openComicID = nil
        Task {
            do {
                try await BackendAPI.shared.setVisibility(gameID: game.id, isPublic: false)
                games.removeAll { $0.id == game.id }
            } catch {
                hiddenIDs.remove(game.id)
                actionError = FeedSocialErrorPresentation.message(action: "Taking this game down", error: error, signedIn: !viewerID.isEmpty)
            }
        }
    }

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
