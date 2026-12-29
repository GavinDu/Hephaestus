import SwiftUI

/// One game in Discover: who made it, its comic, an action row (like,
/// comment, share, save), the likes line and a link to the comments. In the
/// feed the comic is its moving cover and Play stands in the action row. On
/// its own page the whole comic is there (double-tap its cover to like it,
/// Play to play). Every number and name comes from the backend.
struct HomePostCard: View {
    /// What a card in the feed needs besides the game.
    struct FeedPlace {
        /// Which game it is from the top.
        let position: Int
        /// False while something else is open over the feed.
        let isWatched: Bool
        let onOpen: () -> Void
    }

    let game: FeedGame
    let isLiked: Bool
    let isSaved: Bool
    let isFollowing: Bool
    let likeCount: Int?
    let commentCount: Int?
    let viewerID: String
    let onPlay: () -> Void
    let onToggleLike: () -> Void
    let onToggleSave: () -> Void
    let onFollow: () -> Void
    let onComments: () -> Void
    let onCreator: () -> Void
    let onReport: () -> Void
    let onNotInterested: () -> Void
    let onRemix: () -> Void
    /// Nil on the viewer's own game.
    let onBlock: (() -> Void)?
    let onPlayOriginal: () -> Void
    /// Only for the author of the game.
    var onEditComic: (() -> Void)?
    var onEditPost: (() -> Void)?
    var onTakeDown: (() -> Void)?
    /// Nil on the comic's own page.
    var feed: FeedPlace?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var heartBurst = false

    private var creatorName: String {
        HomePostPolicy.creatorName(ownerID: game.ownerID, displayName: game.creatorDisplayName)
    }

    private var comic: GameComic { ComicPolicy.comic(for: game) }

