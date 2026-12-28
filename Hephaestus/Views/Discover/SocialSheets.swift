import Combine
import Foundation
import SwiftUI
import UIKit

/// A real feed preference toggle must have a usable backend topic label.
/// Preserve the user's exact previously persisted muted key so an existing
/// choice can still be removed without changing its serialized value.
enum FeedPreferenceTopicPolicy {
    private static func usableLabel(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
    }

    static func availableTopics(
        feedTopics: [[String]], mutedTopics: Set<String>
    ) -> [String] {
        let realTopics = feedTopics.lazy.flatMap { $0 }.compactMap { raw -> String? in
            guard usableLabel(raw) else { return nil }
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let previouslyMuted = mutedTopics.filter(usableLabel)
        return Array(Set(Array(realTopics) + Array(previouslyMuted))).sorted()
    }
}

/// A guest request from nested Creator details can change the app's Profile
/// destination ONLY after the inner sheet and outer directory both dismiss.
/// Normal Done and repeated callbacks are never sign-in navigation.
struct CreatorNestedGuestSignInGate {
    private(set) var isAwaitingDirectoryDismiss = false

    mutating func requestAfterInnerCreatorDismiss() -> Bool {
        guard !isAwaitingDirectoryDismiss else { return false }
        isAwaitingDirectoryDismiss = true
        return true
    }

    mutating func cancelForNormalDone() {
        isAwaitingDirectoryDismiss = false
    }

    mutating func consumeAfterDirectoryDismiss() -> Bool {
        guard isAwaitingDirectoryDismiss else { return false }
        isAwaitingDirectoryDismiss = false
        return true
    }
}

/// User-facing Discover error copy. Never claim the feed loaded, and avoid
/// surfacing raw TLS/transport jargon as the primary recovery explanation.
enum FeedErrorPresentation {
    static func message(for error: Error) -> String {
        switch (error as? URLError)?.code {
        case .secureConnectionFailed, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot:
            return "The game service couldn't establish a secure connection. Check your network and try again."
        case .notConnectedToInternet, .networkConnectionLost:
            return "You seem to be offline. Check your internet connection and try again."
        case .timedOut:
            return "The game service is taking too long to respond. Try again."
        default:
            return "The game feed isn't available right now. Try again in a moment."
        }
    }
}

private struct CreatorProfileRequest: Identifiable {
    let id: String
}

enum CreatorDiscoveryErrorPresentation {
    static func message(for error: Error, isPagination: Bool) -> String {
        let prefix = isPagination
            ? "Couldn't load more creators. "
            : "Couldn't load creators. "
        if let apiError = error as? APIError,
           case let .badStatus(status) = apiError {
            switch status {
            case 401: return prefix + "Your session may have expired. Open Profile and try again."
            case 403: return prefix + "This request isn't permitted. Try another search."
            case 429: return prefix + "Too many requests. Try again in a little while."
            default: break
            }
        }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return prefix + "You're offline. Reconnect and try again."
            case .secureConnectionFailed, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot:
                return prefix + "A secure connection couldn't be established. Check your network."
            case .timedOut:
                return prefix + "The creator service is taking too long. Try again."
            default: break
            }
        }
        return prefix + "The creator service isn't available right now. Try again."
    }
}

struct CreatorDiscoverySheet: View {
    let onDone: () -> Void
    let onRequestSignIn: (() -> Void)?
    @State private var searchText = ""
    @State private var topicText = ""
    @State private var creators: [CreatorDiscoveryEntry] = []
    @State private var nextCursor: String?
    @State private var profileRequest: CreatorProfileRequest?
    @State private var openProfileAfterNestedCreatorDismiss = false
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var loadGeneration = 0
    // Retry ONLY a failed transient request for the still-current page.
    // The cursor is a backend navigation token, never synthetic or logged.
    @State private var failedPaginationCursor: String?
    // A new query must not present previously confirmed creators as current.
    @State private var resultsMatchCurrentSearch = false
    @State private var appliedSearchText = ""
    @State private var appliedTopicText = ""

