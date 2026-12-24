import PhotosUI
import SwiftUI
import UIKit

/// Explicit contrast policy shared by the real public caption and topic
/// controls. Same verified dark palette as the original Create keywords
/// input, without changing user text, permission gates or server POST paths.
enum ArcadePulseCreateFieldTokens {
    static let promptOpacity = 0.84
    static let outlineOpacity = 0.60
    static let minimumHeight: CGFloat = 48
}

struct ArcadePulseCreatePublishFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body)
            .foregroundStyle(ArcadePulseTheme.textPrimary)
            .tint(ArcadePulseTheme.electricViolet)
            .textFieldStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: ArcadePulseCreateFieldTokens.minimumHeight)
            .background(
                ArcadePulseTheme.canvas,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        Color.white.opacity(ArcadePulseCreateFieldTokens.outlineOpacity),
                        lineWidth: 1
                    )
            }
    }
}


/// A private photo transfer may finish after a later selection, cancellation,
/// or a deliberate reset. Only the current valid decoded selection can be
/// installed as the drawing the person consents to upload.
enum CreatePhotoSelectionPolicy {
    static func mayCommitLoadedImage(
        requestEpoch: Int,
        currentEpoch: Int,
        hasBytes: Bool,
        hasDecodedPreview: Bool,
        wasCancelled: Bool
    ) -> Bool {
        requestEpoch == currentEpoch && hasBytes && hasDecodedPreview && !wasCancelled
    }
}

/// Public UI messages never interpolate raw generator responses, private
/// image URLs, account tokens, status text or arbitrary job.error contents.
/// A publish timeout is ambiguous and must never claim receipt or nonreceipt.
enum CreateErrorPresentation {
    enum Stage { case analyze, generate, poll, confirm, publish }

    static func message(for error: Error, stage: Stage) -> String {
        let operation: String
        switch stage {
        case .analyze: operation = "Drawing analysis"
        case .generate: operation = "Game generation"
        case .poll: operation = "Game progress"
        case .confirm: operation = "Game confirmation"
        case .publish: operation = "Public submission"
        }
        if let api = error as? APIError, case let .badStatus(status) = api {
            switch status {
            case 401:
                return "Your session has expired. Sign in again from Profile, then retry."
            case 403:
                return "This account isn't permitted to complete this step."
            case 429:
                return "Too many requests. Try again in a little while."
            default:
                break
            }
        }
        // Any transport interruption after tapping Publish can have reached
        // the server even when no response was received. Require real project
        // status reconciliation before suggesting another POST.
        if case .publish = stage {
            return "Couldn't confirm whether your game was submitted. Check its status in My Projects before trying again."
        }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You're offline. Reconnect before trying again."
            case .secureConnectionFailed, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot:
                return "A secure connection couldn't be established. Check your network."
            case .timedOut:
                return operation + " is taking too long. Check your connection."
            default:
                break
            }
        }
        return operation + " isn't available right now. Please try again."
    }

    /// A server-reported job failure is genuine, but its payload can contain
    /// private implementation details. Never put job.error in native UI.
    static func failedJobMessage() -> String {
        "The game generator reported that this job failed. Return to Create to try again."
    }
}

/// Active Create-screen guard against duplicate public POSTs while the server
/// receipt is unknown. This is intentionally not a durable cross-launch journal;
/// authoritative server reconciliation remains a separate contract (#412).
struct CreatePublishAttemptGate {
    enum State: Equatable { case ready, inFlight, acknowledged, unconfirmed }
    private(set) var state: State = .ready
    private(set) var gameID: String?

    func canBegin(for gameID: String) -> Bool {
        !gameID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        state == .ready && (self.gameID == nil || self.gameID == gameID)
    }

    mutating func begin(for gameID: String) -> Bool {
        guard canBegin(for: gameID) else { return false }
        self.gameID = gameID
        state = .inFlight
        return true
    }

    mutating func acknowledge(for gameID: String) {
        guard self.gameID == gameID, state == .inFlight else { return }
        state = .acknowledged
    }

    mutating func markUnconfirmed(for gameID: String) {
        guard self.gameID == gameID, state == .inFlight else { return }
        state = .unconfirmed
    }

    mutating func resetForNewLocalGame() {
        self = CreatePublishAttemptGate()
    }
}

/// One-shot source-owned host Profile handoff. Native destination changes
/// cannot happen underneath a still-presented Creator Studio sheet.
struct CreatorStudioProfileDismissGate {
    private(set) var pendingProfileRoute = false

    mutating func requestAfterStudioDismiss() -> Bool {
        guard !pendingProfileRoute else { return false }
        pendingProfileRoute = true
        return true
    }

    mutating func consumeAfterStudioDismiss() -> Bool {
        guard pendingProfileRoute else { return false }
        pendingProfileRoute = false
        return true
    }
}

/// A failed image-analysis request may have reached the service. This
/// policy only permits editing the existing local drawing; it never
/// authorizes automatically sending another network write.
enum CreateDrawingRecoveryPolicy {
    enum FailureSource { case imageAnalysis, uncertainRemoteWork }

    static func canEditOriginalDrawing(
        after source: FailureSource,
        hasImageData: Bool,
        hasDecodedPreview: Bool
    ) -> Bool {
        if case .imageAnalysis = source {
            return hasImageData && hasDecodedPreview
        }
        return false
    }

    static func manualRetryNotice(
        priorAnalysisOutcomeUnconfirmed: Bool,
        hasSourceImage: Bool
    ) -> String? {
        guard priorAnalysisOutcomeUnconfirmed && hasSourceImage else { return nil }
        return "The previous analysis may have reached the service. Analyze again starts a new request; it does not resume the earlier one."
    }

    /// No raw server URL, token, upload path or localized error is disclosed.
    static let safeAnalysisFailureMessage =
        "Couldn't confirm whether your drawing was analyzed. Your drawing is still on this device."
}

