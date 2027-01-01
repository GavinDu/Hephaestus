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

/// The idea is the one line a creator writes, bounded like the backend
/// bounds it.
enum CreateMakePolicy {
    static let maxIdeaCharacters = 280

    static func trimmedIdea(_ idea: String) -> String {
        idea.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clamp typed or pasted text to the backend's limit.
    static func bounded(_ idea: String) -> String {
        idea.count > maxIdeaCharacters ? String(idea.prefix(maxIdeaCharacters)) : idea
    }

    /// The idea line a game is posted with: what the creator typed, or
    /// nothing. Never the backend's guess about a picture. The backend counts
    /// an emoji made of several parts as several characters.
    static func initialIdeaLine(typedIdea: String) -> String {
        let line = trimmedIdea(typedIdea).split(whereSeparator: \.isNewline).joined(separator: " ")
        guard line.unicodeScalars.count > maxIdeaCharacters else { return line }
        var kept = ""
        for character in line where (kept + String(character)).unicodeScalars.count <= maxIdeaCharacters {
            kept.append(character)
        }
        return kept
    }
}

/// Add photos and videos → a whole game is recommended from them → change
/// anything, or nothing → one tap makes it with its comic, posts both and
/// opens it to play.
struct CreateView: View {
    let onOpenProfile: () -> Void
    let onOpenDiscover: (() -> Void)?