    private var canRetryFailedPage: Bool {
        errorMessage != nil && CreatorDiscoveryResultsPolicy.canRetryFailedPage(
            failedCursor: failedPaginationCursor,
            nextCursor: nextCursor,
            resultsMatchCurrentSearch: resultsMatchCurrentSearch,
            draftMatchesAppliedQuery: searchText == appliedSearchText &&
                topicText == appliedTopicText
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CreatorTopicFilterControls(
                        topicText: $topicText,
                        isLoading: isLoading
                    ) {
                        submitCreatorQueryFromUI()
                    }
                } header: {
                    Text("Topic")
                } footer: {
                    Text("Search creators by ID or public game title. Topic filtering is an exact match.")
                }

                if isLoading {
                    // Reset search is different from pagination. Never expose
                    // prior search rows as results for a pending new query.
                    HStack { Spacer(); ProgressView("Finding creators…"); Spacer() }
                        .accessibilityIdentifier("creator.discovery.searching")
                } else if creators.isEmpty {
                    if CreatorDiscoveryResultsPolicy.showsEmptyMessage(
                        isLoading: isLoading,
                        hasResults: !creators.isEmpty,
                        hasError: errorMessage != nil
                    ) {
                        ContentUnavailableView(
                            "No creators found",
                            systemImage: "person.2",
                            description: Text("Try another search or topic.")
                        )
                    }
                } else {
                    Section(CreatorDiscoveryResultsPolicy.sectionTitle(
                        resultsMatchCurrentSearch: resultsMatchCurrentSearch
                    )) {
                        if !resultsMatchCurrentSearch {
                            Label(
                                "These are previous results. The current search could not be confirmed.",
                                systemImage: "clock.arrow.circlepath"
                            )
                            .font(.subheadline)
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("creator.discovery.previousResults")
                        }
                        ForEach(creators) { creator in
                            if let rowID = CreatorDirectoryRowLayout.rowAccessibilityIdentifier(
                                for: creator.creator_id
                            ) {
                                Button {
                                    guard CreatorDirectoryRowLayout.rowAccessibilityIdentifier(
                                        for: creator.creator_id) == rowID else { return }
                                    profileRequest = CreatorProfileRequest(id: creator.creator_id)
                                } label: {
                                    CreatorDirectoryRow(
                                        creatorID: creator.creator_id,
                                        publicGameCount: creator.post_count,
                                        topics: creator.topics
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    CreatorDirectoryRowLayout.accessibilityLabel(
                                        creatorID: creator.creator_id,
                                        count: creator.post_count,
                                        topics: creator.topics
                                    )
                                )
                                .accessibilityIdentifier(rowID)
                            } else {
                                // Do not render malformed raw IDs as tappable
                                // destinations or expose control text to VoiceOver.
                                Label("Creator unavailable: invalid public identity",
                                      systemImage: "person.crop.circle.badge.exclamationmark")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: 44, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("creator.discovery.invalidRow")
                            }
                        }
                    }
                    if CreatorDiscoveryResultsPolicy.allowsNextPage(
                        resultsMatchCurrentSearch: resultsMatchCurrentSearch,
                        hasNextCursor: nextCursor != nil,
                        isLoading: isLoading || isLoadingMore,
                        hasError: errorMessage != nil,
                        draftMatchesAppliedQuery: searchText == appliedSearchText &&
                            topicText == appliedTopicText
                    ) {
                        Section {
                            Button {
                                Task { await load(reset: false) }
                            } label: {
                                HStack {
                                    Spacer()
                                    if isLoadingMore { ProgressView() }
                                    else { Text("Load more creators") }
                                    Spacer()
                                }
                            }
                            .disabled(isLoadingMore || isLoading)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Button(canRetryFailedPage ? "Retry this page" : "Try again") {
                            let retryPage = canRetryFailedPage
                            Task { await load(reset: !retryPage) }
                        }
                            .frame(minWidth: 44, minHeight: 48)
                            .accessibilityIdentifier("creator.discovery.retry")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Creators")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search creators or games")
            // Both native fields route through ONE host-owned Search action.
            .onSubmit(of: .search) {
                submitCreatorQueryFromUI()
            }
            // The native navigation toolbar compresses the actual button
            // to 36pt on iOS 26 even when its label requests 44pt. Give
            // Done its own safe-area row, outside toolbar size negotiation.
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    Button(action: onDone) {
                        Text("Done")
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minWidth: 48, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ArcadePulseTheme.textPrimary)
                    .accessibilityIdentifier("creator.discovery.done")
                }
                .padding(.horizontal, 16)
                .background(.regularMaterial)
            }
            .refreshable { await load(reset: true) }
            .task { await load(reset: true) }
            .sheet(item: $profileRequest, onDismiss: {
                // A guest route can advance only after this real child
                // profile is gone. The outer host owns app navigation.
                if openProfileAfterNestedCreatorDismiss {
                    openProfileAfterNestedCreatorDismiss = false
                    onRequestSignIn?()
                }
            }) { request in
                CreatorProfileSheet(
                    creatorID: request.id,
                    onRequestSignIn: onRequestSignIn == nil ? nil : {
                        openProfileAfterNestedCreatorDismiss = true
                        profileRequest = nil
                    }
                )
            }
        }
    }

    /// Mark the native UI busy synchronously before starting the real GET.
    /// Two Search/Apply callbacks in one run-loop cannot duplicate a reset.
    private func submitCreatorQueryFromUI() {
        guard CreatorQuerySubmitPolicy.canSubmit(isLoading: isLoading) else { return }
        isLoading = true
        Task { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        if reset {
            loadGeneration += 1
            appliedSearchText = searchText
            appliedTopicText = topicText
            nextCursor = nil
            failedPaginationCursor = nil
            resultsMatchCurrentSearch = false
            isLoading = true
            isLoadingMore = false
        } else {
            guard nextCursor != nil, !isLoadingMore, !isLoading,
                  resultsMatchCurrentSearch, searchText == appliedSearchText,
                  topicText == appliedTopicText else { return }
            isLoadingMore = true
        }
        let generation = loadGeneration
        defer {
            if generation == loadGeneration {
                if reset { isLoading = false } else { isLoadingMore = false }
            }
        }
        errorMessage = nil
        failedPaginationCursor = nil
        do {
            let response = try await BackendAPI.shared.fetchCreators(
                query: appliedSearchText,
                topic: appliedTopicText,
                cursor: reset ? nil : nextCursor
            )
            guard generation == loadGeneration else { return }
            if reset {
                creators = response.creators
                // Only the winning generation confirms these live rows.
                resultsMatchCurrentSearch = true
            } else {
                var seen = Set(creators.map(\.creator_id))
                creators.append(contentsOf: response.creators.filter { seen.insert($0.creator_id).inserted })
            }
            nextCursor = response.next_cursor.flatMap { $0.isEmpty ? nil : $0 }
        } catch {
            guard generation == loadGeneration else { return }
            if !reset && CreatorDiscoveryResultsPolicy.isTransientPageFailure(error) {
                failedPaginationCursor = nextCursor
            }
            errorMessage = CreatorDiscoveryErrorPresentation.message(
                for: error, isPagination: !reset
            )
        }
    }
}

/// Keep truthful creator statistics legible in compact windows and at
/// accessibility text sizes. This is a sizing policy, not a data source.
enum CreatorMetricLayout {
    static func stacksMetrics(isRegularWidth: Bool, typeSize: DynamicTypeSize) -> Bool {
        typeSize.isAccessibilitySize || (!isRegularWidth && typeSize >= .xxxLarge)
    }
}

struct CreatorProfileSheet: View {
    let creatorID: String
    let onRequestSignIn: (() -> Void)?

