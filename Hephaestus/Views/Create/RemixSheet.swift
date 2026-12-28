import SwiftUI

/// Where a remix of a published game stands in the sheet.
enum RemixStage: Equatable {
    case signedOut
    case checking
    case eligible
    case ineligible(String)
    case generating(String)
    case done(gameID: String)
    case failed(String)
}

/// Words for the backend job status while a remix builds.
enum RemixProgressPolicy {
    static func label(for status: String) -> String {
        switch status {
        case "queued": return "Waiting for a builder…"
        case "awaiting_confirm": return "Confirming the design…"
        case "running": return "Building your remix…"
        default: return "Building your remix…"
        }
    }

    /// The remix is private until its creator publishes it, and the server
    /// names it after the original game.
    static func remixTitle(parentTitle: String) -> String {
        let title = parentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Remix" : "Remix: \(title)"
    }
}

/// What a creator reads after publishing. A post is public at once; the
/// backend holds back only one whose words need a person to look first.
enum PublishedPostWords {
    static func button(waits: Bool) -> String { waits ? "Waiting for a check" : "Published" }

    static func message(what: String, waits: Bool) -> String {
        waits ? "Your \(what) needs a quick check before it shows in Discover. You can see where it stands in My Projects."
              : "Your \(what) is in Discover now. Anyone can play it."
    }
}

/// Remix a published game: check that its creator allows it, build a
/// private copy, play it, then publish it with a link back to the original.
struct RemixSheet: View {
    let parent: FeedGame