    init(onOpenProfile: @escaping () -> Void = {}, onOpenDiscover: (() -> Void)? = nil) {
        self.onOpenProfile = onOpenProfile
        self.onOpenDiscover = onOpenDiscover
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    enum Phase {
        case pick
        case starting
        case generating(JobStatus)
        case done(gameID: String, game: GameDetail?)
        /// `canRepeat`: the same request can be sent again as it is.
        case failed(String, canRepeat: Bool = false)
    }

    @State private var phase: Phase = .pick
    @State private var draft = CreateDraft()
    /// The guided questions and everything behind them.
    @State private var catalog: TemplateCatalog?
    @State private var isLoadingCatalog = true
    @State private var isSignedIn = !BackendConfig.currentUserID.isEmpty
    @State private var sheet: CreateSheet?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var photoSelectionEpoch = 0
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var photoSelectionError: String?
    /// How many picked photos and videos are still being read, on device.
    @State private var loadingSources = 0
    /// Everyone, unless the creator says otherwise for this game.
    @State private var audience = CreateAudience.everyone
    @State private var requestName = CreateRequestName()
    /// False while the backend can't be asked how the game is coming along.
    @State private var isInReach = true
    @State private var autoPlayedGameID: String?
    @State private var playerRequest: PixiPlayerRequest?
    @State private var showsProjects = false
    @State private var studioProfileDismissGate = CreatorStudioProfileDismissGate()
    @State private var showsStartOverConfirmation = false

    private var mostPictures: Int { (catalog?.allowed ?? .older).pictures }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .pick:
                    pickView
                case .starting:
                    makingView
                case .generating(let job):
                    makingView
                        .task(id: job.job_id) { await follow(job.job_id) }
                case .done(let gameID, let game):
                    ScrollView {
                        doneView(gameID: gameID, game: game)
                            .frame(maxWidth: .infinity)
                    }
                        .onAppear {
                            // Straight into play: the finished game opens once.
                            if autoPlayedGameID != gameID {
                                autoPlayedGameID = gameID
                                playerRequest = PixiPlayerRequest(gameID: gameID, title: game?.title ?? "Your game")
                            }
                        }
                case .failed(let message, let canRepeat):
                    ScrollView {
                        VStack(spacing: 16) {
                            Text("Something went wrong").font(.headline)
                            Text(message)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("create.error.message")
                            if canRepeat {
                                // The same request again: had it arrived the
                                // first time, this finds that game.
                                Button("Try again") {
                                    phase = .pick
                                    Task { await make() }
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minWidth: 180, minHeight: 48)
                                .accessibilityIdentifier("create.failure.repeat")
                            }
                            // This only goes back to the page; it sends
                            // nothing.
                            Text("Everything you added is still here.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Edit and try again") { phase = .pick }
                                .buttonStyle(.bordered)
                                .frame(minWidth: 180, minHeight: 48)
                                .accessibilityIdentifier("create.failure.edit")
                            Button("Start over", role: .destructive) { showsStartOverConfirmation = true }
                                .buttonStyle(.bordered)
                                .frame(minWidth: 180, minHeight: 48)
                                .accessibilityIdentifier("create.failure.discard")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                    // Present a destructive confirmation ONLY from the failed
                    // view. An always-installed dialog on the same root
                    // presenter as the real Studio sheet can swallow the
                    // normal Projects tap on iPhone.
                    .confirmationDialog(
                        "Discard your pictures and choices?",
                        isPresented: $showsStartOverConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Discard and start over", role: .destructive) { reset() }
                        Button("Keep them", role: .cancel) {}
                    } message: {
                        Text("This removes them from Create. A request already sent to the service may still exist.")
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

    // MARK: The page

    /// One page: the creator's photos and videos, the game recommended from
    /// them, and a line to change each part. Make is always in reach.
    private var pickView: some View {
        ScrollViewReader { pickPage($0) }
    }

    private func pickPage(_ page: ScrollViewProxy) -> some View {
        let game = catalog.map { draft.game(in: $0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                CreateMediaTray(
                    pictures: draft.pictures, roles: game?.recommendation.roles ?? [:], most: mostPictures,
                    loading: loadingSources, picks: $pickerItems,
                    onOpen: { sheet = .picture($0) }, onCancel: cancelPreparing)
                    .onChange(of: pickerItems) { _, picked in
                        guard !picked.isEmpty else { return }
                        // The picker starts empty next time: what was picked
                        // now lives in the draft.
                        pickerItems = []
                        addPictures(picked)
                    }
                if let photoSelectionError {
                    Text(photoSelectionError)
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("create.pick.selectionError")
                }
                if let game { CreateFindings(game: game, onOpen: { sheet = .picture($0) }) }
                ideaField(game)
                if let game {
                    if let catalog, case let suggestions = draft.suggestions(in: catalog), !suggestions.isEmpty {
                        CreateSuggestionRow(suggestions: suggestions, current: game, isLucky: draft.isLucky,
                                            onChoose: { draft.choose($0) },
                                            onLucky: { withAnimation(.snappy) { _ = draft.feelLucky(in: catalog) } })
                            .sensoryFeedback(.selection, trigger: draft.luck)
                    }
                    CreateRecommendedGame(game: game, draft: draft, onOpen: { sheet = $0 },
                                          onReset: { draft.useRecommendation() },
                                          onReveal: { id in
                                              // Once it is there to scroll to.
                                              Task { withAnimation(.snappy) { page.scrollTo(id, anchor: .bottom) } }
                                          })
                } else if isLoadingCatalog {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityIdentifier("create.loading")
                } else {
                    noCatalog
                }
            }
            .frame(maxWidth: horizontalSizeClass == .regular ? 760 : 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ArcadePulseTheme.canvas)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("create.pick.root")
        .task {
            addSamplePictures()
            await loadCatalog()
        }
        .onReceive(NotificationCenter.default.publisher(for: .hephaestusBackendSessionDidChange)) { _ in
            isSignedIn = !BackendConfig.currentUserID.isEmpty
            Task { await loadCatalog() }
        }
        .onAppear { isSignedIn = !BackendConfig.currentUserID.isEmpty }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            makeBar
                .frame(maxWidth: horizontalSizeClass == .regular ? 760 : 520)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(ArcadePulseTheme.canvas)
        }
        .sheet(item: $sheet) { sheetContent($0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text("Make a game")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if horizontalSizeClass != .regular {
                    // Navigation-bar toolbar buttons were only 36pt on the
                    // real iPhone simulator; this one keeps a 48pt tap area.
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
            Text("Add what you have. We suggest a whole game, and you can change any part.")
                .font(.subheadline)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // A combined accessibility element would swallow the button.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create.pick.hero")
    }

    private func ideaField(_ game: CreateGame?) -> some View {
        // With pictures the example is about who is in them.
        let example = draft.pictures.isEmpty ? nil : game?.pitch
        return VStack(alignment: .leading, spacing: 8) {
            Text("Your game idea (optional)")
                .font(.headline)
                .foregroundStyle(.white)
            TextField(
                "Your game idea",
                text: $draft.idea,
                prompt: Text(example ?? "A cat who catches fish and dodges crabs")
                    .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity))
            )
            .submitLabel(.done)
            .modifier(ArcadePulseCreatePublishFieldStyle())
            .onChange(of: draft.idea) { _, newValue in
                let bounded = CreateMakePolicy.bounded(newValue)
                if bounded != newValue { draft.idea = bounded }
            }
            .accessibilityLabel("Your game idea")
            .accessibilityHint("Optional. Who is the hero, what do they collect, and what do they avoid?")
            .accessibilityIdentifier("create.idea")
        }
    }

    /// Without the questions, pictures and an idea still make a game.
    private var noCatalog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isSignedIn ? "Couldn't load the game choices right now. You can still add photos or type an idea."
                 : "Sign in to see the game we suggest. You can add photos and an idea already.")
                .font(.subheadline)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { Task { await loadCatalog() } }
                .buttonStyle(.bordered)
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
                .accessibilityIdentifier("create.catalog.retry")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ArcadePulseTheme.surface, in: RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius))
    }

    private var canMake: Bool {
        // Signing in is always possible, whatever is on the page.
        !isSignedIn || (loadingSources == 0 && draft.canMake(hasCatalog: catalog != nil))
    }

    /// Make, and what it does. Nothing asks again after it.
    @ViewBuilder
    private var makeBar: some View {
        if isSignedIn {
            VStack(spacing: 8) {
                makeButton
                HStack(alignment: .center, spacing: 12) {
                    Text(CreatePostWords.makeNote(audience, pictures: draft.pictures.count))
                        .font(.footnote)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("create.make.note")
                    CreateAudienceMenu(audience: $audience)
                }
            }
            // The page behind it has to stay readable too.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        } else {
            makeButton
        }
    }

    private var makeButton: some View {
        Button {
            guard isSignedIn else { return onOpenProfile() }
            Task { await make() }
        } label: {
            Label(isSignedIn ? CreatePostWords.makeButton(audience) : "Sign in to make it",
                  systemImage: isSignedIn ? "sparkles" : "person.crop.circle")
                .font(.headline.weight(.bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(ArcadePulseTheme.playGradient(),
                            in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canMake)
        .opacity(canMake ? 1 : 0.45)
        .accessibilityHint(isSignedIn ? CreatePostWords.makeNote(audience, pictures: draft.pictures.count) : "")
        .accessibilityIdentifier("create.make")
    }

    private var makingView: some View {
        VStack(spacing: 14) {
            ProgressView("Making your game…")
                .accessibilityIdentifier("create.progress")
            Text(isInReach ? CreatePostWords.making(audience) : CreatePostWords.outOfReach)
                .font(.subheadline)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("create.progress.note")
        }
        .frame(maxWidth: 420)
        .padding(24)
    }

    // MARK: Changing a part

    @ViewBuilder
    private func sheetContent(_ sheet: CreateSheet) -> some View {
        switch sheet {
        case .picture(let id):
            if let index = draft.pictures.firstIndex(where: { $0.id == id }) {
                let game = catalog.map { draft.game(in: $0) }
                CreateSheetFrame(title: draft.pictures[index].isVideo ? "Your video" : "Your picture") {
                    CreatePictureSheet(
                        picture: binding(to: draft.pictures[index]), number: index + 1,
                        role: game?.recommendation.roles[id],
                        roles: game.map { g in
                            CreateContentRole.allCases.filter { CreateRecommender.offers($0, for: g.play, in: g.catalog) }
                        } ?? [],
                        onPickRole: { draft.setRole($0, for: id, in: catalog) },
                        onRemove: {
                            self.sheet = nil
                            removePicture(id)
                        })
                }
            }
        case .question(let id):
            if let catalog {
                CreateSheetFrame(title: "Change it") {
                    CreateQuestionSheet(id: id, game: draft.game(in: catalog), onPick: { answer in
                        draft.pick(answer, of: id, in: catalog)
                        // One answer is all these take, so back to the game.
                        if (catalog.question(id)?.limit ?? 1) == 1 { self.sheet = nil }
                    }, onToggle: { picture in
                        if id == "pack" { draft.toggle(picture, for: "trail", in: catalog) }
                        else { draft.toggle(picture, for: id, in: catalog) }
                    })
                }
            }
        case .title:
            CreateSheetFrame(title: "Name") {
                TemplateQuestion("What is it called?", detail: "Leave it empty and we'll name it for you.") {
                    TextField("Name your game", text: $draft.story.title,
                              prompt: Text(catalog.flatMap { draft.game(in: $0).suggestedTitle } ?? "For example: Mochi's Breakfast")
                                .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)))
                        .submitLabel(.done)
                        .onSubmit { self.sheet = nil }
                        .modifier(ArcadePulseCreatePublishFieldStyle())
                        .onChange(of: draft.story.title) { _, newValue in
                            let bounded = CreateContentPolicy.bounded(newValue, max: CreateContentPolicy.maxTitle)
                            if bounded != newValue { draft.story.title = bounded }
                        }
                        .accessibilityLabel("Name your game")
                        .accessibilityIdentifier("create.title")
                }
            }
        case .story:
            CreateSheetFrame(title: "Your story") {
                let game = catalog.map { draft.game(in: $0) }
                let example = game?.example
                CreateStoryEditor(draft: $draft.story, hasPictures: !draft.pictures.isEmpty, told: game?.told ?? [],
                                  hero: example?.hero ?? "Mochi", likes: example?.likes ?? "fish", avoids: example?.avoids ?? "the vacuum")
            }
        }
    }

    /// Found by id, so a removed picture's sheet can never write into the
    /// one that took its place.
    private func binding(to picture: CreatePicture) -> Binding<CreatePicture> {
        Binding(
            get: { draft.pictures.first { $0.id == picture.id } ?? picture },
            set: { newValue in
                guard let i = draft.pictures.firstIndex(where: { $0.id == picture.id }) else { return }
                draft.pictures[i] = newValue
            })
    }

    // MARK: Loading

    private func loadCatalog() async {
        guard catalog == nil else { return }
        isLoadingCatalog = true
        let loaded = try? await BackendAPI.shared.fetchTemplates()
        // Leaving Create mid-way decides nothing; it asks again next time.
        guard !Task.isCancelled else { return }
        if catalog == nil, let loaded, loaded.isUsable { catalog = loaded }
        isLoadingCatalog = false
    }

    private func addSamplePictures() {
        #if DEBUG
        // Drawings made here stand in for picks from the photo library,
        // which UI tests can't drive reliably. Everything after the pick is
        // the real flow.
        if ProcessInfo.processInfo.arguments.contains("--ui-test-create-sample-pictures"), draft.pictures.isEmpty {
            draft.pictures = CreateSamplePictures.make()
        }
        #endif
    }

    private func cancelPreparing() {
        photoLoadTask?.cancel()
        photoLoadTask = nil
        photoSelectionEpoch &+= 1
        loadingSources = 0
    }

    private func removePicture(_ id: UUID) {
        draft.remove(id)
    }

    private func addPictures(_ items: [PhotosPickerItem]) {
        photoLoadTask?.cancel()
        photoSelectionEpoch &+= 1
        let requestEpoch = photoSelectionEpoch
        photoSelectionError = nil
        let adding = Array(items.prefix(max(0, mostPictures - draft.photoCount)))
        loadingSources = adding.count
        photoLoadTask = Task {
            var unread = 0
            for item in adding {
                let kind = CreateSourceKind.from(contentTypes: item.supportedContentTypes)
                let loaded = await loadSource(item, kind: kind)
                // A stale or cancelled transfer must never put an
                // earlier private image among the ones on screen.
                guard requestEpoch == photoSelectionEpoch, !Task.isCancelled else { return }
                loadingSources -= 1
                guard CreatePhotoSelectionPolicy.mayCommitLoadedImage(
                    requestEpoch: requestEpoch,
                    currentEpoch: photoSelectionEpoch,
                    hasBytes: loaded != nil,
                    hasDecodedPreview: loaded != nil,
                    wasCancelled: Task.isCancelled
                ), let found = loaded else {
                    unread += 1
                    continue
                }
                draft.add(found, most: mostPictures)
            }
            if unread > 0 {
                photoSelectionError = unread == 1 ? "One of them couldn't be opened. Try another."
                    : "\(unread) of them couldn't be opened. Try others."
            }
            photoLoadTask = nil
            loadingSources = 0
        }
    }

    /// Reads one picked photo or video on the device: a bounded still, its
    /// subject cut out when that helps, the other things in it, and what they
    /// all are. Nothing here touches the network.
    private func loadSource(_ item: PhotosPickerItem, kind: CreateSourceKind) async -> [CreatePicture]? {
        let prepared: PreparedSource?
        switch kind {
        case .video:
            guard let movie = try? await item.loadTransferable(type: CreatePickedMovie.self) else { return nil }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            prepared = await Task.detached(priority: .userInitiated) { () async -> PreparedSource? in
                guard let frames = try? await VideoKeyframePicker.pickFrames(from: movie.url) else { return nil }
                return PreparedSource.make(from: frames.best, others: frames.others, spares: frames.spares)
            }.value
        case .image:
            guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
            prepared = await Task.detached(priority: .userInitiated) { () -> PreparedSource? in
                CreateSourceImage.load(data).flatMap { PreparedSource.make(from: $0) }
            }.value
        }
        let found = prepared.map { CreatePicture.all(in: $0, isVideo: kind == .video) } ?? []
        return found.isEmpty ? nil : found
    }

    private func doneView(gameID: String, game: GameDetail?) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("Your game is ready!").font(.title2)
                .accessibilityIdentifier("create.done.title")
            if let check = game?.play_check, let line = PlayCheckPresentation.passedLine(check) {
                Label(line, systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("create.done.playCheck")
            }
            ArcadePulsePlayCTA {
                playerRequest = PixiPlayerRequest(gameID: gameID, title: game?.title ?? "Your game")
            }
            .frame(maxWidth: 420)
            Divider()
            MadeGamePost(gameID: gameID, title: game?.title ?? "Your game",
                         idea: CreateMakePolicy.initialIdeaLine(typedIdea: draft.idea),
                         game: game, onOpenDiscover: onOpenDiscover)
                .id(gameID)
                .frame(maxWidth: 420)
            Button("Make another") { reset() }
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
                .accessibilityIdentifier("create.publish.makeAnother")
        }
        .padding()
    }

    private func reset() {
        showsStartOverConfirmation = false
        // Invalidate any local PhotoKit transfer even if it ignores
        // cancellation and returns bytes after the UI has reset.
        cancelPreparing()
        photoSelectionError = nil
        phase = .pick
        pickerItems = []
        draft = CreateDraft()
        sheet = nil
        autoPlayedGameID = nil
        requestName.finish()
        isInReach = true
        audience = .everyone
    }

    /// One tap from the page to a posted game, built as the page shows it.
    /// Pictures, their names and parts, and the story go together as a
    /// content kit. The backend posts the game with its comic when it is
    /// ready, so closing the app in between changes nothing.
    private func make() async {
        guard case .pick = phase, let request = draft.request(in: catalog) else { return }
        let idea = CreateMakePolicy.initialIdeaLine(typedIdea: draft.idea)
        var body = BackendAPI.CreateGameBody(
            ingest_id: nil, elements: [], intent: request.intent, style: request.style,
            content: request.content, template: request.template,
            post: audience == .everyone ? BackendAPI.PostPlan(idea: idea.isEmpty ? nil : idea) : nil)
        body.request_id = requestName.name(for: body)
        isInReach = true
        phase = .starting
        do {
            phase = .generating(try await BackendAPI.shared.createGame(body).job)
        } catch {
            phase = .failed((error as? ContentKitRejection)?.message
                            ?? CreateErrorPresentation.message(for: error, stage: .generate),
                            canRepeat: GameMaking.isPassing(error))
        }
    }

    private func follow(_ jobID: String) async {
        let gameID: String
        if case .generating(let job) = phase { gameID = job.game_id } else { return }
        switch await GameMaking.follow(jobID, onReach: { isInReach = $0 }) {
        case .ready(let game):
            requestName.finish()
            phase = .done(gameID: gameID, game: game)
        case .failed(let message):
            requestName.finish()
            phase = .failed(message)
        case .lost(let message):
            // The game may be made and posted all the same, so its name stays
            // and the same page finds it again.
            phase = .failed(message, canRepeat: true)
        case nil:
            break
        }
    }
}