    init(creatorID: String, onRequestSignIn: (() -> Void)? = nil) {
        self.creatorID = creatorID
        self.onRequestSignIn = onRequestSignIn
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var profile: CreatorProfile?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var isFollowUpdating = false
    @State private var followStatusNeedsRefresh = false
    /// Only set after a successfully acknowledged POST; never guess the
    /// outcome of a timed-out or lost-response write.
    @State private var expectedFollowingAfterWrite: Bool?
    @State private var profileLoadRevision = 0
    @State private var followMutationRevision = 0
    @State private var playerRequest: PixiPlayerRequest?

    private var stacksCreatorMetrics: Bool {
        CreatorMetricLayout.stacksMetrics(
            isRegularWidth: horizontalSizeClass == .regular,
            typeSize: dynamicTypeSize
        )
    }

    private var creatorMetricsLayout: AnyLayout {
        stacksCreatorMetrics
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading creator…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let profile {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            VStack(alignment: .leading, spacing: 14) {
                                Label("ARCADE PULSE • CREATOR", systemImage: "sparkles")
                                    .font(.caption.weight(.bold))
                                    .tracking(1)
                                    .foregroundStyle(ArcadePulseTheme.neonMagenta)
                                HStack(alignment: .center, spacing: 14) {
                                    HomeAvatar(
                                        name: CommentAuthorLabelPolicy.creatorTitle(
                                            creatorID: profile.creator_id,
                                            displayName: profile.display_name),
                                        avatarURL: profile.avatar_url, size: 64, ringed: true)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(CommentAuthorLabelPolicy.creatorTitle(
                                            creatorID: profile.creator_id,
                                            displayName: profile.display_name))
                                            .font(.system(.title2, design: .rounded).weight(.bold))
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)
                                        Text("Game creator")
                                            .font(.subheadline)
                                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                creatorMetricsLayout {
                                    creatorMetric("Games", value: profile.post_count)
                                    creatorMetric("Followers", value: profile.follower_count)
                                    creatorMetric("Following", value: profile.following_count)
                                }
                                .accessibilityIdentifier("creator.profile.metrics")
                                if BackendConfig.currentUserID.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Sign in from Profile to follow this creator.")
                                            .font(.subheadline)
                                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .accessibilityIdentifier("creator.profile.signInHint")
                                        if let onRequestSignIn {
                                            Button(action: onRequestSignIn) {
                                                Label("Go to Profile to sign in",
                                                      systemImage: "person.crop.circle")
                                                    .font(.headline.weight(.semibold))
                                                    .foregroundStyle(.black)
                                                    .frame(maxWidth: .infinity, minHeight: 48)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(ArcadePulseTheme.electricViolet)
                                            .accessibilityIdentifier("creator.profile.openProfile")
                                        }
                                    }
                                } else if CreatorFollowStatePolicy.offersFollow(
                                    viewerID: BackendConfig.currentUserID,
                                    creatorID: profile.creator_id
                                ) {
                                    Button {
                                        Task { await toggleFollow(profile.is_following) }
                                    } label: {
                                        Label(isFollowUpdating ? "Updating follow status…" :
                                              (followStatusNeedsRefresh ? "Refresh status before following" :
                                               (profile.is_following ? "Following" : "Follow creator")),
                                              systemImage: profile.is_following ?
                                                "person.fill.checkmark" : "person.badge.plus")
                                            .font(.headline.weight(.semibold))
                                            // White-on-violet misses AA for normal text;
                                            // preserve the shared >4.5:1 foreground.
                                            .foregroundStyle(ArcadePulseTheme.onElectricViolet)
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(ArcadePulseTheme.electricViolet)
                                    .disabled(!CreatorFollowStatePolicy.canSubmit(
                                        viewerID: BackendConfig.currentUserID,
                                        creatorID: profile.creator_id,
                                        isUpdating: isFollowUpdating,
                                        needsConfirmation: followStatusNeedsRefresh
                                    ))
                                    .accessibilityIdentifier("creator.profile.follow")
                                }
                            }
                            .padding(18)
                            .background(ArcadePulseTheme.surface,
                                        in: RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius))
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("creator.profile.header")

                            if let errorMessage {
                                VStack(alignment: .leading, spacing: 10) {
                                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                                        .font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Button {
                                        Task { await load() }
                                    } label: {
                                        Label(followStatusNeedsRefresh ?
                                              "Refresh follow status" : "Try again",
                                              systemImage: "arrow.clockwise")
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                    }
                                    .buttonStyle(ArcadePulseRecoveryButtonStyle())
                                    .accessibilityIdentifier("creator.profile.retryLoad")
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(ArcadePulseTheme.surface,
                                            in: RoundedRectangle(cornerRadius: 14))
                                .accessibilityIdentifier("creator.profile.error")
                            }

                            Text("Published games")
                                .font(.system(.title2, design: .rounded).weight(.bold))
                            if profile.posts.isEmpty {
                                ContentUnavailableView(
                                    "No public games yet",
                                    systemImage: "gamecontroller",
                                    description: Text("Published games from this creator will appear here."))
                            } else {
                                // Instagram-style profile: the creator's
                                // games as a poster grid; tap one to play.
                                CreatorPosterGrid(games: profile.posts,
                                                  columns: horizontalSizeClass == .regular ? 4 : 3) { game in
                                    playerRequest = PixiPlayerRequest(
                                        gameID: game.id, title: game.title,
                                        tappedAt: Date(), posterURL: game.previewPosterURL)
                                }
                            }
                        }
                        .frame(maxWidth: horizontalSizeClass == .regular ? 850 : 540)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 20)
                    }
                    .accessibilityIdentifier("creator.profile.games")
                } else {
                    VStack(spacing: 14) {
                        ContentUnavailableView(
                            "Couldn't load creator",
                            systemImage: "person.crop.circle.badge.exclamationmark",
                            description: Text(errorMessage ?? "Please try again."))
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 44, minHeight: 48)
                            .accessibilityIdentifier("creator.profile.retryLoad")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .foregroundStyle(.white)
            .background(ArcadePulseTheme.canvas)
            .preferredColorScheme(.dark)
            .navigationTitle("Creator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { await load() }
            .onChange(of: creatorID) { _, _ in
                // This sheet may be reused for a different real Creator.
                // Invalidate all old owner/write callbacks before refreshing.
                profileLoadRevision += 1
                followMutationRevision += 1
                profile = nil
                errorMessage = nil
                isLoading = true
                isFollowUpdating = false
                followStatusNeedsRefresh = false
                expectedFollowingAfterWrite = nil
                Task { await load() }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: .hephaestusBackendSessionDidChange
            )) { _ in
                // Invalid old viewer callbacks cannot change the next viewer.
                profileLoadRevision += 1
                followMutationRevision += 1
                profile = nil
                errorMessage = nil
                isLoading = true
                isFollowUpdating = false
                followStatusNeedsRefresh = false
                expectedFollowingAfterWrite = nil
                Task { await load() }
            }
            .fullScreenCover(item: $playerRequest) { request in
                PixiPlayerSheet(gameID: request.gameID, title: request.title)
            }
        }
    }

    private func creatorMetric(_ label: String, value: Int) -> some View {
        // All labels and numbers come from a real creator response; never
        // truncate an accessible number or shrink it to fit three columns.
        let readableCount = value.formatted()
        return Group {
            if stacksCreatorMetrics {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                    Spacer(minLength: 8)
                    Text(readableCount)
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 5) {
                    Text(readableCount)
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(readableCount)")
    }

    private func load(confirmingFollow: Bool = false) async {
        profileLoadRevision += 1
        let revision = profileLoadRevision
        let viewer = BackendConfig.currentUserID
        let startedWhileMutating = isFollowUpdating
        // An in-place refresh must not discard genuine published games.
        if profile == nil { isLoading = true }
        defer {
            if revision == profileLoadRevision { isLoading = false }
        }
        do {
            let fetched = try await BackendAPI.shared.fetchCreatorProfile(id: creatorID)
            guard CreatorFollowStatePolicy.mayApplyCreatorRead(
                requestRevision: revision, currentRevision: profileLoadRevision,
                sameViewer: viewer == BackendConfig.currentUserID,
                startedWhileMutating: startedWhileMutating,
                isPostWriteConfirmation: confirmingFollow
            ) else { return }
            profile = fetched
            CreatorNameDirectory.shared.remember(
                userID: fetched.creator_id, displayName: fetched.display_name)
            // A read replica may return the PREVIOUS state immediately
            // after an acknowledged Follow POST. Keep its genuine games
            // visible but do not claim the mutation is confirmed or enable
            // another write until a same-owner GET matches our target.
            if CreatorFollowStatePolicy.confirmsAcknowledgedTarget(
                expectedFollowing: expectedFollowingAfterWrite,
                observedFollowing: fetched.is_following
            ) {
                errorMessage = nil
                followStatusNeedsRefresh = false
                expectedFollowingAfterWrite = nil
            } else {
                followStatusNeedsRefresh = true
                errorMessage = CreatorFollowStatePolicy.syncPendingMessage
            }
        } catch {
            guard CreatorFollowStatePolicy.mayApplyCreatorRead(
                requestRevision: revision, currentRevision: profileLoadRevision,
                sameViewer: viewer == BackendConfig.currentUserID,
                startedWhileMutating: startedWhileMutating,
                isPostWriteConfirmation: confirmingFollow
            ) else { return }
            errorMessage = CreatorProfileErrorPresentation.message(for: error, action: .load)
        }
    }

    private func toggleFollow(_ currentlyFollowing: Bool) async {
        let viewer = BackendConfig.currentUserID
        guard CreatorFollowStatePolicy.canSubmit(
            viewerID: viewer, creatorID: creatorID,
            isUpdating: isFollowUpdating, needsConfirmation: followStatusNeedsRefresh
        ) else { return }
        // Pre-write in-flight GET must not overwrite new relationship state.
        profileLoadRevision += 1
        followMutationRevision += 1
        let revision = followMutationRevision
        isFollowUpdating = true
        defer {
            if revision == followMutationRevision { isFollowUpdating = false }
        }
        do {
            try await BackendAPI.shared.setFollowing(creatorID, following: !currentlyFollowing)
            guard revision == followMutationRevision,
                  viewer == BackendConfig.currentUserID else { return }
            followStatusNeedsRefresh = true
            expectedFollowingAfterWrite = !currentlyFollowing
            await load(confirmingFollow: true)
        } catch {
            guard revision == followMutationRevision,
                  viewer == BackendConfig.currentUserID else { return }
            // A dropped response does not prove a Follow POST failed.
            // Never set an *acknowledged* target after a lost response.
            expectedFollowingAfterWrite = nil
            followStatusNeedsRefresh = true
            errorMessage = CreatorProfileErrorPresentation.message(
                for: error, action: .follow)
        }
    }
}

/// A moderation report's confirmation belongs only to the viewer/session
/// that initiated it. The server may have accepted an in-flight POST even
/// after this UI revokes the response; do not misstate remote cancellation.
enum ReportGameViewerLeasePolicy {
    static func mayApply(
        initiatingViewerID: String,
        currentViewerID: String,
        initiatingEpoch: Int,
        currentEpoch: Int
    ) -> Bool {
        initiatingViewerID == currentViewerID && initiatingEpoch == currentEpoch
    }
}

struct ReportGameSheet: View {
    let game: FeedGame

    init(game: FeedGame) {
        self.game = game
    }
    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason = "Unsafe or inappropriate content"
    @State private var details = ""
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @State private var submitted = false
    @State private var viewerEpoch = 0

    private let reasons = [
        "Unsafe or inappropriate content",
        "Harassment or bullying",
        "Personal information",
        "Broken or misleading game",
        "Other"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Report") {
                    Text(game.title).font(.headline)
                    Picker("Reason", selection: $selectedReason) {
                        ForEach(reasons, id: \.self) { reason in
                            Text(reason).tag(reason)
                        }
                    }
                    TextField("Additional details (optional)", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section {
                    Text("Reports are reviewed by moderators. Only include information needed to explain the concern.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("report.error")
                    }
                }
                if submitted {
                    Section {
                        Label("Report submitted", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle("Report game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .accessibilityLabel("Submitting report")
                        } else {
                            Text("Submit")
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(isSubmitting || submitted)
                    .accessibilityIdentifier("report.submit")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .hephaestusBackendSessionDidChange
        )) { _ in
            // Clear the previous viewer's private report draft and revoke
            // any old transport completion before the host can show another account.
            viewerEpoch &+= 1
            selectedReason = "Unsafe or inappropriate content"
            details = ""
            errorMessage = nil
            isSubmitting = false
            submitted = false
            dismiss()
        }
    }

    private func submit() async {
        guard !isSubmitting, !submitted else { return }
        let initiatingViewerID = BackendConfig.currentUserID
        let initiatingEpoch = viewerEpoch
        isSubmitting = true
        errorMessage = nil
        defer {
            if ReportGameViewerLeasePolicy.mayApply(
                initiatingViewerID: initiatingViewerID,
                currentViewerID: BackendConfig.currentUserID,
                initiatingEpoch: initiatingEpoch,
                currentEpoch: viewerEpoch
            ) {
                isSubmitting = false
            }
        }
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = trimmedDetails.isEmpty ? selectedReason : "\(selectedReason): \(trimmedDetails)"
        var boundedReason = ""
        for character in reason {
            let next = String(character)
            guard boundedReason.utf8.count + next.utf8.count <= 500 else { break }
            boundedReason.append(character)
        }
        do {
            try await BackendAPI.shared.reportGame(gameID: game.id, reason: boundedReason)
            guard !Task.isCancelled,
                  ReportGameViewerLeasePolicy.mayApply(
                    initiatingViewerID: initiatingViewerID,
                    currentViewerID: BackendConfig.currentUserID,
                    initiatingEpoch: initiatingEpoch,
                    currentEpoch: viewerEpoch
                  ) else { return }
            submitted = true
            errorMessage = nil
        } catch {
            guard !Task.isCancelled,
                  ReportGameViewerLeasePolicy.mayApply(
                    initiatingViewerID: initiatingViewerID,
                    currentViewerID: BackendConfig.currentUserID,
                    initiatingEpoch: initiatingEpoch,
                    currentEpoch: viewerEpoch
                  ) else { return }
            // A lost moderation POST response is not confirmed rejection.
            // Preserve the user's original reason and detailed report.
            errorMessage = ReportGameErrorPresentation.message(for: error)
        }
    }
}

/// Show fixed native copy, never raw URLSession/NSError localizedDescription
/// that could expose backend URLs, account identifiers or tokens.
enum CommentsErrorPresentation {
    enum Action: Equatable { case load, post, delete }

    /// A failed or pending fetch does not authorize a verified zero count.
    static func showsConfirmedCount(isLoading: Bool, loadFailed: Bool) -> Bool {
        !isLoading && !loadFailed
    }

    static func message(for error: Error, action: Action, signedIn: Bool) -> String {
        if let apiError = error as? APIError,
           case let .badStatus(status) = apiError {
            if status == 401 { return "Your session has expired. Sign in again from Profile." }
            if status == 403 { return "This comment action isn't allowed for this account." }
            if status == 429 { return "Too many requests. Try again in a little while." }
        }
        if !signedIn && action != .load {
            return "Sign in from Profile to manage your comments."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .secureConnectionFailed:
                return "A secure connection couldn't be established. Check your network."
            case .notConnectedToInternet, .networkConnectionLost:
                if action == .post {
                    return "You're offline. Comment delivery is unconfirmed. Your draft is saved for retry."
                }
                if action == .delete {
                    return "You're offline. Comment deletion is unconfirmed. Refresh comments to check."
                }
                return "You're offline. Reconnect, then try again."
            case .timedOut:
                if action == .post {
                    return "Couldn't confirm whether your comment was sent. Your draft is saved for retry."
                }
                if action == .delete {
                    return "Couldn't confirm whether this comment was deleted. Refresh comments to check."
                }
                return "Loading comments is taking too long. Try again."
            default:
                break
            }
        }
        switch action {
        case .load: return "Comments aren't available right now. Try again."
        case .post:
            return "Couldn't confirm whether your comment was sent. Your draft is saved for retry."
        case .delete:
            return "Couldn't confirm whether this comment was deleted. Refresh comments to check."
        }
    }
}

/// Native keyboard Send and paperplane share a single real-backend admission
/// policy. The existing submit() owns idempotency and viewer epoch; no second
/// network entry point and no test-generated public comment are introduced.
enum CommentsSubmitEligibilityPolicy {
    static func canSend(draft: String, isSubmitting: Bool) -> Bool {
        !isSubmitting && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Only a request that started after the last destructive mutation can
/// reconcile a lost DELETE response. An older or overlapping GET may contain
/// a valid-but-stale list and must not unlock a duplicate DELETE.
enum CommentsDeleteReadPolicy {
    static func mayApply(
        readViewer: Int, currentViewer: Int,
        readMutation: Int, currentMutation: Int,
        startedDuringDeletion: Bool,
        readGeneration: Int, currentGeneration: Int
    ) -> Bool {
        readViewer == currentViewer &&
        readMutation == currentMutation &&
        !startedDuringDeletion &&
        readGeneration == currentGeneration
    }
}

/// Keep genuine titles readable without unbounded expansion into the composer.
enum CommentsHeaderTitleLayout {
    static func maxLines(for size: DynamicTypeSize) -> Int {
        size.isAccessibilitySize ? 3 : 2
    }
}

struct CommentsSheet: View {
    let game: FeedGame
    /// Told +1 or -1 when the backend confirms the viewer's own comment was
    /// added or deleted, so a post can keep its count right.
    let onCountChange: ((Int) -> Void)?

    init(game: FeedGame, onCountChange: ((Int) -> Void)? = nil) {
        self.game = game
        self.onCountChange = onCountChange
    }
    @ObservedObject private var names = CreatorNameDirectory.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var comments: [SocialComment] = []
    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var isLoadFailure = false
    /// Revokes UI ownership of all private comments when the viewer changes.
    @State private var viewerEpoch = 0
    @State private var isLoading = true
    @State private var isSubmitting = false
    @State private var pendingIdempotencyKey: String?
    @State private var pendingBody: String?
    @State private var deletingCommentIDs = Set<String>()
    // A DELETE can reach the server even when its response is lost. Prevent
    // a second destructive write until a fresh real comment GET reconciles.
    @State private var unconfirmedDeletionIDs = Set<String>()
    @State private var deletionRevision = 0
    @State private var commentsLoadGeneration = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.headline)
                        .foregroundStyle(ArcadePulseTheme.playOrange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("COMMENTS ON")
                            .font(.caption2.weight(.bold))
                            .tracking(0.7)
                            .foregroundStyle(ArcadePulseTheme.neonMagenta)
                        Text(game.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(CommentsHeaderTitleLayout.maxLines(for: dynamicTypeSize))
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 0)
                    // Unknown while loading/transport failed: do not display
                    // a misleading 0 as if the server confirmed emptiness.
                    if CommentsErrorPresentation.showsConfirmedCount(
                        isLoading: isLoading, loadFailed: isLoadFailure) {
                        Text("\(comments.count)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                            .accessibilityLabel("\(comments.count) loaded comments")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(ArcadePulseTheme.surface)
                // One stable AX identity for the actual game-bound native
                // Comments sheet. SwiftUI may combine "COMMENTS ON", the
                // published title and loaded count into one spoken node.
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("comments.sheet.gameHeader")

                if isLoading {
                    ProgressView("Loading comments…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isLoadFailure && comments.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: HephaestusDesign.stateIconSize))
                            .accessibilityHidden(true)
                        Text("Couldn't load comments").font(.headline)
                        Text(errorMessage ?? "Comments aren't available right now.")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                            .accessibilityIdentifier("comments.error")
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 120, minHeight: 44)
                            .accessibilityIdentifier("comments.retry")
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty && errorMessage == nil {
                    ContentUnavailableView(
                        "No comments yet",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Start the conversation about this game."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(comments) { comment in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.title2)
                                .foregroundStyle(ArcadePulseTheme.electricViolet)
                                .frame(width: 32, height: 32)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(CommentAuthorLabelPolicy.label(
                                    userID: comment.user_id,
                                    viewerID: BackendConfig.currentUserID,
                                    displayName: names.displayName(for: comment.user_id)))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(ArcadePulseTheme.neonMagenta)
                                Text(comment.body)
                                    .font(.body)
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 8)
                        .listRowBackground(ArcadePulseTheme.surface.opacity(0.55))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if comment.user_id == BackendConfig.currentUserID {
                                Button(role: .destructive) {
                                    Task { await delete(comment) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .disabled(deletingCommentIDs.contains(comment.id) ||
                                          unconfirmedDeletionIDs.contains(comment.id))
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("comments.list")
                }

                if let errorMessage, !(isLoadFailure && comments.isEmpty) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("comments.error")
                        if !unconfirmedDeletionIDs.isEmpty {
                            Button {
                                Task { await load() }
                            } label: {
                                Label("Refresh comments to check", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("comments.refreshDeletionStatus")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }
            .background(ArcadePulseTheme.canvas)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    TextField("Add a comment…", text: $draft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                        .submitLabel(.send)
                        .onSubmit {
                            guard CommentsSubmitEligibilityPolicy.canSend(
                                draft: draft, isSubmitting: isSubmitting
                            ) else { return }
                            Task { await submit() }
                        }
                        // Sending owns the draft until the server confirms;
                        // disable edits so the completion cannot erase a
                        // second message typed during the in-flight request.
                        .disabled(isSubmitting)
                        .accessibilityIdentifier("comments.composer")
                    if isSubmitting {
                        ProgressView()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Sending comment")
                    } else if CommentsSubmitEligibilityPolicy.canSend(
                        draft: draft, isSubmitting: isSubmitting
                    ) {
                        Button {
                            Task { await submit() }
                        } label: {
                            Image(systemName: "paperplane.fill")
                                // The actual XCTest iPhone keyboard screenshot
                                // showed a white plane on deep orange (~2.57:1).
                                // Black increases icon contrast above 3:1.
                                .foregroundStyle(.black)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ArcadePulseTheme.playOrangeDeep)
                        .accessibilityLabel("Send comment")
                        .accessibilityIdentifier("comments.send")
                    } else {
                        // Disabled SwiftUI icon-buttons were misreported as enabled
                        // by XCUI in the sheet's safe-area inset. Make the unavailable
                        // action structurally non-interactive, not just greyed out.
                        Image(systemName: "paperplane.fill")
                            .frame(width: 44, height: 44)
                            .foregroundStyle(.white.opacity(0.42))
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("Enter a comment to enable Send")
                            .accessibilityIdentifier("comments.send.unavailable")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ArcadePulseTheme.surface)
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .preferredColorScheme(.dark)
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(
                for: .hephaestusBackendSessionDidChange
            )) { _ in
                // Account-owned comment bodies, draft, error messages,
                // deletion state and idempotency token cannot cross viewers.
                viewerEpoch &+= 1
                comments.removeAll()
                draft = ""
                errorMessage = nil
                isLoadFailure = false
                isLoading = false
                isSubmitting = false
                pendingIdempotencyKey = nil
                pendingBody = nil
                deletingCommentIDs.removeAll()
                unconfirmedDeletionIDs.removeAll()
                deletionRevision &+= 1
                commentsLoadGeneration &+= 1
                dismiss()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func load() async {
        let epoch = viewerEpoch
        commentsLoadGeneration &+= 1
        let loadGeneration = commentsLoadGeneration
        let mutationRevision = deletionRevision
        let beganWhileDeleting = !deletingCommentIDs.isEmpty
        isLoading = true
        isLoadFailure = false
        do {
            let loaded = try await BackendAPI.shared.fetchComments(gameID: game.id)
            guard !Task.isCancelled,
                  CommentsDeleteReadPolicy.mayApply(
                    readViewer: epoch, currentViewer: viewerEpoch,
                    readMutation: mutationRevision, currentMutation: deletionRevision,
                    startedDuringDeletion: beganWhileDeleting,
                    readGeneration: loadGeneration, currentGeneration: commentsLoadGeneration
                  ) else {
                // A stale GET must not clear uncertainty, but the most recent
                // same-viewer request may still retire its own spinner.
                if epoch == viewerEpoch, loadGeneration == commentsLoadGeneration {
                    isLoading = false
                }
                return
            }
            comments = loaded
            Task { await names.resolve(loaded.map(\.user_id)) }
            // A new GET after the DELETE settles reflects server deletion status; only then may
            // the user decide to retry deletion of a still-existing comment.
            unconfirmedDeletionIDs.removeAll()
            errorMessage = nil
            isLoading = false
        } catch {
            guard !Task.isCancelled,
                  CommentsDeleteReadPolicy.mayApply(
                    readViewer: epoch, currentViewer: viewerEpoch,
                    readMutation: mutationRevision, currentMutation: deletionRevision,
                    startedDuringDeletion: beganWhileDeleting,
                    readGeneration: loadGeneration, currentGeneration: commentsLoadGeneration
                  ) else {
                if epoch == viewerEpoch, loadGeneration == commentsLoadGeneration {
                    isLoading = false
                }
                return
            }
            isLoading = false
            isLoadFailure = true
            errorMessage = CommentsErrorPresentation.message(
                for: error, action: .load, signedIn: !BackendConfig.currentUserID.isEmpty)
        }
    }

    private func submit() async {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CommentsSubmitEligibilityPolicy.canSend(
            draft: body, isSubmitting: isSubmitting
        ) else { return }
        let epoch = viewerEpoch
        isSubmitting = true
        if pendingBody != body {
            pendingIdempotencyKey = UUID().uuidString
            pendingBody = body
        }
        let key = pendingIdempotencyKey ?? UUID().uuidString
        pendingIdempotencyKey = key
        do {
            let comment = try await BackendAPI.shared.addComment(
                gameID: game.id, body: body, idempotencyKey: key)
            guard epoch == viewerEpoch, !Task.isCancelled else { return }
            if !comments.contains(where: { $0.id == comment.id }) {
                comments.append(comment)
                onCountChange?(1)
            }
            draft = ""
            pendingIdempotencyKey = nil
            pendingBody = nil
            errorMessage = nil
            isLoadFailure = false
            isSubmitting = false
        } catch {
            guard epoch == viewerEpoch, !Task.isCancelled else { return }
            isSubmitting = false
            isLoadFailure = false
            // Uncertain delivery retains the same idempotency key and draft
            // so retry doesn't duplicate a comment on the real server.
            errorMessage = CommentsErrorPresentation.message(
                for: error, action: .post, signedIn: !BackendConfig.currentUserID.isEmpty)
        }
    }

    private func delete(_ comment: SocialComment) async {
        guard comment.user_id == BackendConfig.currentUserID,
              !deletingCommentIDs.contains(comment.id),
              !unconfirmedDeletionIDs.contains(comment.id) else { return }
        let epoch = viewerEpoch
        // Revoke any list GET already in flight before the DELETE begins.
        deletionRevision &+= 1
        deletingCommentIDs.insert(comment.id)
        do {
            try await BackendAPI.shared.deleteComment(gameID: game.id, commentID: comment.id)
            guard epoch == viewerEpoch, !Task.isCancelled else { return }
            deletingCommentIDs.remove(comment.id)
            comments.removeAll { $0.id == comment.id }
            onCountChange?(-1)
            unconfirmedDeletionIDs.remove(comment.id)
            errorMessage = nil
            isLoadFailure = false
        } catch {
            guard epoch == viewerEpoch, !Task.isCancelled else { return }
            deletingCommentIDs.remove(comment.id)
            unconfirmedDeletionIDs.insert(comment.id)
            isLoadFailure = false
            errorMessage = CommentsErrorPresentation.message(
                for: error, action: .delete, signedIn: !BackendConfig.currentUserID.isEmpty)
        }
    }
}

struct FeedPreferencesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let availableTopics: [String]
    let selectedTopics: Set<String>
    let onSave: ([String]) async -> Bool
    let onReset: () async -> Bool
    @State private var selected = Set<String>()
    @State private var isUpdating = false
    @State private var updateError: String?
    @State private var presentationEpoch = 0

    var body: some View {
        NavigationStack {
            List {
                Section("Hide topics") {
                    if availableTopics.isEmpty {
                        Text("Topics will appear here as games with topics enter your feed.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(availableTopics, id: \.self) { topic in
                        Toggle(topic, isOn: Binding(
                            get: { selected.contains(topic) },
                            set: { isMuted in
                                if isMuted { selected.insert(topic) }
                                else { selected.remove(topic) }
                            }
                        ))
                        .disabled(isUpdating)
                    }
                }
                if isUpdating {
                    Section {
                        ProgressView("Confirming your preferences…")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("feed.preferences.updating")
                    }
                }
                if let updateError {
                    Section {
                        Label(updateError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("feed.preferences.error")
                        Text("Your selections are still editable. Retry when the service is available.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        guard !isUpdating else { return }
                        isUpdating = true
                        updateError = nil
                        let epoch = presentationEpoch
                        Task {
                            let confirmed = await onSave(selected.sorted())
                            guard epoch == presentationEpoch else { return }
                            isUpdating = false
                            if confirmed {
                                dismiss()
                            } else {
                                updateError = "Couldn't confirm the new preferences. The sheet is still open."
                            }
                        }
                    } label: {
                        Label(isUpdating ? "Saving preferences…" : "Save preferences",
                              systemImage: isUpdating ? "arrow.triangle.2.circlepath" : "checkmark")
                            .frame(minHeight: 44)
                    }
                    .disabled(isUpdating)
                    .accessibilityIdentifier("feed.preferences.save")
                    Button(role: .destructive) {
                        guard !isUpdating else { return }
                        isUpdating = true
                        updateError = nil
                        let epoch = presentationEpoch
                        Task {
                            let confirmed = await onReset()
                            guard epoch == presentationEpoch else { return }
                            isUpdating = false
                            if confirmed {
                                selected.removeAll()
                                dismiss()
                            } else {
                                updateError = "Couldn't confirm resetting recommendations. Your selections are still shown."
                            }
                        }
                    } label: {
                        Label("Reset recommendations", systemImage: "arrow.counterclockwise")
                            .frame(minHeight: 44)
                    }
                    .disabled(isUpdating)
                    .accessibilityIdentifier("feed.preferences.reset")
                }
            }
            .navigationTitle("Tune your feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { selected = selectedTopics }
            .onReceive(NotificationCenter.default.publisher(
                for: .hephaestusBackendSessionDidChange
            )) { _ in
                // Drop private muted-topic selections as soon as the viewer
                // changes; a late old-account response cannot re-open it.
                presentationEpoch &+= 1
                selected.removeAll()
                updateError = nil
                isUpdating = false
                dismiss()
            }
        }
    }
}
