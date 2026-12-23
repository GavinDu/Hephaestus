import SwiftUI
import UIKit
import OSLog

/// Public expression provenance is backend text, not a cover overlay.
/// Accessibility text requires a vertical metadata and counts layout.
enum PlayableExpressionLayout {
    static func stacksMetadata(for size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize
    }
}

/// The feed grid displays only backend-owned topic strings. Reject malformed
/// labels before choosing the three visible slots so they do not displace a
/// later genuine tag; VoiceOver must announce the identical source subset.
enum GameFeedCardTopicPolicy {
    static func publicLabels(_ topics: [String]?, limit: Int = 3) -> [String] {
        guard limit > 0 else { return [] }
        let validated = (topics ?? []).lazy.compactMap { raw -> String? in
            let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty,
                  !label.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0)
                  }) else { return nil }
            return label
        }
        return Array(validated.prefix(limit))
    }

    static func visualSummary(_ topics: [String]?) -> String? {
        let labels = publicLabels(topics)
        return labels.isEmpty ? nil : labels.map { "#\($0)" }.joined(separator: "  ")
    }

    static func accessibilitySummary(_ topics: [String]?) -> String? {
        let labels = publicLabels(topics)
        return labels.isEmpty ? nil : "Topics: " + labels.joined(separator: ", ")
    }
}

/// iPad Spotlight and Game Details show four/five original publisher topics,
/// not the three shown on grid cards. Use exactly one validated backend list
/// for visible and spoken content; no malformed topic consumes a slot.
enum GameMetadataTopicPolicy {
    struct Presentation: Equatable {
        let visual: String
        let spoken: String
    }

    static func presentation(_ topics: [String]?, maxCount: Int) -> Presentation? {
        let labels = GameFeedCardTopicPolicy.publicLabels(topics, limit: maxCount)
        guard !labels.isEmpty else { return nil }
        return Presentation(
            visual: labels.map { "#\($0)" }.joined(separator: "  "),
            spoken: "Topics: " + labels.joined(separator: ", ")
        )
    }
}

/// Show a clickable Creator identity only when the *real server* owner ID
/// is navigable. Bad display names fall back to that original owner, never a
/// fabricated account, while invalid owners get an honest generic label.
enum GameFeedCardCreatorIdentityPolicy {
    static func publicName(ownerID: String?, displayName: String?) -> String? {
        guard ForYouPageLayout.hasNavigableCreator(ownerID: ownerID),
              let ownerID else { return nil }
        let owner = ownerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let displayName else { return owner }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { return owner }
        return name
    }
}

/// A tappable social icon must own the complete 44pt hit rectangle,
/// rather than only the surrounding HStack's layout. Actual compact width
/// and VoiceOver action ordering are independently tested on real cards.
enum GameFeedCardSocialActionLayout {
    static let minimumHitSize: CGFloat = ArcadePulseTheme.minimumTarget
}

#if DEBUG
/// Privacy-safe bounded observation only; never used to decide activation.
enum GridCommentsCancellationWitness {
    struct TouchPhases: Equatable {
        var cancelled = 0
        var ended = 0
        var other = 0
        var truncated = false
    }

    static func summarize(_ phases: [UITouch.Phase]) -> TouchPhases {
        var result = TouchPhases()
        result.truncated = phases.count > 16
        for phase in phases.prefix(16) {
            switch phase {
            case .cancelled: result.cancelled += 1
            case .ended: result.ended += 1
            default: result.other += 1
            }
        }
        return result
    }
}
#endif