/// One-screen Create: a typed idea alone makes a game; a picture needs the
/// creator's upload consent first. The idea is the one line a creator
/// writes, bounded like the backend bounds it.
enum CreateMakePolicy {
    static let maxIdeaCharacters = 280

    static func trimmedIdea(_ idea: String) -> String {
        idea.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clamp typed or pasted text to the backend's limit.
    static func bounded(_ idea: String) -> String {
        idea.count > maxIdeaCharacters ? String(idea.prefix(maxIdeaCharacters)) : idea
    }

    static func canMake(idea: String, hasImage: Bool, hasSourceConsent: Bool, isPreparingSource: Bool) -> Bool {
        if isPreparingSource { return false }
        if hasImage {
            // A picked picture is only ever uploaded with consent, even when
            // an idea is typed too.
            return PlayableExpression.canSubmitSource(hasImage: true, hasConsent: hasSourceConsent)
        }
        return !trimmedIdea(idea).isEmpty
    }

    /// The idea line offered on the publish form: what the creator typed,
    /// or nothing. Never the backend's guess about a picture.
    static func initialIdeaLine(typedIdea: String) -> String {
        trimmedIdea(typedIdea).split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

/// Quick start: what a creator's picks send. Every question has an answer
/// from the start, so there is always something to make.
enum CreateGuidedPolicy {
    static func request(
        _ selection: TemplateSelection, title: String, catalog: TemplateCatalog
    ) -> (template: BackendAPI.TemplatePick, style: String?)? {
        guard let play = selection.readyMadePlay(in: catalog),
              let pack = selection.readyMadePack(in: catalog) else { return nil }
        let name = CreateContentPolicy.bounded(CreateContentPolicy.cleaned(title), max: CreateContentPolicy.maxTitle)
        return (BackendAPI.TemplatePick(play: play.id, pack: pack.id, title: name.isEmpty ? nil : name,
                                        answers: answers(selection, play: play, catalog: catalog)),
                selection.style(for: play, in: catalog)?.id)
    }

    /// What a creator said about how their own game should play. Nothing
    /// is sent when they left it all open, so their idea decides.
    static func ownRequest(_ selection: TemplateSelection, catalog: TemplateCatalog) -> BackendAPI.TemplatePick? {
        let pick = BackendAPI.TemplatePick(
            play: selection.playID, pack: selection.packID,
            answers: answers(selection, play: catalog.play(selection.playID), catalog: catalog))
        return pick == BackendAPI.TemplatePick() ? nil : pick
    }

    private static func answers(
        _ selection: TemplateSelection, play: TemplateCatalog.Play?, catalog: TemplateCatalog
    ) -> (String) -> [String] {
        return { id in
            guard let question = catalog.questions.first(where: { $0.id == id }) else { return [] }
            return selection.picked(question, play: play, in: catalog)
        }
    }

    /// The page before or after one, among the pages the backend asks.
    static func neighbor(of step: TemplateStep, by offset: Int, in catalog: TemplateCatalog) -> TemplateStep? {
        let steps = catalog.steps
        guard let at = steps.firstIndex(of: step), steps.indices.contains(at + offset) else { return nil }
        return steps[at + offset]
    }
}

/// Answer a few questions, type an idea or pick a picture → the game is made and opens to play →
/// publish with the idea line on its card.
struct CreateView: View {
    let onOpenProfile: () -> Void

    init(onOpenProfile: @escaping () -> Void = {}) {
        self.onOpenProfile = onOpenProfile
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    enum Phase {
        case pick
        case analyzing
        case starting
        case generating(JobStatus)
        case done(gameID: String)
        case failed(String)
    }

    @State private var phase: Phase = .pick
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var photoSelectionEpoch = 0
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var photoSelectionError: String?
    /// The creator's pictures, in the order they were added. A backend
    /// that can't read content kits gets at most one.
    @State private var pictures: [CreatePicture] = []
    @State private var story = CreateStoryDraft()
    @State private var showsStory = false
    @State private var kitSupport = ContentKitSupport.unknown
    /// The last Make sent a content kit; its pieces are still here to edit.
    @State private var lastMakeUsedKit = false
    @State private var hasSourceConsent = false
    @State private var hasPublicPublishConsent = false
    /// Sent with publish as allow_remixes. The backend only lets other
    /// players remix a post whose creator allowed it.
    @State private var allowRemixes = true
    @State private var ideaText = ""
    @State private var publishIdea = ""
    @State private var autoPlayedGameID: String?
    /// The publish-time play check of the finished game, when one ran.
    @State private var playCheck: PlayCheckResult?
    @State private var publishCaption = ""
    @State private var publishTopics = ""
    @State private var publishMessage: String?
    @State private var isPublishing = false
    @State private var publishAttemptGate = CreatePublishAttemptGate()
    @State private var playerRequest: PixiPlayerRequest?
    @State private var showsProjects = false
    @State private var studioProfileDismissGate = CreatorStudioProfileDismissGate()
    @State private var failedDrawingAnalysis = false
    @State private var priorAnalysisOutcomeUnconfirmed = false
    @State private var showsDiscardDrawingConfirmation = false
    @State private var genreCatalog: GenreCatalog?
    @State private var genreSelection = GenreStyleSelection()
    /// The guided questions, on a backend that has them.
    @State private var templates: TemplateCatalog?
    /// Whether to wait for them any longer before showing the form.
    @State private var templatesDecided = false
    /// Quick start: a game from a few picks. Otherwise it is made from the
    /// creator's own idea, pictures and story.
    @State private var isGuided = false
    @State private var guidedStep = TemplateStep.play
    @State private var guidedPicks = TemplateSelection()
    @State private var guidedTitle = ""
    @State private var ownPicks = TemplateSelection()
    @State private var lastMakeWasGuided = false
    /// On-device preparation of the picked sources: a video's sharpest
    /// frame, and a photo's subject lifted onto white when that helps.
    @State private var isPreparingSource = false

    private var acceptsKit: Bool { kitSupport == .supported }

    private var usesKit: Bool {
        acceptsKit && CreateContentPolicy.usesKit(pictures: pictures, draft: story)
    }

    /// How many more pictures may be picked now. Without kits a new pick
    /// replaces the one picture, as before.
    private var pickLimit: Int {
        acceptsKit ? max(1, CreateContentPolicy.maxPictures - pictures.count) : 1
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .pick:
                    pickView
                case .analyzing:
                    ProgressView("Reading your picture…")
                        .accessibilityIdentifier("create.progress")
                case .starting:
                    ProgressView("Making your game…")
                        .accessibilityIdentifier("create.progress")
                case .generating(let job):
                    ProgressView("Making your game…")
                        .accessibilityIdentifier("create.progress")
                        .task(id: job.job_id) { await pollJob(job.job_id) }
                case .done(let gameID):
                    doneView(gameID: gameID)
                        .onAppear {
                            // Straight into play: the finished game opens once.
                            if autoPlayedGameID != gameID {
                                autoPlayedGameID = gameID
                                playerRequest = PixiPlayerRequest(gameID: gameID, title: "Your game")
                            }
                        }
                case .failed(let message):
                    ScrollView {
                        VStack(spacing: 16) {
                            Text("Something went wrong").font(.headline)
                            Text(message)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("create.error.message")
                            if CreateDrawingRecoveryPolicy.canEditOriginalDrawing(
                                after: failedDrawingAnalysis ? .imageAnalysis : .uncertainRemoteWork,
                                hasImageData: !pictures.isEmpty,
                                hasDecodedPreview: !pictures.isEmpty
                            ) {
                                Text("Your drawing and its settings are still available on this device.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button("Keep drawing and edit") {
                                    // Return to the local editor, never replay an ingest POST.
                                    failedDrawingAnalysis = false
                                    phase = .pick
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minWidth: 180, minHeight: 48)
                                .accessibilityIdentifier("create.failure.keepDrawing")
                            }
                            if lastMakeWasGuided {
                                Button("Change your picks") { phase = .pick }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minWidth: 180, minHeight: 48)
                                    .accessibilityIdentifier("create.failure.editPicks")
                            } else if lastMakeUsedKit {
                                // Pictures, names and story are a lot to lose.
                                // This only goes back to them; it sends nothing.
                                Text("Your pictures and story are still here.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button("Edit and try again") { phase = .pick }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minWidth: 180, minHeight: 48)
                                    .accessibilityIdentifier("create.failure.editContent")
                            } else if pictures.isEmpty && !CreateMakePolicy.trimmedIdea(ideaText).isEmpty {
                                // A game made from words keeps the words: go
                                // back to Create with the idea still typed.
                                Button("Edit idea and try again") { phase = .pick }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minWidth: 180, minHeight: 48)
                                    .accessibilityIdentifier("create.failure.editIdea")
                            }
                            Button(discardTitle, role: .destructive) {
                                if lastMakeWasGuided || (pictures.isEmpty && !lastMakeUsedKit) { reset() }
                                else { showsDiscardDrawingConfirmation = true }
                            }
                            .buttonStyle(.bordered)
                            .frame(minWidth: 180, minHeight: 48)
                            .accessibilityIdentifier("create.failure.discard")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                    // Present a destructive confirmation ONLY from the failed
                    // drawing view. An always-installed dialog on the same
                    // root presenter as the real Studio sheet can swallow
                    // the normal Projects tap on iPhone.
                    .confirmationDialog(
                        lastMakeUsedKit ? "Discard your pictures and story?"
                            : "Discard your selected drawing and settings?",
                        isPresented: $showsDiscardDrawingConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Discard and start over", role: .destructive) { reset() }
                        Button(lastMakeUsedKit ? "Keep them" : "Keep drawing", role: .cancel) {}
                    } message: {
                        Text("This removes your pictures and inputs from Create. A request already sent to the service may still exist.")
                    }
                }
            }
            .navigationTitle("Create")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $playerRequest) { req in
                PixiPlayerSheet(gameID: req.gameID, title: req.title)
            }
            .sheet(isPresented: $showsProjects, onDismiss: {
                // The root Profile destination must own the screen after the
                // real Studio sheet has fully completed native dismissal.
                if studioProfileDismissGate.consumeAfterStudioDismiss() {
                    onOpenProfile()
                }
            }) {
                CreatorStudioView(onOpenProfile: {
                    if studioProfileDismissGate.requestAfterStudioDismiss() {
                        showsProjects = false
                    }
                })
            }
        }
    }

    private var discardTitle: String {
        if lastMakeWasGuided { return "Start over" }
        if lastMakeUsedKit { return "Discard and start over" }
        return pictures.isEmpty ? "Start over" : "Discard drawing and start over"
    }

    /// One screen: type an idea, optionally add pictures (uploaded only
    /// with consent) and a story, and Make goes straight to a playable
    /// game. Publishing,
    /// with the idea line, is a separate consented step after playing.
    private var pickView: some View {
        ScrollViewReader { scroll in
            pickPage
                .onChange(of: guidedStep) { _, _ in scroll.scrollTo("create.top", anchor: .top) }
        }
    }

    private var pickPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Label("ARCADE PULSE • CREATE", systemImage: "sparkles")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(ArcadePulseTheme.neonMagenta)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if horizontalSizeClass != .regular {
                            // Navigation-bar toolbar buttons were only 36pt on
                            // the real iPhone simulator. This in-content CTA
                            // retains a measured 48pt tap area without adding
                            // an extra row ahead of consent.
                            Button {
                                showsProjects = true
                            } label: {
                                Label("Projects", systemImage: "square.stack.3d.up")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .tint(ArcadePulseTheme.electricViolet)
                            .accessibilityLabel("My projects")
                            .accessibilityIdentifier("create.myProjects")
                        }
                    }
                    // The guided pages show the game itself up here.
                    if !isGuided {
                        Text("Your idea. Your game.")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(acceptsKit
                             ? "Type an idea, add your own pictures and story, and play it right away. You choose when to publish."
                             : "Type an idea, add a picture if you like, and play it right away. You choose when to publish.")
                            .font(.subheadline)
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .id("create.top")
                // The Projects button is now inside the header. A combined
                // accessibility element would swallow that interactive child.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("create.pick.hero")

                if !templatesDecided {
                    // The questions arrive in a moment; showing the other
                    // form first would make the screen jump.
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityIdentifier("create.loading")
                } else {
                    if templates != nil { modeSwitch }
                    if let templates, isGuided {
                        TemplatePicker(catalog: templates, step: $guidedStep, selection: $guidedPicks,
                                       title: $guidedTitle)
                    } else {
                        ownContentFields
                        ownMakeSection
                    }
                }
            }
            .frame(maxWidth: horizontalSizeClass == .regular ? 760 : 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ArcadePulseTheme.canvas)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("create.pick.root")
        .task { await loadTemplates() }
        .task { await loadGenreCatalog() }
        .task { await loadKitSupport() }
        .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
            // A signed-out person can't be told; ask again after sign-in.
            Task { await loadKitSupport() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Every question already has an answer, so Make is always one
            // tap away, wherever the creator has scrolled to.
            if isGuided, let templates {
                guidedBar(templates)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 760 : 520)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(ArcadePulseTheme.canvas)
            }
        }
    }

    /// One page back, one page on, and Make on every page. Side by side
    /// where they fit; large text stacks them.
    private func guidedBar(_ catalog: TemplateCatalog) -> some View {
        let back = CreateGuidedPolicy.neighbor(of: guidedStep, by: -1, in: catalog)
        let next = CreateGuidedPolicy.neighbor(of: guidedStep, by: 1, in: catalog)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if let back { backButton(back) }
                if let next { nextButton(next) }
                makeButton
            }
            VStack(spacing: 8) {
                makeButton
                HStack(spacing: 10) {
                    if let back { backButton(back) }
                    if let next { nextButton(next) }
                }
            }
        }
    }

    private func backButton(_ step: TemplateStep) -> some View {
        Button { guidedStep = step } label: {
            Image(systemName: "chevron.left")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .frame(minWidth: 50, minHeight: 50)
                .background(ArcadePulseTheme.raisedSurface,
                            in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(step.name)")
        .accessibilityIdentifier("create.back")
    }

    private func nextButton(_ step: TemplateStep) -> some View {
        Button { guidedStep = step } label: {
            HStack(spacing: 6) {
                Text(step.name).lineLimit(1)
                Image(systemName: "chevron.right")
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(ArcadePulseTheme.raisedSurface,
                        in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
            .overlay {
                RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius)
                    .strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Next: \(step.name)")
        .accessibilityIdentifier("create.next")
    }

    /// Answer a few questions, or bring your own idea, pictures and story.
    private var modeSwitch: some View {
        HStack(spacing: 8) {
            modeButton("Quick start", icon: "bolt.fill", id: "create.mode.guided", guided: true)
            modeButton("Your own", icon: "pencil.and.outline", id: "create.mode.own", guided: false)
        }
        .accessibilityElement(children: .contain)
    }

    private func modeButton(_ title: String, icon: String, id: String, guided: Bool) -> some View {
        let isOn = isGuided == guided
        return Button { isGuided = guided } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isOn ? Color.black : Color.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isOn ? Color.white : ArcadePulseTheme.raisedSurface,
                            in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// The creator's own idea, pictures and story.
    @ViewBuilder
    private var ownContentFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your game idea")
                .font(.headline)
                .foregroundStyle(.white)
            TextField(
                "Your game idea",
                text: $ideaText,
                prompt: Text("A cat who catches fish and dodges crabs")
                    .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity))
            )
            .submitLabel(.done)
            .modifier(ArcadePulseCreatePublishFieldStyle())
            .onChange(of: ideaText) { _, newValue in
                let bounded = CreateMakePolicy.bounded(newValue)
                if bounded != newValue { ideaText = bounded }
            }
            .accessibilityLabel("Your game idea")
            .accessibilityHint("Who is the hero, what do they catch, and what do they dodge?")
            .accessibilityIdentifier("create.idea")
            Text("Say who the hero is, what they catch and what they dodge.")
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        if acceptsKit {
            ForEach(Array(pictures.enumerated()), id: \.element.id) { index, picture in
                CreatePictureCard(
                    picture: binding(to: picture),
                    number: index + 1,
                    canPick: { CreateContentPolicy.canPick($0, for: picture.id, in: pictures) },
                    onPickRole: { CreateContentPolicy.setRole($0, for: picture.id, in: &pictures) },
                    onRemove: { removePicture(picture.id) }
                )
            }
        }

        if !acceptsKit || pictures.count < CreateContentPolicy.maxPictures {
            PhotosPicker(selection: $pickerItems, maxSelectionCount: pickLimit,
                         matching: .any(of: [.images, .videos])) {
                Label(pickerTitle, systemImage: "photo.badge.plus")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ArcadePulseTheme.raisedSurface,
                                in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius)
                            .strokeBorder(ArcadePulseTheme.subtleBorder, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            // Another pick now would drop the ones still loading.
            .disabled(acceptsKit && isPreparingSource)
            .accessibilityIdentifier("create.pick.chooseDrawing")
            .onChange(of: pickerItems) { _, picked in
                guard !picked.isEmpty else { return }
                // The picker starts empty next time: what was picked
                // now lives in `pictures`.
                pickerItems = []
                addPictures(picked)
            }
        }
        if isPreparingSource || (!acceptsKit && !pictures.isEmpty) {
            ZStack {
                RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [ArcadePulseTheme.raisedSurface,
                                 ArcadePulseTheme.electricViolet.opacity(0.28),
                                 ArcadePulseTheme.canvas],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                if isPreparingSource {
                    VStack(spacing: 12) {
                        ProgressView("Preparing your picture…")
                            .foregroundStyle(.white)
                        // A photo still in iCloud can take a while.
                        Button("Cancel") { cancelPreparing() }
                            .buttonStyle(.bordered)
                            .frame(minHeight: ArcadePulseTheme.minimumTarget)
                            .accessibilityIdentifier("create.pick.cancelPreparing")
                    }
                } else if let picture = pictures.first {
                    Image(uiImage: picture.uploadPreview)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                        .accessibilityLabel("Selected picture preview")
                }
            }
            .frame(height: horizontalSizeClass == .regular ? 320 : 200)
            .overlay {
                RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous)
                    .strokeBorder(ArcadePulseTheme.subtleBorder, lineWidth: 1)
            }
        }
        if !acceptsKit, let picture = pictures.first {
            if let sourceNote = picture.sourceNote {
                Label(sourceNote, systemImage: "film")
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.pick.sourceNote")
            }
            if picture.cutout != nil {
                Toggle("Use just the subject, cut out of the background", isOn: firstPictureUsesCutout)
                    .tint(ArcadePulseTheme.electricViolet)
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("create.pick.subjectCutout")
            }
        }
        if let photoSelectionError {
            Text(photoSelectionError)
                .font(.subheadline)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("create.pick.selectionError")
        }

        if !pictures.isEmpty {
            // Upload consent appears with the picture it is about; a
            // game made from words alone uploads no picture.
            VStack(alignment: .leading, spacing: 10) {
                Toggle(pictures.count > 1
                       ? "I have permission to use these images and agree to upload them for game generation"
                       : "I have permission to use this image and agree to upload it for game generation",
                       isOn: $hasSourceConsent)
                    .tint(ArcadePulseTheme.electricViolet)
                    .accessibilityIdentifier("create.sourceConsent")
                Text(pictures.count > 1
                     ? "Your images are sent to the service for analysis and game generation. Public sharing requires separate consent later."
                     : "Your image is sent to the service for analysis and game generation. Public sharing requires separate consent later.")
                    .font(.caption)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.sourceConsent.disclosure")
            }
            .padding(16)
            .background(ArcadePulseTheme.surface,
                        in: RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius))
            .foregroundStyle(.white)
        }

        if acceptsKit {
            DisclosureGroup(isExpanded: $showsStory) {
                CreateStoryEditor(draft: $story, hasPictures: !pictures.isEmpty)
                    .padding(.top, 8)
            } label: {
                Label(CreateContentPolicy.storySummary(story, hasPictures: !pictures.isEmpty),
                      systemImage: "text.book.closed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("create.story")
            }
            .tint(ArcadePulseTheme.electricViolet)
        }

        if let templates {
            DisclosureGroup {
                TemplateOwnContentPicker(catalog: templates, selection: $ownPicks)
                    .padding(.top, 8)
            } label: {
                Label("How it plays and looks (optional)", systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
            }
            .tint(ArcadePulseTheme.electricViolet)
            .accessibilityIdentifier("create.ownPicks")
        } else if let genreCatalog {
            DisclosureGroup {
                GenreStylePicker(catalog: genreCatalog, selection: $genreSelection)
                    .padding(.top, 8)
            } label: {
                Label("Game type and look (optional)", systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
            }
            .tint(ArcadePulseTheme.electricViolet)
            .accessibilityIdentifier("create.genreStyle")
        }
    }

    @ViewBuilder
    private var ownMakeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let warning = CreateDrawingRecoveryPolicy.manualRetryNotice(
                priorAnalysisOutcomeUnconfirmed: priorAnalysisOutcomeUnconfirmed,
                hasSourceImage: !pictures.isEmpty
            ) {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.pick.analysisRetryNotice")
            }
            makeButton
            Text(makeHint)
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("create.make.hint")
        }

        HStack(spacing: 8) {
            stepChip("1 • Idea or picture", icon: "lightbulb")
            stepChip("2 • Play", icon: "gamecontroller")
            stepChip("3 • Share", icon: "paperplane")
        }
        .accessibilityElement(children: .combine)
    }

    private var makeButton: some View {
        Button {
            Task { await make() }
        } label: {
            Label("Make my game", systemImage: "sparkles")
                .font(.headline.weight(.bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(ArcadePulseTheme.playGradient(),
                            in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
        }
        .buttonStyle(.plain)
        .disabled(!canMake)
        .opacity(canMake ? 1 : 0.45)
        .accessibilityIdentifier("create.make")
    }

    private var canMake: Bool {
        if isGuided { return templates != nil }
        if usesKit {
            // Pictures are only ever uploaded with consent.
            return !isPreparingSource && (pictures.isEmpty || hasSourceConsent) &&
                CreateContentPolicy.problem(hasPictures: !pictures.isEmpty, draft: story) == nil
        }
        return CreateMakePolicy.canMake(idea: ideaText, hasImage: !pictures.isEmpty,
                                        hasSourceConsent: hasSourceConsent,
                                        isPreparingSource: isPreparingSource)
    }

    private var makeHint: String {
        if !pictures.isEmpty && !hasSourceConsent {
            return pictures.count > 1
                ? "Turn on upload permission above to use your pictures."
                : "Turn on upload permission above to use your picture."
        }
        if usesKit, let problem = CreateContentPolicy.problem(hasPictures: !pictures.isEmpty, draft: story) {
            return problem
        }
        if !usesKit && pictures.isEmpty && CreateMakePolicy.trimmedIdea(ideaText).isEmpty {
            return "Type an idea or add a picture to start."
        }
        return "Your game opens to play as soon as it's ready."
    }

    private func stepChip(_ label: String, icon: String) -> some View {
        Label(label, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(ArcadePulseTheme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(ArcadePulseTheme.raisedSurface,
                        in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
    }

    /// Loads the short questions. A creator is never kept waiting for them:
    /// after three seconds the form for their own idea shows, and questions
    /// that come later only add the switch to Quick start.
    private func loadTemplates() async {
        guard templates == nil else { return }
        let patience = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { templatesDecided = true }
        }
        let loaded = try? await BackendAPI.shared.fetchTemplates()
        patience.cancel()
        // Leaving Create mid-way decides nothing; it asks again next time.
        guard !Task.isCancelled else { return }
        if let loaded, loaded.isUsable {
            templates = loaded
            if !templatesDecided { isGuided = !startsWithOwnContent }
        }
        templatesDecided = true
    }

    /// UI tests of a creator's own pictures start on that form.
    private var startsWithOwnContent: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--ui-test-create-sample-pictures")
        #else
        return false
        #endif
    }

    private func loadGenreCatalog() async {
        guard genreCatalog == nil else { return }
        genreCatalog = try? await BackendAPI.shared.fetchGenres()
    }

    /// Asks once whether this backend reads content kits. Until it says so
    /// (an older one, no network, signed out) Create stays as it was: an
    /// idea and one picture.
    private func loadKitSupport() async {
        guard kitSupport == .unknown else { return }
        let support = await BackendAPI.shared.fetchContentKitSupport()
        guard kitSupport == .unknown, !Task.isCancelled else { return }
        kitSupport = support
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-create-sample-pictures"),
           pictures.isEmpty {
            // Two drawings made here stand in for picks from the photo
            // library, which UI tests can't drive reliably. Everything
            // after the pick is the real flow.
            pictures = CreateSamplePictures.make()
        }
        #endif
    }

    private var pickerTitle: String {
        if pictures.isEmpty { return "Add a drawing, photo or video" }
        return acceptsKit ? "Add another picture" : "Change picture"
    }

    private var firstPictureUsesCutout: Binding<Bool> {
        Binding(
            get: { pictures.first?.usesCutout ?? true },
            set: { newValue in
                if !pictures.isEmpty { pictures[0].usesCutout = newValue }
            })
    }

    /// Found by id, so a removed picture's card can never write into the
    /// one that took its place.
    private func binding(to picture: CreatePicture) -> Binding<CreatePicture> {
        Binding(
            get: { pictures.first { $0.id == picture.id } ?? picture },
            set: { newValue in
                guard let i = pictures.firstIndex(where: { $0.id == picture.id }) else { return }
                pictures[i] = newValue
            })
    }

    private func cancelPreparing() {
        photoLoadTask?.cancel()
        photoLoadTask = nil
        photoSelectionEpoch &+= 1
        isPreparingSource = false
    }

    private func removePicture(_ id: UUID) {
        pictures.removeAll { $0.id == id }
        if pictures.isEmpty { hasSourceConsent = false }
        priorAnalysisOutcomeUnconfirmed = false
    }

    private func addPictures(_ items: [PhotosPickerItem]) {
        // Revocation happens BEFORE any await: consent given for the
        // pictures on screen never covers one that is still loading.
        photoLoadTask?.cancel()
        photoSelectionEpoch &+= 1
        let requestEpoch = photoSelectionEpoch
        hasSourceConsent = false
        priorAnalysisOutcomeUnconfirmed = false
        failedDrawingAnalysis = false
        photoSelectionError = nil
        // Never keep a former single drawing visible while its
        // replacement loads.
        if !acceptsKit { pictures = [] }
        let room = acceptsKit ? CreateContentPolicy.maxPictures - pictures.count : 1
        isPreparingSource = true
        photoLoadTask = Task {
            for item in items.prefix(room) {
                let kind = CreateSourceKind.from(contentTypes: item.supportedContentTypes)
                let loaded = await loadSource(item, kind: kind)
                // A stale or cancelled transfer must never put an
                // earlier private image behind the current consent.
                guard requestEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
                guard CreatePhotoSelectionPolicy.mayCommitLoadedImage(
                    requestEpoch: requestEpoch,
                    currentEpoch: photoSelectionEpoch,
                    hasBytes: loaded != nil,
                    hasDecodedPreview: loaded != nil,
                    wasCancelled: Task.isCancelled
                ), let picture = loaded else {
                    photoSelectionError = kind == .video
                        ? "Couldn't read a frame from this video. Choose another."
                        : "Couldn't open this drawing. Choose another image."
                    continue
                }
                // Consent may have been given for the pictures already
                // shown while this one was loading; it doesn't cover it.
                hasSourceConsent = false
                pictures.append(picture)
            }
            photoLoadTask = nil
            isPreparingSource = false
        }
    }

    /// Loads the picked item on device. A video becomes its sharpest frame;
    /// a picture is made upright and bounded. Either way the subject is
    /// lifted out when that helps. Nothing here touches the network.
    private func loadSource(_ item: PhotosPickerItem, kind: CreateSourceKind)
        async -> CreatePicture? {
        let still: CGImage?
        var note: String?
        switch kind {
        case .video:
            guard let movie = try? await item.loadTransferable(type: CreatePickedMovie.self) else { return nil }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            still = try? await Task.detached(priority: .userInitiated) {
                try await VideoKeyframePicker.pickFrame(from: movie.url)
            }.value
            note = "Using the sharpest frame from your video."
        case .image:
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let picked = UIImage(data: data) else { return nil }
            still = CreateSourceImage.upright(picked)
        }
        guard let still, let jpeg = UIImage(cgImage: still).jpegData(compressionQuality: 0.9) else { return nil }
        let lifted = await Task.detached(priority: .userInitiated) {
            SubjectLifter.lift(from: still)
        }.value
        let cutout = lifted.map {
            SubjectCutout(image: UIImage(cgImage: $0.image), jpeg: $0.jpeg, subjectFraction: $0.fraction)
        }
        return CreatePicture(data: jpeg, preview: UIImage(cgImage: still), sourceNote: note, cutout: cutout)
    }

    private func doneView(gameID: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("Your game is ready!").font(.title2)
                .accessibilityIdentifier("create.done.title")
            if let check = playCheck, let line = PlayCheckPresentation.passedLine(check) {
                Label(line, systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("create.done.playCheck")
            }
            ArcadePulsePlayCTA {
                playerRequest = PixiPlayerRequest(gameID: gameID, title: "Your game")
            }
            .frame(maxWidth: 420)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Share it with the community").font(.headline)
                TextField(
                    "Idea line",
                    text: $publishIdea,
                    prompt: Text("Your idea, shown on the game's card").foregroundColor(
                        .white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)
                    )
                )
                .onChange(of: publishIdea) { _, newValue in
                    let bounded = CreateMakePolicy.bounded(newValue)
                    if bounded != newValue { publishIdea = bounded }
                }
                .modifier(ArcadePulseCreatePublishFieldStyle())
                .accessibilityLabel("Idea line")
                .accessibilityHint("Shown on your game's card. Clear it to leave it off.")
                .accessibilityIdentifier("create.publish.idea")
                Text("Your idea line is shown on the game's card. Clear it to leave it off.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(
                    "Add a caption",
                    text: $publishCaption,
                    prompt: Text("Add a caption").foregroundColor(
                        .white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)
                    ),
                    axis: .vertical
                )
                .lineLimit(1...4)
                .modifier(ArcadePulseCreatePublishFieldStyle())
                .accessibilityLabel("Add a caption")
                .accessibilityIdentifier("create.publish.caption")

                TextField(
                    "Topics, separated by commas",
                    text: $publishTopics,
                    prompt: Text("Topics, separated by commas").foregroundColor(
                        .white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .modifier(ArcadePulseCreatePublishFieldStyle())
                .accessibilityLabel("Topics, separated by commas")
                .accessibilityIdentifier("create.publish.topics")
                Text("Publishing submits this game, its idea line, caption, and topics for public distribution. It enters moderation before appearing in feeds.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Let others remix this game", isOn: $allowRemixes)
                    .disabled(isPublishing || publishAttemptGate.state != .ready)
                    .accessibilityIdentifier("create.publish.allowRemixes")
                Toggle("I agree to submit this game for public sharing and moderation", isOn: $hasPublicPublishConsent)
                    .accessibilityIdentifier("create.publicPublishConsent")
                if let publishMessage {
                    Text(publishMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("create.publish.status")
                    Button {
                        showsProjects = true
                    } label: {
                        Label("Check My Projects", systemImage: "square.stack.3d.up")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("create.publish.projects")
                }
                Button {
                    Task { await publish(gameID: gameID) }
                } label: {
                    if isPublishing { ProgressView() }
                    else if publishAttemptGate.state == .acknowledged {
                        Label("Submitted for moderation", systemImage: "checkmark.circle.fill")
                    } else if publishAttemptGate.state == .unconfirmed {
                        Label("Submission unconfirmed", systemImage: "exclamationmark.circle")
                    } else {
                        Label("Publish game", systemImage: "paperplane.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!PlayableExpression.canPublishPublicly(hasConsent: hasPublicPublishConsent, isPublishing: isPublishing) ||
                          !publishAttemptGate.canBegin(for: gameID))
                .accessibilityIdentifier("create.publish.action")
            }
            .frame(maxWidth: 420)
            Button("Make another") { reset() }
                .disabled(isPublishing)
                .accessibilityIdentifier("create.publish.makeAnother")
        }
        .padding()
    }

    private func publish(gameID: String) async {
        guard PlayableExpression.canPublishPublicly(hasConsent: hasPublicPublishConsent, isPublishing: isPublishing),
              publishAttemptGate.begin(for: gameID) else { return }
        isPublishing = true
        defer { isPublishing = false }
        let topics = publishTopics.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        do {
            let idea = CreateMakePolicy.initialIdeaLine(typedIdea: publishIdea)
            _ = try await BackendAPI.shared.publishPost(
                gameID: gameID, caption: publishCaption, topics: topics,
                allowRemixes: allowRemixes,
                idea: idea.isEmpty ? nil : idea)
            publishAttemptGate.acknowledge(for: gameID)
            publishMessage = "Submitted for moderation. The post appears in feeds after approval."
        } catch {
            // The server may have accepted a public POST even if the response
            // was lost. Do not offer another blind submit in this session.
            publishAttemptGate.markUnconfirmed(for: gameID)
            publishMessage = CreateErrorPresentation.message(for: error, stage: .publish)
        }
    }

    private func reset() {
        failedDrawingAnalysis = false
        priorAnalysisOutcomeUnconfirmed = false
        showsDiscardDrawingConfirmation = false
        // Invalidate any local PhotoKit transfer even if it ignores
        // cancellation and returns bytes after the UI has reset.
        photoLoadTask?.cancel()
        photoLoadTask = nil
        photoSelectionEpoch &+= 1
        photoSelectionError = nil
        phase = .pick
        pickerItems = []
        pictures = []
        story = CreateStoryDraft()
        showsStory = false
        lastMakeUsedKit = false
        ideaText = ""
        publishIdea = ""
        autoPlayedGameID = nil
        publishCaption = ""
        publishTopics = ""
        publishMessage = nil
        publishAttemptGate.resetForNewLocalGame()
        hasSourceConsent = false
        hasPublicPublishConsent = false
        allowRemixes = true
        isPreparingSource = false
        genreSelection = GenreStyleSelection()
        guidedStep = .play
        guidedPicks = TemplateSelection()
        guidedTitle = ""
        ownPicks = TemplateSelection()
        lastMakeWasGuided = false
    }

    /// One tap from the Create screen to a game. With a picture (and its
    /// upload consent) the picture is read first; with an idea alone the
    /// game is made from the words. Either way the typed idea is the game's
    /// intent, and the game is built without a review step. Several
    /// pictures, their names and roles, and the story go together as a
    /// content kit, whose pictures are read while the game is made.
    private func make() async {
        guard canMake else { return }
        lastMakeWasGuided = isGuided
        if isGuided {
            await makeFromPicks()
            return
        }
        let idea = CreateMakePolicy.trimmedIdea(ideaText)
        publishIdea = CreateMakePolicy.initialIdeaLine(typedIdea: idea)
        let picks = ownRequestPicks
        failedDrawingAnalysis = false
        lastMakeUsedKit = usesKit
        if usesKit {
            let submittedPhotoEpoch = photoSelectionEpoch
            playCheck = nil
            phase = .starting
            let kit = CreateContentPolicy.kit(pictures: pictures, draft: story)
            do {
                let resp = try await BackendAPI.shared.createGame(
                    content: kit, intent: idea, genre: picks.genre, style: picks.style,
                    template: picks.template)
                guard submittedPhotoEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
                phase = .generating(resp.job)
            } catch {
                guard submittedPhotoEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
                phase = .failed((error as? ContentKitRejection)?.message
                                ?? CreateErrorPresentation.message(for: error, stage: .generate))
            }
            return
        }
        if let uploadData = pictures.first?.uploadData {
            guard PlayableExpression.canSubmitSource(hasImage: true, hasConsent: hasSourceConsent) else { return }
            let submittedPhotoEpoch = photoSelectionEpoch
            priorAnalysisOutcomeUnconfirmed = false
            phase = .analyzing
            let result: IngestResult
            do {
                result = try await BackendAPI.shared.ingest(imageData: uploadData, keywords: [])
            } catch {
                guard submittedPhotoEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
                failedDrawingAnalysis = true
                priorAnalysisOutcomeUnconfirmed = true
                phase = .failed(CreateErrorPresentation.message(for: error, stage: .analyze))
                return
            }
            // An older picture's network completion must never replace a
            // newer one, after PhotoKit re-selection or an explicit reset.
            guard submittedPhotoEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
            playCheck = nil
            phase = .starting
            do {
                let resp = try await BackendAPI.shared.createGame(
                    ingestID: result.ingest_id,
                    elements: result.elements,
                    intent: idea.isEmpty ? (result.guessed_intent ?? "") : idea,
                    genre: picks.genre,
                    style: picks.style,
                    template: picks.template
                )
                phase = .generating(resp.job)
            } catch {
                phase = .failed(CreateErrorPresentation.message(for: error, stage: .generate))
            }
            return
        }
        guard !idea.isEmpty else { return }
        playCheck = nil
        phase = .starting
        do {
            let resp = try await BackendAPI.shared.createGame(
                ingestID: nil,
                elements: [],
                intent: idea,
                genre: picks.genre,
                style: picks.style,
                template: picks.template
            )
            phase = .generating(resp.job)
        } catch {
            phase = .failed(CreateErrorPresentation.message(for: error, stage: .generate))
        }
    }

    /// How a creator's own game plays and looks, when they said. What is
    /// left open is decided by their idea.
    private var ownRequestPicks: (genre: String?, style: String?, template: BackendAPI.TemplatePick?) {
        guard let templates else {
            let picks = genreSelection.requestPicks(catalog: genreCatalog)
            return (picks.genre, picks.style, nil)
        }
        return (nil, ownPicks.styleID, CreateGuidedPolicy.ownRequest(ownPicks, catalog: templates))
    }

    /// Quick start: the picks are the whole game. Nothing is uploaded and
    /// no picture or idea is needed.
    private func makeFromPicks() async {
        guard let templates,
              let request = CreateGuidedPolicy.request(guidedPicks, title: guidedTitle, catalog: templates)
        else { return }
        publishIdea = ""
        failedDrawingAnalysis = false
        lastMakeUsedKit = false
        playCheck = nil
        phase = .starting
        do {
            let resp = try await BackendAPI.shared.createGame(
                ingestID: nil, elements: [], intent: "", style: request.style, template: request.template)
            phase = .generating(resp.job)
        } catch {
            phase = .failed((error as? ContentKitRejection)?.message
                            ?? CreateErrorPresentation.message(for: error, stage: .generate))
        }
    }

    /// Polls the job until it is playable. Games are created with
    /// `auto_confirm`, so the backend builds straight through; a backend
    /// that predates it still pauses at `awaiting_confirm`, and the design
    /// is confirmed here once, without a review screen.
    private func pollJob(_ jobID: String) async {
        failedDrawingAnalysis = false
        var confirmed = false
        var interval = Duration.milliseconds(750)
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            interval = .seconds(2)
            do {
                let job = try await BackendAPI.shared.fetchJob(id: jobID)
                switch job.status {
                case "awaiting_confirm":
                    if !confirmed {
                        confirmed = true
                        try await BackendAPI.shared.confirmGame(id: job.game_id)
                    }
                    phase = .generating(job)
                case "done":
                    playCheck = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id).play_check
                    phase = .done(gameID: job.game_id)
                    return
                case "failed":
                    // A failed play check has its own words; the job's
                    // error text is never shown.
                    let check = try? await BackendAPI.shared.fetchGameDetail(id: job.game_id).play_check
                    phase = .failed(PlayCheckPresentation.failureMessage(check)
                                    ?? CreateErrorPresentation.failedJobMessage())
                    return
                default:
                    phase = .generating(job)
                }
            } catch {
                phase = .failed(CreateErrorPresentation.message(for: error, stage: confirmed ? .confirm : .poll))
                return
            }
        }
    }
}

