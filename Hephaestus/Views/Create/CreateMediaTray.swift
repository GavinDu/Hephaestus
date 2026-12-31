import PhotosUI
import SwiftUI

/// The creator's photos and videos, and a way to add more.
struct CreateMediaTray: View {
    let pictures: [CreatePicture]
    let roles: [UUID: CreateContentRole]
    let most: Int
    /// How many of the picked ones are still being read; 0 when none are.
    let loading: Int
    @Binding var picks: [PhotosPickerItem]
    let onOpen: (UUID) -> Void
    let onCancel: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your photos and videos")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if !pictures.isEmpty {
                    Text("\(photos.count) of \(most)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ArcadePulseTheme.textSecondary)
                        .accessibilityIdentifier("create.media.count")
                }
            }
            if pictures.isEmpty && loading == 0 {
                picker { bigAdd }
            } else {
                // Four in a row on a phone, so the suggested game stays in
                // sight under a full set of pictures.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 140 : 76),
                                             spacing: 8, alignment: .top)], spacing: 8) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, picture in
                        tile(picture, number: index + 1)
                    }
                    ForEach(0..<loading, id: \.self) { _ in
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: tileHeight)
                            .background(ArcadePulseTheme.surface, in: shape)
                    }
                    if loading == 0, photos.count < most { picker { smallAdd } }
                }
                if loading > 0 {
                    HStack {
                        Text("Getting them ready on your device…")
                            .font(.caption)
                            .foregroundStyle(ArcadePulseTheme.textSecondary)
                        Spacer(minLength: 8)
                        // A photo still in iCloud can take a while.
                        Button("Cancel", action: onCancel)
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: ArcadePulseTheme.minimumTarget)
                            .accessibilityIdentifier("create.pick.cancelPreparing")
                    }
                }
            }
        }
    }

    /// What else is in them is shown apart (`CreateFindings`).
    private var photos: [CreatePicture] { pictures.filter { !$0.isPart } }
    private var tileHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? 92 : 78 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    private func picker<Content: View>(@ViewBuilder _ label: () -> Content) -> some View {
        PhotosPicker(selection: $picks, maxSelectionCount: max(1, most - photos.count),
                     selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), label: label)
            .buttonStyle(.plain)
            .accessibilityLabel(pictures.isEmpty ? "Add photos and videos" : "Add more photos and videos")
            .accessibilityIdentifier("create.pick.chooseDrawing")
    }

    private var bigAdd: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.badge.plus")
                .font(.title)
                .foregroundStyle(ArcadePulseTheme.playOrange)
            Text("Add photos and videos")
                .font(.headline)
                .foregroundStyle(.white)
            Text("People, pets, toys, drawings or places. Up to \(most).")
                .font(.caption)
                .foregroundStyle(ArcadePulseTheme.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 116)
        .background(ArcadePulseTheme.surface, in: shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
        .contentShape(Rectangle())
    }

    private var smallAdd: some View {
        VStack(spacing: 6) {
            Image(systemName: "plus").font(.title2.weight(.semibold))
            Text("Add more").font(.caption.weight(.semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: tileHeight)
        .overlay { shape.strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
        .contentShape(Rectangle())
    }

    private func tile(_ picture: CreatePicture, number: Int) -> some View {
        let role = roles[picture.id] ?? picture.role
        let name = picture.name(as: role).map { ", \($0)" } ?? ""
        return Button { onOpen(picture.id) } label: {
            VStack(spacing: 4) {
                CreatePictureThumbnail(picture: picture, role: role)
                    .frame(height: tileHeight)
                    .frame(maxWidth: .infinity)
                    .background(ArcadePulseTheme.raisedSurface)
                    .clipShape(shape)
                    .overlay(alignment: .topLeading) {
                        if picture.isVideo {
                            Image(systemName: "video.fill")
                                .font(.caption2)
                                .foregroundStyle(.white)
                                .padding(5)
                                .background(Color.black.opacity(0.62), in: Capsule())
                                .padding(5)
                        }
                    }
                if let role {
                    Label(role.title, systemImage: role.icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(picture.isVideo ? "Video" : "Picture") \(number)\(name)")
        .accessibilityValue(role?.title ?? "")
        .accessibilityHint("Name it, change what it does, or remove it.")
        .accessibilityIdentifier("create.picture.\(number)")
    }
}

/// A picture as the game shows it: the subject alone, or filling its frame.
struct CreatePictureThumbnail: View {
    let picture: CreatePicture
    let role: CreateContentRole?

    var body: some View {
        // Drawn over a clear box, so a wide picture never makes the box wide.
        Color.clear.overlay {
            if picture.isShownCutOut(as: role) {
                Image(uiImage: picture.shownImage(as: role)).resizable().scaledToFit().padding(6)
            } else {
                Image(uiImage: picture.shownImage(as: role)).resizable().scaledToFill()
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

/// One picture: what it is, what it does in the game, and a way to take it
/// out again.
struct CreatePictureSheet: View {
    @Binding var picture: CreatePicture
    let number: Int
    /// What it does now, recommended or chosen.
    let role: CreateContentRole?
    /// The parts this way to play has.
    let roles: [CreateContentRole]
    let onPickRole: (CreateContentRole?) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CreatePictureThumbnail(picture: picture, role: role)
                .frame(height: 200)
                .frame(maxWidth: .infinity)
                .background(ArcadePulseTheme.raisedSurface)
                .clipShape(RoundedRectangle(cornerRadius: ArcadePulseTheme.surfaceRadius, style: .continuous))
                .accessibilityHidden(true)
            if picture.isVideo {
                Label("The sharpest moment of your video. The video itself stays on your device.", systemImage: "video.fill")
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let line = CreateWording.finishing(picture, as: role) {
                Label(line, systemImage: "wand.and.stars")
                    .font(.footnote)
                    .foregroundStyle(ArcadePulseTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("create.picture.cutOff")
            }
            TemplateQuestion("Who or what is this?", detail: "A name goes in the game.") {
                TextField("Who or what is this?", text: $picture.caption,
                          prompt: Text(picture.signals.plainName.map { "Looks like: \($0)" } ?? "For example: my cat Mochi")
                            .foregroundColor(.white.opacity(ArcadePulseCreateFieldTokens.promptOpacity)))
                    .submitLabel(.done)
                    .modifier(ArcadePulseCreatePublishFieldStyle())
                    .onChange(of: picture.caption) { _, newValue in
                        let bounded = CreateContentPolicy.bounded(newValue, max: CreateContentPolicy.maxCaption)
                        if bounded != newValue { picture.caption = bounded }
                    }
                    .accessibilityLabel("Who or what is this?")
                    .accessibilityHint("Optional. A name like my cat Mochi is kept in the game.")
                    .accessibilityIdentifier("create.picture.caption")
            }
            if !roles.isEmpty {
                TemplateQuestion("What does it do?") {
                    VStack(spacing: 8) {
                        ForEach(roles) { choice in roleRow(choice) }
                    }
                }
            }
            if picture.cutout != nil && role != .place {
                Toggle("Cut it out of the background", isOn: $picture.usesCutout)
                    .tint(ArcadePulseTheme.electricViolet)
                    .foregroundStyle(.white)
                    .frame(minHeight: ArcadePulseTheme.minimumTarget)
                    .accessibilityIdentifier("create.picture.subjectCutout")
            }
            Button(role: .destructive, action: onRemove) {
                Label("Remove from the game", systemImage: "trash")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("create.picture.remove")
        }
    }

    private func roleRow(_ choice: CreateContentRole) -> some View {
        let isOn = choice == role
        return Button { onPickRole(choice) } label: {
            HStack(spacing: 12) {
                Image(systemName: choice.icon)
                    .foregroundStyle(ArcadePulseTheme.playOrange)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    Text(choice.detail).font(.caption).foregroundStyle(ArcadePulseTheme.textSecondary)
                }
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").foregroundStyle(ArcadePulseTheme.playOrange) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .modifier(TemplateCardStyle(isOn: isOn))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.title)
        .accessibilityHint(choice.detail)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("create.picture.role.\(choice.rawValue)")
    }
}