/// Native UIControl tracking isolates a real grid Comments activation from
/// the SwiftUI adaptive grid's transient pressed-state observations. It has
/// exactly one primary action, not a parallel SwiftUI TapGesture.
@MainActor
final class GridCommentsTrackingButton: UIButton {
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let accepted = super.beginTracking(touch, with: event)
        #if DEBUG
        TouchTrace849.stack("beginTracking")
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_NATIVE_BEGIN accepted=\(accepted, privacy: .public)")
        #endif
        return accepted
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        #if DEBUG
        TouchTrace849.stack("endTracking")
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_NATIVE_END")
        #endif
        super.endTracking(touch, with: event)
    }

    override func cancelTracking(with event: UIEvent?) {
        #if DEBUG
        TouchTrace849.stack("cancelTracking")
        // Observe bounded ancestor state without changing gesture ownership
        // or logging touch positions, game identity or user data.
        var ancestor = superview
        var depth = 0
        var activeGestures = 0
        var activeScrollPans = 0
        var scrollingAncestors = 0
        var terminalCancellingRecognizers = 0
        var cancellingRecognizers = 0
        var delayingRecognizers = 0
        var observedRecognizers = 0
        var recognizerBudget = 64
        var recognizersTruncated = false
        while let view = ancestor, depth < 16 {
            let recognizers = view.gestureRecognizers ?? []
            if recognizers.count > recognizerBudget { recognizersTruncated = true }
            for recognizer in recognizers.prefix(recognizerBudget) {
                recognizerBudget -= 1
                observedRecognizers += 1
                if recognizer.state == .began || recognizer.state == .changed {
                    activeGestures += 1
                }
                if recognizer.cancelsTouchesInView {
                    cancellingRecognizers += 1
                    if recognizer.state == .ended || recognizer.state == .cancelled {
                        terminalCancellingRecognizers += 1
                    }
                }
                if recognizer.delaysTouchesBegan || recognizer.delaysTouchesEnded {
                    delayingRecognizers += 1
                }
            }
            if let scroll = view as? UIScrollView {
                if scroll.panGestureRecognizer.state == .began ||
                    scroll.panGestureRecognizer.state == .changed {
                    activeScrollPans += 1
                }
                if scroll.isDragging || scroll.isDecelerating {
                    scrollingAncestors += 1
                }
            }
            ancestor = view.superview
            depth += 1
        }
        let currentWindow = window
        let attached = currentWindow != nil
        let keyWindow = currentWindow?.isKeyWindow ?? false
        let appActive = UIApplication.shared.applicationState == .active
        let enabled = isEnabled
        let interactionEnabled = isUserInteractionEnabled
        let hidden = isHidden
        let visibleAlpha = alpha > 0.01
        let tracking = isTracking
        let highlighted = isHighlighted
        let localTouches = event?.touches(for: self)
        let phases = GridCommentsCancellationWitness.summarize(
            localTouches.map { Array($0.prefix(17)).map { $0.phase } } ?? [])
        let eventPresent = event != nil
        let localTouchesPresent = localTouches != nil
        let truncated = phases.truncated || recognizersTruncated || ancestor != nil
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_CANCEL_WITNESS event=\(eventPresent, privacy: .public) localTouches=\(localTouchesPresent, privacy: .public) cancelled=\(phases.cancelled, privacy: .public) ended=\(phases.ended, privacy: .public) other=\(phases.other, privacy: .public) terminalCancellingRecognizers=\(terminalCancellingRecognizers, privacy: .public) truncated=\(truncated, privacy: .public)")
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_CANCEL_CONTEXT attached=\(attached, privacy: .public) keyWindow=\(keyWindow, privacy: .public) appActive=\(appActive, privacy: .public) enabled=\(enabled, privacy: .public) interactionEnabled=\(interactionEnabled, privacy: .public) hidden=\(hidden, privacy: .public) visibleAlpha=\(visibleAlpha, privacy: .public) tracking=\(tracking, privacy: .public) highlighted=\(highlighted, privacy: .public) recognizers=\(observedRecognizers, privacy: .public) cancellingRecognizers=\(cancellingRecognizers, privacy: .public) delayingRecognizers=\(delayingRecognizers, privacy: .public)")
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_NATIVE_CANCEL attached=\(attached, privacy: .public) activeGestures=\(activeGestures, privacy: .public) activeScrollPans=\(activeScrollPans, privacy: .public) scrollingAncestors=\(scrollingAncestors, privacy: .public)")
        #endif
        super.cancelTracking(with: event)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        #if DEBUG
        let attached = window != nil
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_NATIVE_WINDOW attached=\(attached, privacy: .public)")
        #endif
    }
}

