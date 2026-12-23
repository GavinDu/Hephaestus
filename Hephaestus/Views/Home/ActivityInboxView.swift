import SwiftUI

/// The heart in the Home header, like Instagram's: opens the activity inbox
/// and carries the number of unread rows.
struct ActivityInboxButton: View {
    let unread: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "heart")
                .font(.title2.weight(.semibold))
                .foregroundStyle(ArcadePulseTheme.textPrimary)
                .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                .overlay(alignment: .topTrailing) {
                    if let badge = ActivityInboxPolicy.badge(unread) {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            // White on this red is about 5:1.
                            .background(Color(red: 0.85, green: 0.10, blue: 0.30), in: Capsule())
                            .fixedSize()
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Activity")
        .accessibilityValue(ActivityInboxPolicy.spokenBadge(unread))
        .accessibilityIdentifier("home.activity")
    }
}

/// The creator's inbox: likes, comments and remixes of their games and new
/// followers, newest first. Rows that were unread when it opened stay under
/// New until it is opened again; the backend is told they were seen.
struct ActivityInboxView: View {
    /// The unread number after the newest rows were marked as seen.
    let onUnreadChange: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [ActivityItem] = []
    @State private var nextCursor: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var commentsGame: FeedGame?
    @State private var creator: ActivityCreatorRequest?
    @State private var playerRequest: PixiPlayerRequest?

    private var unread: [ActivityItem] { items.filter(\.unread) }
    private var earlier: [ActivityItem] { items.filter { !$0.unread } }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ArcadePulseTheme.canvas)
                .navigationTitle("Activity")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("activity.done")
                    }
                }
                .task { await load() }
                .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
                    // One account's inbox never stays up for the next one.
                    items.removeAll()
                    nextCursor = nil
                    dismiss()
                }
                .sheet(item: $commentsGame) { game in CommentsSheet(game: game) }
                .sheet(item: $creator) { request in CreatorProfileSheet(creatorID: request.id) }
                .fullScreenCover(item: $playerRequest) { request in
                    PixiPlayerSheet(gameID: request.gameID, title: request.title,
                                    holdPosterURL: request.posterURL, tappedAt: request.tappedAt)
                }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            if isLoading {
                ProgressView("Loading your activity…")
                    .tint(ArcadePulseTheme.textPrimary)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityIdentifier("activity.loading")
            } else if let errorMessage {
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
                    .accessibilityIdentifier("activity.retry")
                }
                .padding(24)
            } else {
                ContentUnavailableView(
                    "No activity yet", systemImage: "heart",
                    description: Text("Likes, comments and remixes of your games, and new followers, show up here."))
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityIdentifier("activity.empty")
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !unread.isEmpty { section("New", unread) }
                    if !earlier.isEmpty { section("Earlier", earlier) }
                    if isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                .padding(.bottom, 24)
            }
            .refreshable { await load() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [ActivityItem]) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(ArcadePulseTheme.textPrimary)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("activity.section.\(title.lowercased())")
        ForEach(rows) { item in
            ActivityRow(item: item, onOpen: { open(item) },
                        onCreator: { creator = ActivityCreatorRequest(id: item.actor.id) })
                .onAppear {
                    if item.id == items.last?.id { Task { await loadMore() } }
                }
        }
    }

    private func open(_ item: ActivityItem) {
        switch ActivityInboxPolicy.destination(item) {
        case .creator(let id):
            creator = ActivityCreatorRequest(id: id)
        case .comments(let game):
            commentsGame = game
        case .play(let game):
            PlayerWebViewPool.prewarm(gameID: game.id)
            RecentGames.record(gameID: game.id, title: game.title)
            playerRequest = PixiPlayerRequest(gameID: game.id, title: game.title,
                                              tappedAt: Date(), posterURL: game.previewPosterURL)
        }
    }

    private func load() async {
        let viewer = BackendConfig.currentUserID
        isLoading = true
        errorMessage = nil
        do {
            let response = try await BackendAPI.shared.fetchActivity()
            guard viewer == BackendConfig.currentUserID else { return }
            items = response.activity
            nextCursor = response.next_cursor
            markSeen(response, viewer: viewer)
        } catch {
            guard !Task.isCancelled, viewer == BackendConfig.currentUserID else { return }
            errorMessage = ActivityInboxPolicy.errorMessage(for: error)
        }
        isLoading = false
    }

    /// Runs on its own, so closing the inbox right away still counts.
    private func markSeen(_ response: ActivityResponse, viewer: String) {
        guard response.unread_count > 0,
              let newest = ActivityInboxPolicy.seenThrough(response.activity) else {
            onUnreadChange(response.unread_count)
            return
        }
        Task {
            guard let left = try? await BackendAPI.shared.markActivitySeen(through: newest),
                  viewer == BackendConfig.currentUserID else { return }
            onUnreadChange(left)
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor, !cursor.isEmpty else { return }
        let viewer = BackendConfig.currentUserID
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let response = try? await BackendAPI.shared.fetchActivity(cursor: cursor),
              viewer == BackendConfig.currentUserID, cursor == nextCursor else { return }
        let known = Set(items.map(\.id))
        items.append(contentsOf: response.activity.filter { !known.contains($0.id) })
        nextCursor = response.next_cursor
    }
}

private struct ActivityCreatorRequest: Identifiable {
    let id: String
}

/// One inbox row: avatar, sentence with its age, and the game's poster.
private struct ActivityRow: View {
    let item: ActivityItem
    let onOpen: () -> Void
    let onCreator: () -> Void

    private var name: String { ActivityInboxPolicy.actorName(item) }

    private var sentence: Text {
        var text = Text(name).fontWeight(.semibold) + Text(" ") + Text(ActivityInboxPolicy.sentence(item))
        if let age = HomePostPolicy.age(publishedAt: item.created_at) {
            text = text + Text("  \(age)").foregroundStyle(ArcadePulseTheme.textSecondary)
        }
        return text
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onCreator) {
                HomeAvatar(name: name, avatarURL: item.actor.avatar_url, size: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View profile for \(name)")
            .accessibilityIdentifier("activity.actor.\(item.id)")

            Button(action: onOpen) {
                HStack(spacing: 12) {
                    sentence
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let game = ActivityInboxPolicy.pictured(item) {
                        thumbnail(game)
                    }
                }
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ActivityInboxPolicy.spokenLabel(item))
            .accessibilityIdentifier("activity.row.\(item.id)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(item.unread ? ArcadePulseTheme.raisedSurface : Color.clear)
    }

    private func thumbnail(_ game: FeedGame) -> some View {
        LinearGradient(colors: ArcadePulseTheme.fallbackPalette(gameID: game.id),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let raw = game.previewPosterURL, let url = URL(string: raw) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        }
                    }
                } else {
                    Image(systemName: "gamecontroller.fill").foregroundStyle(.white)
                }
            }
            .frame(width: 44, height: 55)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
    }
}
