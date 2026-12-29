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

    /// The server names a remix after the original game.
    static func remixTitle(parentTitle: String) -> String {
        let title = parentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Remix" : "Remix: \(title)"
    }
}

/// What a creator reads after posting. A post is public at once; the backend
/// holds back only one whose words need a person to look first.
enum PublishedPostWords {
    static func message(what: String, waits: Bool) -> String {
        waits ? "Your \(what) needs a quick check before it shows in Discover. You can see where it stands in My Projects."
              : "Your \(what) is in Discover now. Anyone can play it."
    }
}

/// Remix a published game: check that its creator allows it, then one tap
/// builds a copy and posts it with a link back to the original.
struct RemixSheet: View {
    let parent: FeedGame

    @Environment(\.dismiss) private var dismiss
    @State private var stage: RemixStage = .checking
    @State private var workTask: Task<Void, Never>?
    @State private var playerRequest: PixiPlayerRequest?
    @State private var audience = CreateAudience.everyone
    @State private var requestName = CreateRequestName()
    @State private var isInReach = true
    /// The finished remix, when it could be read.
    @State private var remix: GameDetail?
    /// The gameplay the creator picks, for a parent that kept its recipe.
    @State private var gameplay: RemixGameplayDraft?
    @State private var catalog: GenreCatalog?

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
                Text("Your remix starts from this game's gameplay and is called \"\(RemixProgressPolicy.remixTitle(parentTitle: parent.title))\". \(CreatePostWords.makeNote(audience, pictures: 0, remix: true))")
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("remix.note")
                Picker("Who can see it", selection: $audience) {
                    ForEach(CreateAudience.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("remix.audience")
                Button {
                    startRemix()
                } label: {
                    Label(CreatePostWords.makeButton(audience, remix: true), systemImage: "arrow.triangle.2.circlepath")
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
                Text(isInReach ? CreatePostWords.making(audience) : CreatePostWords.outOfReach)
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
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
            if let check = remix?.play_check, let line = PlayCheckPresentation.passedLine(check) {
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
        Section {
            MadeGamePost(gameID: gameID, title: RemixProgressPolicy.remixTitle(parentTitle: parent.title),
                         remixParentID: parent.id, game: remix)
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
        var body = RemixGameBody(
            parent_game_id: parent.id, genre: gameplay?.genreChange,
            recipe_changes: gameplay.flatMap { $0.changes.isEmpty ? nil : $0.changes },
            post: audience == .everyone ? BackendAPI.PostPlan(idea: nil) : nil)
        body.request_id = requestName.name(for: body)
        isInReach = true
        let created: CreateGameResponse
        do {
            created = try await BackendAPI.shared.createRemix(body)
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(RemixOfferPolicy.errorMessage(for: error))
            return
        }
        switch await GameMaking.follow(created.job.job_id, onStatus: { stage = .generating($0) },
                                       onReach: { isInReach = $0 }) {
        case .ready(let game):
            requestName.finish()
            remix = game
            stage = .done(gameID: created.job.game_id)
        case .failed(let message):
            requestName.finish()
            stage = .failed(message)
        case .lost(let message):
            stage = .failed(message)
        case nil:
            break
        }
    }
}