@MainActor
struct GridCommentsNativeButton: UIViewRepresentable {
    let action: () -> Void

    @MainActor
    final class Coordinator: NSObject {
        var action: (() -> Void)?

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func activate() {
            #if DEBUG
            Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
                .notice("UI_GRID_COMMENTS_NATIVE_PRIMARY_ACTION")
            #endif
            action?()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    static func makeControl(coordinator: Coordinator) -> GridCommentsTrackingButton {
        let button = GridCommentsTrackingButton(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "bubble.right",
                                      withConfiguration: UIImage.SymbolConfiguration(
                                          pointSize: 17, weight: .regular))
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = .label
        button.configuration = configuration
        button.isAccessibilityElement = true
        button.accessibilityLabel = "View comments"
        button.accessibilityIdentifier = "grid.game.social.comments"
        button.accessibilityTraits.insert(.button)
        button.addTarget(coordinator, action: #selector(Coordinator.activate),
                         for: .primaryActionTriggered)
        return button
    }

    func makeUIView(context: Context) -> GridCommentsTrackingButton {
        let button = Self.makeControl(coordinator: context.coordinator)
        #if DEBUG
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_REPRESENTABLE_MAKE")
        #endif
        return button
    }

    func updateUIView(_ uiView: GridCommentsTrackingButton, context: Context) {
        context.coordinator.action = action
        #if DEBUG
        if uiView.isTracking || uiView.isHighlighted {
            let attached = uiView.window != nil
            Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
                .notice("UI_GRID_COMMENTS_REPRESENTABLE_UPDATE_DURING_TOUCH attached=\(attached, privacy: .public) tracking=\(uiView.isTracking, privacy: .public) highlighted=\(uiView.isHighlighted, privacy: .public) enabled=\(uiView.isEnabled, privacy: .public)")
        }
        #endif
    }

    static func dismantleUIView(_ uiView: GridCommentsTrackingButton,
                                coordinator: Coordinator) {
        #if DEBUG
        Logger(subsystem: "ai.tinydream.Hephaestus", category: "ArcadePulseComments")
            .notice("UI_GRID_COMMENTS_NATIVE_DISMANTLE")
        #endif
        coordinator.action = nil
        uiView.removeTarget(coordinator, action: #selector(Coordinator.activate),
                            for: .primaryActionTriggered)
    }
}

/// A game-first social card. Until the API returns real preview assets and creator
/// metadata, the cover is a branded visual rather than fabricated artwork.
struct GameFeedCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                .frame(height: 168)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                .frame(width: 176, height: 18)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                .frame(width: 112, height: 13)
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    .frame(width: 100, height: HephaestusDesign.minimumActionHeight)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    .frame(width: 86, height: HephaestusDesign.minimumActionHeight)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HephaestusDesign.cardBackground, in: RoundedRectangle(cornerRadius: HephaestusDesign.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HephaestusDesign.cardRadius, style: .continuous).strokeBorder(HephaestusDesign.subtleBorder, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

struct GameFeedCard: View {
    @ScaledMetric(relativeTo: .largeTitle) private var coverHeight: CGFloat = 220
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject private var previewPlayback = FeedPreviewPlayback.shared
    let game: FeedGame
    let isSaved: Bool
    let isLiked: Bool
    let isFollowingCreator: Bool
    let canFollowCreator: Bool
    let onPlay: () -> Void
    let onToggleSaved: () -> Void
    let onToggleLike: () -> Void
    let onToggleFollow: () -> Void
    let onOpenComments: () -> Void
    let onOpenCreator: () -> Void
    let onReport: () -> Void
    let onBlockCreator: () -> Void
    let onNotInterested: () -> Void
    let onImpression: () -> Void
    // Poster-only grid cards must not compete with the settled For You
    // pager for the one shared AVQueuePlayer and decoder.
    var shouldAutoplayPreview: Bool = false

    private var shareURL: URL {
        var components = URLComponents(url: BackendConfig.baseURL.appendingPathComponent("player"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "game", value: game.id)]
        return components.url ?? BackendConfig.baseURL
    }

    private var palette: [Color] {
        ArcadePulseTheme.fallbackPalette(gameID: game.id)
    }

    private func expressionTag(_ title: String, count: Int?) -> some View {
        Text(PlayableExpressionClaimCountPresentation.visualLabel(
            category: title, count: count
        ))
            .font(.caption.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(PlayableExpressionClaimCountPresentation.accessibilityLabel(
                category: title, count: count
            ))
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.white.opacity(0.16), in: Capsule())
    }

    private func expressionAccessibilityLabel(_ expression: FeedPlayableExpression) -> String {
        return [
            "Playable expression",
            expression.intent,
            expression.chosen_interpretation.map { "Interpretation: \($0)" },
            "Source shared",
            PlayableExpressionClaimCountPresentation.accessibilityLabel(
                category: "Preserved", count: expression.preserved?.count),
            PlayableExpressionClaimCountPresentation.accessibilityLabel(
                category: "Invented", count: expression.invented?.count),
            PlayableExpressionClaimCountPresentation.accessibilityLabel(
                category: "Uncertain", count: expression.uncertain?.count)
        ].compactMap { $0 }.joined(separator: ". ")
    }

    private func playableExpressionSummary(_ expression: FeedPlayableExpression) -> some View {
        // Ordinary sizes stay compact; accessibility text stacks genuine
        // classifications rather than shrinking them inside the poster.
        let metadataLayout = PlayableExpressionLayout.stacksMetadata(for: dynamicTypeSize)
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 8) {
            metadataLayout {
                Label("PLAYABLE EXPRESSION", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Text("SOURCE SHARED")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            if let intent = expression.intent, !intent.isEmpty {
                Text(intent)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let interpretation = expression.chosen_interpretation, !interpretation.isEmpty {
                Text("Interpretation · " + interpretation)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            metadataLayout {
                expressionTag("Preserved", count: expression.preserved?.count)
                expressionTag("Invented", count: expression.invented?.count)
                expressionTag("Uncertain", count: expression.uncertain?.count)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.72),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(expressionAccessibilityLabel(expression))
    }

    /// A backend media reference must be an absolute web URL. Never treat a
    /// relative path or a local-file/JavaScript scheme as approved poster art.
    static func validatedPosterURL(_ raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Decorative fallback is only rendered when no decoded real poster is
    /// available; it is NOT evidence of game play or a recorded preview.
    private var fallbackArtwork: some View {
        ZStack {
            Circle()
                .fill(.white.opacity(0.12))
                .frame(width: 180, height: 180)
                .offset(x: 210, y: -80)
            Circle()
                .stroke(.white.opacity(0.18), lineWidth: 1)
                .frame(width: 220, height: 220)
                .offset(x: 180, y: -20)
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 64, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var posterArtwork: some View {
        if let posterURL = Self.validatedPosterURL(game.previewPosterURL) {
            AsyncImage(url: posterURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                case .empty:
                    ProgressView("Loading game artwork")
                        .tint(.white)
                        .foregroundStyle(.white)
                case .failure:
                    fallbackArtwork
                @unknown default:
                    fallbackArtwork
                }
            }
            .accessibilityHidden(true)
        } else {
            fallbackArtwork
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // At accessibility sizes the genuine result identity precedes decorative art.
            // Short landscape windows must not require scrolling past the poster to identify a result.
            if dynamicTypeSize.isAccessibilitySize {
                Text(game.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("grid.game.title.\(game.id)")
            }
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .allowsHitTesting(false)
                posterArtwork
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .allowsHitTesting(false)
                // This grid card does not normally own the feed's shared
                // decoder. If explicitly enabled, keep the current poster
                // visible until AVPlayerLayer has a *real* decoded frame.
                if shouldAutoplayPreview &&
                    previewPlayback.activeGameID == game.id && !reduceMotion {
                    FeedPreviewSurface(
                        player: previewPlayback.player,
                        onReadyForDisplay: { [generation = previewPlayback.presentationGeneration] ready in
                            previewPlayback.reportDisplayReadiness(
                                gameID: game.id, generation: generation, ready: ready
                            )
                        }
                    )
                    .id(previewPlayback.presentationGeneration)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
                if !dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Text("COMMUNITY GAME")
                            .font(.caption2.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.82))
                        if let orientation = game.orientationLabel {
                            Text(orientation).font(.caption2.weight(.semibold))
                        }
                        if let parentID = game.remixParentID, !parentID.isEmpty {
                            Label("REMIX", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.white.opacity(0.18), in: Capsule())
                                .accessibilityLabel("Remix of another game")
                        }
                    }
                    Text(game.title)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        .accessibilityIdentifier("grid.game.title.\(game.id)")
                    FeedIdeaLine(gameID: game.id, idea: game.idea)
                    FeedHowToPlayLine(gameID: game.id, howItPlays: game.howItPlays)
                    if let caption = game.caption, !caption.isEmpty {
                        Text(caption).font(.subheadline).foregroundStyle(.white.opacity(0.94)).lineLimit(3)
                    }
                    if let visualTopics = GameFeedCardTopicPolicy.visualSummary(game.topics) {
                        Text(visualTopics)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                            .accessibilityLabel(
                                GameFeedCardTopicPolicy.accessibilitySummary(game.topics) ?? ""
                            )
                    }
                }
                .padding(18)
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 160 : coverHeight)
            .clipped()

            // Accessibility text must participate in scroll layout, not be
            // clipped inside the artwork's fixed-height overlay.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 7) {
                    if let caption = game.caption, !caption.isEmpty {
                        Text(caption).font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let orientation = game.orientationLabel {
                        Text(orientation).font(.caption)
                    }
                    if let parentID = game.remixParentID, !parentID.isEmpty {
                        Label("Remix of another game", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if let topics = GameFeedCardTopicPolicy.visualSummary(game.topics) {
                        Text(topics).font(.caption)
                            .accessibilityLabel(GameFeedCardTopicPolicy.accessibilitySummary(game.topics) ?? "")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Grid cards can be half an iPhone viewport wide. Keep the
            // authentic creator name on its own line, then wrap every
            // full-sized social action instead of squeezing six controls
            // into a single clipped horizontal row.
            VStack(alignment: .leading, spacing: 8) {
                if let creator = GameFeedCardCreatorIdentityPolicy.publicName(
                    ownerID: game.ownerID,
                    displayName: game.creatorDisplayName
                ) {
                    ArcadePulseCreatorIdentity(
                        name: creator,
                        avatarURL: game.creatorAvatarURL,
                        foreground: .primary,
                        action: onOpenCreator
                    )
                } else {
                    Label("Mini game", systemImage: "sparkles")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(
                        minimum: GameFeedCardSocialActionLayout.minimumHitSize
                    ), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    if canFollowCreator {
                        Button(action: onToggleFollow) {
                            Image(systemName: isFollowingCreator
                                  ? "person.fill.checkmark" : "person.badge.plus")
                                .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                                       height: GameFeedCardSocialActionLayout.minimumHitSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isFollowingCreator ? "Unfollow creator" : "Follow creator")
                        .accessibilityIdentifier("grid.game.social.follow")
                    }
                    Button(action: onToggleLike) {
                        Image(systemName: isLiked ? "heart.fill" : "heart")
                            .foregroundStyle(isLiked ? Color.pink : Color.primary)
                            .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                                   height: GameFeedCardSocialActionLayout.minimumHitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLiked ? "Unlike game" : "Like game")
                    .accessibilityIdentifier("grid.game.social.like")

                    GridCommentsNativeButton(action: onOpenComments)
                        // Do not reuse a native activation owner for another
                        // published card during a grid/rotation transition.
                        .id(game.id)
                        .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                               height: GameFeedCardSocialActionLayout.minimumHitSize)

                    Menu {
                        Button("Not interested", systemImage: "hand.thumbsdown",
                               action: onNotInterested)
                        if ForYouPageLayout.canOfferCreatorBlock(
                            ownerID: game.ownerID,
                            viewerID: BackendConfig.currentUserID
                        ) {
                            Button("Block creator", systemImage: "person.crop.circle.badge.xmark",
                                   role: .destructive, action: onBlockCreator)
                        }
                        Button("Report game", systemImage: "flag",
                               role: .destructive, action: onReport)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                                   height: GameFeedCardSocialActionLayout.minimumHitSize)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("More game options")
                    .accessibilityIdentifier("grid.game.social.more")

                    Button(action: onToggleSaved) {
                        Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(isSaved ? Color.pink : Color.primary)
                            .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                                   height: GameFeedCardSocialActionLayout.minimumHitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSaved ? "Remove saved game" : "Save game")
                    .accessibilityIdentifier("grid.game.social.save")

                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: GameFeedCardSocialActionLayout.minimumHitSize,
                                   height: GameFeedCardSocialActionLayout.minimumHitSize)
                            .background(HephaestusDesign.elevatedBackground, in: Circle())
                            .contentShape(Rectangle())
                    }
                    .simultaneousGesture(TapGesture().onEnded {
                        Task { await BackendAPI.shared.trackSocialEvent(
                            gameID: game.id, kind: "share"
                        ) }
                    })
                    .accessibilityLabel("Share \(game.title)")
                    .accessibilityIdentifier("grid.game.social.share")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            ArcadePulsePlayCTA(action: onPlay)
            // Warming happens inside Discover's Play action, not in a
            // zero-distance touch recognizer that can steal grid scrolling.
            .padding(14)

            // Render classification and intent AFTER real Play/Share/social
            // controls, OUTSIDE the poster/video clipped media stage.
            if let expression = game.playableExpression, expression.source_visibility == "public" {
                playableExpressionSummary(expression)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
            }
        }
        .background(HephaestusDesign.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: HephaestusDesign.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: HephaestusDesign.cardRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                // Decorative stroke must never own a card control's touch.
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 5)
        .onAppear {
            onImpression()
            if shouldAutoplayPreview && !reduceMotion {
                FeedPreviewPlayback.shared.schedule(gameID: game.id, urlString: game.previewClipURL, reduceMotion: reduceMotion)
            }
        }
        .onDisappear {
            FeedPreviewPlayback.shared.stop(gameID: game.id)
        }
        .onChange(of: reduceMotion) { _, shouldReduceMotion in
            if shouldReduceMotion || !shouldAutoplayPreview {
                FeedPreviewPlayback.shared.stop(gameID: game.id)
            } else {
                FeedPreviewPlayback.shared.schedule(gameID: game.id, urlString: game.previewClipURL, reduceMotion: reduceMotion)
            }
        }
        .onChange(of: shouldAutoplayPreview) { _, shouldPlay in
            if shouldPlay && !reduceMotion && scenePhase == .active {
                FeedPreviewPlayback.shared.schedule(gameID: game.id, urlString: game.previewClipURL, reduceMotion: reduceMotion)
            } else {
                FeedPreviewPlayback.shared.stop(gameID: game.id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && shouldAutoplayPreview && !reduceMotion {
                FeedPreviewPlayback.shared.schedule(gameID: game.id, urlString: game.previewClipURL, reduceMotion: reduceMotion)
            } else if phase != .active {
                FeedPreviewPlayback.shared.stop(gameID: game.id)
            }
        }
    }
}
