import SwiftUI

/// One Instagram-style post for a playable game: creator header, poster
/// you tap (or press Play on) to play, double-tap to like, an action row
/// (like, comment, share, save), the likes line, the caption and a link to
/// the comments. Every number and name comes from the backend.
struct HomePostCard: View {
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
    let onPlayOriginal: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var heartBurst = false

    private var creatorName: String {
        HomePostPolicy.creatorName(ownerID: game.ownerID, displayName: game.creatorDisplayName)
    }

    private var hasCreator: Bool {
        !(game.ownerID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            media
            actionRow
                .padding(.horizontal, 6)
            details
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.post.\(game.id)")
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
            .accessibilityIdentifier("home.post.creator.\(game.id)")

            if HomePostPolicy.offersFollow(viewerID: viewerID, ownerID: game.ownerID, isFollowing: isFollowing) {
                Button("Follow", action: onFollow)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ArcadePulseTheme.electricViolet)
                    .frame(minWidth: ArcadePulseTheme.minimumTarget, minHeight: ArcadePulseTheme.minimumTarget)
                    .accessibilityLabel("Follow \(creatorName)")
                    .accessibilityIdentifier("home.post.follow.\(game.id)")
            }
            Spacer(minLength: 0)
            Menu {
                if let link = HomeShareLink.url(for: game.id) {
                    ShareLink(item: link) { Label("Share", systemImage: "paperplane") }
                }
                Button(action: onNotInterested) {
                    Label("Not interested", systemImage: "eye.slash")
                }
                Button(role: .destructive, action: onReport) {
                    Label("Report", systemImage: "exclamationmark.bubble")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(game.title)")
            .accessibilityIdentifier("home.post.more.\(game.id)")
        }
        .foregroundStyle(ArcadePulseTheme.textPrimary)
    }

    // MARK: Media

    private var media: some View {
        Color.clear
            .aspectRatio(HomePostPolicy.mediaAspect(game.previewAspect), contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { HomePoster(game: game, showsWholePoster: true) }
            .clipped()
            .overlay {
                Image(systemName: "heart.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(.white)
                    .shadow(radius: 12)
                    .scaleEffect(heartBurst ? 1 : 0.4)
                    .opacity(heartBurst ? 0.95 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            // Instagram: a double tap on the photo likes it; a single tap
            // opens the game, because the post is something to play.
            .onTapGesture(count: 2) { likeFromDoubleTap() }
            .onTapGesture(count: 1) { onPlay() }
            .overlay(alignment: .bottomTrailing) {
                Button(action: onPlay) {
                    Label("Play", systemImage: "play.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .frame(minHeight: ArcadePulseTheme.playHeight)
                        .background(ArcadePulseTheme.playGradient(), in: Capsule())
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .padding(12)
                .accessibilityLabel("Play \(game.title)")
                .accessibilityIdentifier("home.post.play.\(game.id)")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.post.media.\(game.id)")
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
                       id: "home.post.like.\(game.id)", action: onToggleLike)
            iconButton("bubble.right", tint: ArcadePulseTheme.textPrimary,
                       label: "Comments on \(game.title)",
                       id: "home.post.comments.\(game.id)", action: onComments)
            if let link = HomeShareLink.url(for: game.id) {
                ShareLink(item: link) {
                    Image(systemName: "paperplane")
                        .font(.title3)
                        .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(ArcadePulseTheme.textPrimary)
                .accessibilityLabel("Share \(game.title)")
                .accessibilityIdentifier("home.post.share.\(game.id)")
            }
            Spacer(minLength: 0)
            iconButton(isSaved ? "bookmark.fill" : "bookmark", tint: ArcadePulseTheme.textPrimary,
                       label: isSaved ? "Remove \(game.title) from saved" : "Save \(game.title)",
                       id: "home.post.save.\(game.id)", action: onToggleSave)
        }
    }

    private func iconButton(_ symbol: String, tint: Color, label: String, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: ArcadePulseTheme.minimumTarget, height: ArcadePulseTheme.minimumTarget)
                .contentShape(Rectangle())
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
                    .accessibilityIdentifier("home.post.likes.\(game.id)")
            }
            Text(game.title)
                .font(.subheadline.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home.post.title.\(game.id)")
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
                .accessibilityIdentifier("home.post.remixedFrom.\(game.id)")
            }
            if let caption = HomePostPolicy.caption(caption: game.caption, idea: game.idea) {
                (Text(creatorName).fontWeight(.semibold) + Text(" ") + Text(caption))
                    .font(.subheadline)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.post.caption.\(game.id)")
            }
            FeedHowToPlayLine(gameID: game.id, howItPlays: game.howItPlays,
                              color: ArcadePulseTheme.textSecondary)
            if let topics = game.topics, !topics.isEmpty {
                Text(topics.prefix(4).map { "#\($0)" }.joined(separator: " "))
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseImmersiveFeedStyle.cyan)
                    .lineLimit(1)
                    .accessibilityLabel("Topics: \(topics.prefix(4).joined(separator: ", "))")
            }
            Button(action: onComments) {
                Text(HomePostPolicy.commentsLine(commentCount))
                    .font(.subheadline)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .frame(minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.post.viewComments.\(game.id)")
        }
        .foregroundStyle(ArcadePulseTheme.textPrimary)
    }
}

/// The post photo: the server-made poster when there is one, otherwise the
/// game's stable fallback gradient with its title. Never a fake screenshot.
/// Once the poster has loaded it is an image for VoiceOver ("Poster for
/// <title>", identifier `home.poster.<id>`); the fallback stays hidden.
struct HomePoster: View {
    let game: FeedGame
    /// Feed posts show the whole poster (games are tall, and the hero is
    /// often at the bottom) over a blurred copy of itself; profile grid
    /// tiles crop to fill, like Instagram thumbnails.
    var showsWholePoster = false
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
                            Group {
                                if showsWholePoster {
                                    ZStack {
                                        image.resizable().scaledToFill()
                                            .blur(radius: 28)
                                            .overlay(Color.black.opacity(0.35))
                                        image.resizable().scaledToFit()
                                    }
                                } else {
                                    image.resizable().scaledToFill()
                                }
                            }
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