    @Environment(\.dismiss) private var dismiss
    @State private var stage: RemixStage = .checking
    @State private var workTask: Task<Void, Never>?
    @State private var playerRequest: PixiPlayerRequest?
    @State private var caption = ""
    @State private var topics = ""
    @State private var allowRemixes = true
    @State private var hasPublicPublishConsent = false
    @State private var isPublishing = false
    @State private var publishGate = CreatePublishAttemptGate()
    @State private var publishMessage: String?
    @State private var publishWaits = false
    /// The gameplay the creator picks, for a parent that kept its recipe.
    @State private var gameplay: RemixGameplayDraft?
    @State private var catalog: GenreCatalog?
    @State private var playCheck: PlayCheckResult?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("REMIX OF")
                            .font(.caption2.weight(.bold))
                            .tracking(0.7)
                            .foregroundStyle(ArcadePulseTheme.neonMagenta)
                        Text(parent.title)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("remix.parent")
                }
                content
            }
            .scrollContentBackground(.hidden)
            .background(ArcadePulseTheme.canvas)
            .navigationTitle("Remix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isPublishing)
                        .accessibilityIdentifier("remix.close")
                }
            }
        }
        .accessibilityIdentifier("remix.sheet")
        .task { await checkEligibility() }
        .onDisappear { workTask?.cancel() }
        .fullScreenCover(item: $playerRequest) { req in
            PixiPlayerSheet(gameID: req.gameID, title: req.title)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .signedOut:
            Section {
                Text("Sign in from Profile to remix games.")
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityIdentifier("remix.signInHint")
            }
        case .checking:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Checking whether this game can be remixed…")
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                }
                .accessibilityIdentifier("remix.checking")
            }
        case .eligible:
            if let current = gameplay {
                RemixGameplayEditor(
                    draft: Binding(get: { gameplay ?? current }, set: { gameplay = $0 }),
                    catalog: catalog)
            }
            Section {
                Text("Your remix starts from this game's gameplay and is called \"\(RemixProgressPolicy.remixTitle(parentTitle: parent.title))\". It stays private until you publish it.")
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    startRemix()
                } label: {
                    Label("Make my remix", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("remix.generate")
            }
        case .ineligible(let message):
            Section {
                Label(message, systemImage: "hand.raised")
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityIdentifier("remix.ineligible")
            }
        case .generating(let status):
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(RemixProgressPolicy.label(for: status))
                }
                .accessibilityIdentifier("remix.generating")
            }
        case .failed(let message):
            Section {
                Text(message)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("remix.error")
                Button("Try again") {
                    Task { await checkEligibility() }
                }
                .accessibilityIdentifier("remix.retry")
            }
        case .done(let gameID):
            doneSections(gameID: gameID)
        }
    }

    @ViewBuilder
    private func doneSections(gameID: String) -> some View {
        Section {
            if let check = playCheck, let line = PlayCheckPresentation.passedLine(check) {
                Label(line, systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .accessibilityIdentifier("remix.playCheck")
            }
            Button {
                playerRequest = PixiPlayerRequest(
                    gameID: gameID,
                    title: RemixProgressPolicy.remixTitle(parentTitle: parent.title))
            } label: {
                Label("Play your remix", systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("remix.play")
        }
        Section("Share it with the community") {
            TextField("Add a caption", text: $caption, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityIdentifier("remix.publish.caption")
            TextField("Topics, separated by commas", text: $topics)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("remix.publish.topics")
            Toggle("Let others remix this game", isOn: $allowRemixes)
                .disabled(isPublishing || publishGate.state != .ready)
                .accessibilityIdentifier("remix.publish.allowRemixes")
            Text("Publishing puts this remix in Discover right away, with its caption, topics and a link to the original. Anyone can see and play it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("I agree to share this game with everyone",
                   isOn: $hasPublicPublishConsent)
                .accessibilityIdentifier("remix.publicPublishConsent")
            if let publishMessage {
                Text(publishMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("remix.publish.status")
            }
            Button {
                Task { await publish(gameID: gameID) }
            } label: {
                if isPublishing {
                    ProgressView()
                } else if publishGate.state == .acknowledged {
                    Label(PublishedPostWords.button(waits: publishWaits), systemImage: "checkmark.circle.fill")
                } else if publishGate.state == .unconfirmed {
                    Label("Submission unconfirmed", systemImage: "exclamationmark.circle")
                } else {
                    Label("Publish remix", systemImage: "paperplane.fill")
                }
            }
            .disabled(!PlayableExpression.canPublishPublicly(
                        hasConsent: hasPublicPublishConsent, isPublishing: isPublishing) ||
                      !publishGate.canBegin(for: gameID))
            .accessibilityIdentifier("remix.publish.action")
        }
    }

    // MARK: - Work

    private func checkEligibility() async {
        guard RemixOfferPolicy.offer(viewerID: BackendConfig.currentUserID) == .check else {
            stage = .signedOut
            return
        }
        stage = .checking
        do {
            let eligibility = try await BackendAPI.shared.fetchRemixEligibility(gameID: parent.id)
            guard !Task.isCancelled else { return }
            if eligibility.eligible, gameplay == nil, let recipe = parent.recipe {
                gameplay = RemixGameplayDraft(parent: recipe)
                // Names for the ways to play; without a catalog the
                // editor offers pace, goal and lives only.
                catalog = try? await BackendAPI.shared.fetchGenres()
                guard !Task.isCancelled else { return }
            }
            stage = eligibility.eligible
                ? .eligible
                : .ineligible(RemixOfferPolicy.ineligibleMessage(eligibility.reason))
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(RemixOfferPolicy.errorMessage(for: error))
        }
    }

    private func startRemix() {
        guard stage == .eligible else { return }
        stage = .generating("queued")
        workTask?.cancel()
        workTask = Task { await generate() }
    }

    private func generate() async {
        let created: CreateGameResponse
        do {
            created = try await BackendAPI.shared.createRemix(
                parentGameID: parent.id,
                genre: gameplay?.genreChange,
                changes: gameplay?.changes)
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(RemixOfferPolicy.errorMessage(for: error))
            return
        }
        var confirmed = false
        var interval = Duration.milliseconds(750)
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            interval = .seconds(2)
            do {
                let job = try await BackendAPI.shared.fetchJob(id: created.job.job_id)
                guard !Task.isCancelled else { return }
                switch job.status {
                case "awaiting_confirm":
                    if !confirmed {
                        confirmed = true
                        try await BackendAPI.shared.confirmGame(id: job.game_id)
                    }
                    stage = .generating(job.status)
                case "done":
                    playCheck = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id).play_check
                    stage = .done(gameID: job.game_id)
                    return
                case "failed":
                    // A failed play check has its own words; the job's
                    // error text is never shown.
                    let check = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id).play_check
                    stage = .failed(PlayCheckPresentation.failureMessage(check)
                                    ?? CreateErrorPresentation.failedJobMessage())
                    return
                default:
                    stage = .generating(job.status)
                }
            } catch {
                guard !Task.isCancelled else { return }
                stage = .failed(CreateErrorPresentation.message(
                    for: error, stage: confirmed ? .confirm : .poll))
                return
            }
        }
    }

    private func publish(gameID: String) async {
        guard PlayableExpression.canPublishPublicly(
                hasConsent: hasPublicPublishConsent, isPublishing: isPublishing),
              publishGate.begin(for: gameID) else { return }
        isPublishing = true
        defer { isPublishing = false }
        let topicList = topics.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        do {
            let post = try await BackendAPI.shared.publishPost(
                gameID: gameID, caption: caption, topics: topicList,
                remixParentID: parent.id, allowRemixes: allowRemixes)
            publishGate.acknowledge(for: gameID)
            publishWaits = post.moderationStatus == "pending"
            publishMessage = PublishedPostWords.message(what: "remix", waits: publishWaits)
        } catch {
            // A lost response may still have published; never resend blindly.
            publishGate.markUnconfirmed(for: gameID)
            publishMessage = CreateErrorPresentation.message(for: error, stage: .publish)
        }
    }
}