    private var hasCreator: Bool {
        !(game.ownerID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            if let feed {
                ComicCoverTile(game: game, position: feed.position, isWatched: feed.isWatched,
                               onOpen: feed.onOpen)
                    .padding(.horizontal, 8)
            } else {
                ComicStrip(gameID: game.id, title: game.title, comic: comic, creatorName: creatorName,
                           howToPlay: game.howItPlays?.line, onPlay: onPlay,
                           onDoubleTapCover: likeFromDoubleTap)
                    .padding(.horizontal, 8)
                    .overlay(alignment: .top) { heart }
            }
            actionRow
                .padding(.horizontal, 6)
                .padding(.top, feed == nil ? 0 : 4)
            // At the largest text sizes Play needs a row of its own.
            if feed != nil, dynamicTypeSize.isAccessibilitySize {
                play(fillsRow: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
            details
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(feed == nil ? "home.post" : "feed.post").\(game.id)")
    }

    /// The feed stays behind an open comic, so its controls have names of
    /// their own.
    private func id(_ part: String) -> String {
        "\(feed == nil ? "home.post" : "feed.post").\(part).\(game.id)"
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onCreator) {
                HStack(spacing: 10) {
                    HomeAvatar(name: creatorName, avatarURL: game.creatorAvatarURL, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(creatorName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        if let age = HomePostPolicy.age(publishedAt: game.publishedAt) {
                            Text(age)
                                .font(.caption)
                                .foregroundStyle(ArcadePulseTheme.textSecondary)
                        }
                    }
                }
                .frame(minHeight: ArcadePulseTheme.minimumTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasCreator)
            .accessibilityLabel(hasCreator ? "View profile for \(creatorName)" : creatorName)
            .accessibilityIdentifier(id("creator"))

            if HomePostPolicy.offersFollow(viewerID: viewerID, ownerID: game.ownerID, isFollowing: isFollowing) {
                Button("Follow", action: onFollow)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ArcadePulseTheme.electricViolet)
                    .frame(minWidth: ArcadePulseTheme.minimumTarget, minHeight: ArcadePulseTheme.minimumTarget)
                    .accessibilityLabel("Follow \(creatorName)")
                    .accessibilityIdentifier(id("follow"))
            }
            Spacer(minLength: 0)
            Menu {
                if let onEditComic {
                    Button(action: onEditComic) {
                        Label("Edit my comic", systemImage: "book")
                    }
                    .accessibilityIdentifier(id("editComic"))
                }
                if let onEditPost {
                    Button(action: onEditPost) {
                        Label("Edit its words", systemImage: "pencil")
                    }
                    .accessibilityIdentifier(id("editPost"))
                }
                if let link = HomeShareLink.url(for: game.id) {
                    ShareLink(item: link) { Label("Share", systemImage: "paperplane") }
                }
                Button(action: onRemix) {
                    Label("Remix this game", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier(id("remix"))
                Button(action: onNotInterested) {
                    Label("Not interested", systemImage: "eye.slash")
                }
                if let onTakeDown {
                    Button(role: .destructive, action: onTakeDown) {
                        Label("Take it down", systemImage: "lock")
                    }
                    .accessibilityIdentifier(id("takeDown"))
                }
                Button(role: .destructive, action: onReport) {
                    Label("Report", systemImage: "exclamationmark.bubble")
                }
                if let onBlock {
                    Button(role: .destructive, action: onBlock) {
                        Label("Block creator", systemImage: "hand.raised")
                    }
                    .accessibilityIdentifier(id("block"))
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(game.title)")
            .accessibilityIdentifier(id("more"))
        }
        .foregroundStyle(ArcadePulseTheme.textPrimary)
    }

    // MARK: Liking the cover

    private var heart: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 96))
            .foregroundStyle(.white)
            .shadow(radius: 12)
            .scaleEffect(heartBurst ? 1 : 0.4)
            .opacity(heartBurst ? 0.95 : 0)
            .padding(.top, 140)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func likeFromDoubleTap() {
        if !isLiked { onToggleLike() }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { heartBurst = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            withAnimation(.easeOut(duration: 0.2)) { heartBurst = false }
        }
    }

    // MARK: Actions

    private var actionRow: some View {
        HStack(spacing: 0) {
            iconButton(isLiked ? "heart.fill" : "heart",
                       tint: isLiked ? ArcadePulseTheme.neonMagenta : ArcadePulseTheme.textPrimary,
                       label: isLiked ? "Unlike \(game.title)" : "Like \(game.title)",
                       id: id("like"), action: onToggleLike)
            iconButton("bubble.right", tint: ArcadePulseTheme.textPrimary,
                       label: "Comments on \(game.title)",
                       id: id("comments"), action: onComments)
            if let link = HomeShareLink.url(for: game.id) {
                ShareLink(item: link) {
                    actionIcon("paperplane")
                }
                .foregroundStyle(ArcadePulseTheme.textPrimary)
                .accessibilityLabel("Share \(game.title)")
                .accessibilityIdentifier(id("share"))
            }
            Spacer(minLength: 0)
            if feed != nil, !dynamicTypeSize.isAccessibilitySize {
                play(fillsRow: false)
                    .padding(.trailing, 4)
            }
            iconButton(isSaved ? "bookmark.fill" : "bookmark", tint: ArcadePulseTheme.textPrimary,
                       label: isSaved ? "Remove \(game.title) from saved" : "Save \(game.title)",
                       id: id("save"), action: onToggleSave)
        }
    }

    private func play(fillsRow: Bool) -> some View {
        ComicPlayButton(title: game.title, minHeight: ArcadePulseTheme.minimumTarget,
                        fillsRow: fillsRow, action: onPlay)
            .accessibilityIdentifier(id("play"))
    }

    /// Grows with the reader's text size, and never into its neighbor.
    private func actionIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title3)
            .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 6 : 0)
            .frame(minWidth: ArcadePulseTheme.minimumTarget, minHeight: ArcadePulseTheme.minimumTarget)
            .contentShape(Rectangle())
    }

    private func iconButton(_ symbol: String, tint: Color, label: String, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionIcon(symbol)
                .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let likes = HomePostPolicy.likesLine(likeCount) {
                Text(likes)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier(id("likes"))
            }
            if let remixLine = HomePostPolicy.remixLine(game.remixOf) {
                Button(action: onPlayOriginal) {
                    Label(remixLine, systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                        .frame(minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Plays the original game")
                .accessibilityIdentifier(id("remixedFrom"))
            }
            if let caption = ComicPolicy.captionBelow(game, comic: comic) {
                (Text(creatorName).fontWeight(.semibold) + Text(" ") + Text(caption))
                    .font(.subheadline)
                    .lineLimit(feed == nil ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id("caption"))
            }
            if feed == nil, let topics = game.topics, !topics.isEmpty {
                Text(topics.prefix(4).map { "#\($0)" }.joined(separator: " "))
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseImmersiveFeedStyle.cyan)
                    .lineLimit(1)
                    .accessibilityLabel("Topics: \(topics.prefix(4).joined(separator: ", "))")
            }
            // In the feed the speech bubble is enough until there is one.
            if feed == nil || (commentCount ?? 0) > 0 {
                Button(action: onComments) {
                    Text(HomePostPolicy.commentsLine(commentCount))
                        .font(.subheadline)
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .frame(minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(id("viewComments"))
            }
        }
        .foregroundStyle(ArcadePulseTheme.textPrimary)
    }
}

/// A profile grid tile's photo: the server-made poster when there is one, otherwise the
/// game's stable fallback gradient with its title. Never a fake screenshot.
/// Once the poster has loaded it is an image for VoiceOver ("Poster for
/// <title>", identifier `home.poster.<id>`); the fallback stays hidden.
struct HomePoster: View {
    let game: FeedGame
    /// Told whether the real poster is on screen (true once it loads,
    /// false when there is none or it failed), so a tile can say so.
    var onPosterShown: ((Bool) -> Void)? = nil

    @State private var posterShown = false

    var body: some View {
        LinearGradient(colors: ArcadePulseTheme.fallbackPalette(gameID: game.id),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .bottomLeading) {
                if game.previewPosterURL == nil {
                    Text(game.title)
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2)
                        .padding(16)
                }
            }
            .overlay {
                if let raw = game.previewPosterURL, let url = URL(string: raw) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                                .onAppear { setPosterShown(true) }
                        } else {
                            Color.clear
                                .onAppear { if phase.error != nil { setPosterShown(false) } }
                        }
                    }
                }
            }
            .clipped()
            .onAppear { if game.previewPosterURL == nil { setPosterShown(false) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(HomePostPolicy.posterLabel(title: game.title))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("home.poster.\(game.id)")
            .accessibilityHidden(!posterShown)
    }

    private func setPosterShown(_ shown: Bool) {
        posterShown = shown
        onPosterShown?(shown)
    }
}

/// Avatar circle: the creator's approved image, else their initials on a
/// violet-magenta ring like the Arcade Pulse concept.
struct HomeAvatar: View {
    let name: String
    let avatarURL: String?
    let size: CGFloat
    var ringed: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [ArcadePulseTheme.electricViolet, ArcadePulseTheme.neonMagenta],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            if let url = ArcadePulseCreatorAvatarURLPolicy.resolvedURL(raw: avatarURL,
                                                                       backendBaseURL: BackendConfig.baseURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        initialsText
                    }
                }
                .clipShape(Circle())
            } else {
                initialsText
            }
        }
        .frame(width: size, height: size)
        .padding(ringed ? 3 : 0)
        .overlay {
            if ringed {
                Circle().strokeBorder(
                    AngularGradient(colors: [ArcadePulseTheme.playOrange, ArcadePulseTheme.neonMagenta,
                                             ArcadePulseTheme.electricViolet, ArcadePulseTheme.playOrange],
                                    center: .center),
                    lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }

    private var initialsText: some View {
        Text(HomePostPolicy.initials(name))
            .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
    }
}

/// The web player link a post shares (the same link the feed shares).
enum HomeShareLink {
    static func url(for gameID: String) -> URL? {
        guard PlayerPublishedGameIDPolicy.valid(gameID) else { return nil }
        var parts = URLComponents(url: BackendConfig.baseURL.appendingPathComponent("player"),
                                  resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "game", value: gameID)]
        return parts?.url
    }
}
