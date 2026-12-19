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

private struct ArcadePulseCreatePublishFieldStyle: ViewModifier {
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

/// Type an idea or pick a picture → the game is made and opens to play →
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
    @State private var pickerItem: PhotosPickerItem?
    @State private var photoSelectionEpoch = 0
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var photoSelectionError: String?
    @State private var imageData: Data?
    @State private var previewImage: UIImage?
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
    /// On-device preparation of the picked source: a video's sharpest
    /// frame, and the photo's subject lifted onto white when that helps.
    @State private var isPreparingSource = false
    @State private var sourceNote: String?
    @State private var subjectCutout: SubjectCutout?
    @State private var useSubjectCutout = true

    /// The still that is uploaded: the lifted subject when the creator
    /// keeps it, otherwise the picked picture (or video frame).
    private var uploadImageData: Data? {
        if useSubjectCutout, let subjectCutout { return subjectCutout.jpeg }
        return imageData
    }

    private var uploadPreview: UIImage? {
        if useSubjectCutout, let subjectCutout { return subjectCutout.image }
        return previewImage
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
                                hasImageData: imageData != nil,
                                hasDecodedPreview: previewImage != nil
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
                            if imageData == nil && !CreateMakePolicy.trimmedIdea(ideaText).isEmpty {
                                // A game made from words keeps the words: go
                                // back to Create with the idea still typed.
                                Button("Edit idea and try again") { phase = .pick }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minWidth: 180, minHeight: 48)
                                    .accessibilityIdentifier("create.failure.editIdea")
                            }
                            Button(imageData == nil ? "Start over" : "Discard drawing and start over",
                                   role: .destructive) {
                                if imageData == nil { reset() }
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
                        "Discard your selected drawing and settings?",
                        isPresented: $showsDiscardDrawingConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Discard and start over", role: .destructive) { reset() }
                        Button("Keep drawing", role: .cancel) {}
                    } message: {
                        Text("This removes your local image and inputs. A request already sent to the service may still exist.")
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

    /// One screen: type an idea, optionally add a picture (uploaded only
    /// with consent), and Make goes straight to a playable game. Publishing,
    /// with the idea line, is a separate consented step after playing.
    private var pickView: some View {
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
                    Text("Your idea. Your game.")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Type an idea, add a picture if you like, and play it right away. You choose when to publish.")
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // The Projects button is now inside the header. A combined
                // accessibility element would swallow that interactive child.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("create.pick.hero")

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

                PhotosPicker(selection: $pickerItem, matching: .any(of: [.images, .videos])) {
                    Label(previewImage == nil ? "Add a drawing, photo or video" : "Change picture",
                          systemImage: "photo.badge.plus")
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
                .accessibilityIdentifier("create.pick.chooseDrawing")
                .onChange(of: pickerItem) { _, newItem in
                    // Revocation happens BEFORE any await. Never keep the
                    // former drawing visible/consented while loading a
                    // newly chosen private photo.
                    photoLoadTask?.cancel()
                    photoSelectionEpoch &+= 1
                    let requestEpoch = photoSelectionEpoch
                    hasSourceConsent = false
                    priorAnalysisOutcomeUnconfirmed = false
                    failedDrawingAnalysis = false
                    imageData = nil
                    previewImage = nil
                    photoSelectionError = nil

                    subjectCutout = nil
                    useSubjectCutout = true
                    sourceNote = nil
                    isPreparingSource = false

                    guard let newItem else { return }
                    let kind = CreateSourceKind.from(contentTypes: newItem.supportedContentTypes)
                    isPreparingSource = true
                    photoLoadTask = Task {
                        let loaded = await loadSource(newItem, kind: kind)
                        // A stale or cancelled transfer must never put an
                        // earlier private image behind the current consent.
                        guard requestEpoch == photoSelectionEpoch, !Task.isCancelled else {
                            return
                        }
                        photoLoadTask = nil
                        isPreparingSource = false
                        guard CreatePhotoSelectionPolicy.mayCommitLoadedImage(
                            requestEpoch: requestEpoch,
                            currentEpoch: photoSelectionEpoch,
                            hasBytes: loaded?.data != nil,
                            hasDecodedPreview: loaded?.preview != nil,
                            wasCancelled: Task.isCancelled
                        ), let loaded else {
                            photoSelectionError = kind == .video
                                ? "Couldn't read a frame from this video. Choose another."
                                : "Couldn't open this drawing. Choose another image."
                            return
                        }
                        imageData = loaded.data
                        previewImage = loaded.preview
                        sourceNote = loaded.note
                        subjectCutout = loaded.cutout
                    }
                }
                if isPreparingSource || uploadPreview != nil {
                    ZStack {
                        RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous)
                            .fill(LinearGradient(
                                colors: [ArcadePulseTheme.raisedSurface,
                                         ArcadePulseTheme.electricViolet.opacity(0.28),
                                         ArcadePulseTheme.canvas],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        if isPreparingSource {
                            ProgressView("Preparing your picture…")
                                .foregroundStyle(.white)
                        } else if let previewImage = uploadPreview {
                            Image(uiImage: previewImage)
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
                if let sourceNote {
                    Label(sourceNote, systemImage: "film")
                        .font(.footnote)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("create.pick.sourceNote")
                }
                if subjectCutout != nil {
                    Toggle("Use just the subject, cut out of the background", isOn: $useSubjectCutout)
                        .tint(ArcadePulseTheme.electricViolet)
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("create.pick.subjectCutout")
                }
                if let photoSelectionError {
                    Text(photoSelectionError)
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("create.pick.selectionError")
                }

                if imageData != nil {
                    // Upload consent appears with the picture it is about; a
                    // game made from words alone uploads no picture.
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("I have permission to use this image and agree to upload it for game generation", isOn: $hasSourceConsent)
                            .tint(ArcadePulseTheme.electricViolet)
                            .accessibilityIdentifier("create.sourceConsent")
                        Text("Your image is sent to the service for analysis and game generation. Public sharing requires separate consent later.")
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

                if let genreCatalog {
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

                VStack(alignment: .leading, spacing: 10) {
                    if let warning = CreateDrawingRecoveryPolicy.manualRetryNotice(
                        priorAnalysisOutcomeUnconfirmed: priorAnalysisOutcomeUnconfirmed,
                        hasSourceImage: imageData != nil
                    ) {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("create.pick.analysisRetryNotice")
                    }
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
            .frame(maxWidth: horizontalSizeClass == .regular ? 760 : 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .background(ArcadePulseTheme.canvas)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("create.pick.root")
        .task { await loadGenreCatalog() }
    }

    private var canMake: Bool {
        CreateMakePolicy.canMake(idea: ideaText, hasImage: imageData != nil,
                                 hasSourceConsent: hasSourceConsent,
                                 isPreparingSource: isPreparingSource)
    }

    private var makeHint: String {
        if imageData != nil && !hasSourceConsent {
            return "Turn on upload permission above to use your picture."
        }
        if imageData == nil && CreateMakePolicy.trimmedIdea(ideaText).isEmpty {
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

    private func loadGenreCatalog() async {
        guard genreCatalog == nil else { return }
        genreCatalog = try? await BackendAPI.shared.fetchGenres()
    }

    /// Loads the picked item on device. A video becomes its sharpest frame;
    /// a picture is made upright and bounded. Either way the subject is
    /// lifted out when that helps. Nothing here touches the network.
    private func loadSource(_ item: PhotosPickerItem, kind: CreateSourceKind)
        async -> (data: Data, preview: UIImage, note: String?, cutout: SubjectCutout?)? {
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
        return (jpeg, UIImage(cgImage: still), note, cutout)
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
        pickerItem = nil
        imageData = nil
        previewImage = nil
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
        sourceNote = nil
        subjectCutout = nil
        useSubjectCutout = true
        genreSelection = GenreStyleSelection()
    }

    /// One tap from the Create screen to a game. With a picture (and its
    /// upload consent) the picture is read first; with an idea alone the
    /// game is made from the words. Either way the typed idea is the game's
    /// intent, and the game is built without a review step.
    private func make() async {
        guard CreateMakePolicy.canMake(idea: ideaText, hasImage: imageData != nil,
                                       hasSourceConsent: hasSourceConsent,
                                       isPreparingSource: isPreparingSource) else { return }
        let idea = CreateMakePolicy.trimmedIdea(ideaText)
        publishIdea = CreateMakePolicy.initialIdeaLine(typedIdea: idea)
        let picks = genreSelection.requestPicks(catalog: genreCatalog)
        failedDrawingAnalysis = false
        if imageData != nil {
            guard PlayableExpression.canSubmitSource(hasImage: true, hasConsent: hasSourceConsent),
                  let uploadData = uploadImageData else { return }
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
                    style: picks.style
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
                style: picks.style
            )
            phase = .generating(resp.job)
        } catch {
            phase = .failed(CreateErrorPresentation.message(for: error, stage: .generate))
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

