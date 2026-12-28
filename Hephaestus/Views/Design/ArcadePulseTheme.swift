import SwiftUI

// MARK: - Arcade Pulse (epic #172, foundation #173)
//
// One source of truth for the visual design of Discover, playable cards,
// player entry and creator actions. These are UI colors only: a colorful
// fallback is never a recorded preview, real user engagement metric, or
// replacement for source artwork.
enum ArcadePulseTheme {
    static let canvasRGB = (red: 0.045, green: 0.034, blue: 0.087)
    static let canvas = Color(
        red: canvasRGB.red, green: canvasRGB.green, blue: canvasRGB.blue
    )
    static let surface = Color(red: 0.094, green: 0.072, blue: 0.153)
    static let raisedSurface = Color(red: 0.150, green: 0.112, blue: 0.227)
    // Keep RGB single-sourced: source components let the pure test verify
    // normal-text WCAG contrast without relying on platform Color bridging.
    static let electricVioletRGB = (red: 0.57, green: 0.36, blue: 0.99)
    static let electricViolet = Color(
        red: electricVioletRGB.red,
        green: electricVioletRGB.green,
        blue: electricVioletRGB.blue
    )
    /// Used for normal-size labels on a solid violet CTA. White-on-violet
    /// is only ~4.08:1 with this palette; black is ~5.15:1 (WCAG AA).
    static let onElectricViolet = Color.black

    private static func srgbLuminanceChannel(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    static var electricVioletLuminance: Double {
        0.2126 * srgbLuminanceChannel(electricVioletRGB.red) +
        0.7152 * srgbLuminanceChannel(electricVioletRGB.green) +
        0.0722 * srgbLuminanceChannel(electricVioletRGB.blue)
    }

    static var electricVioletContrastWithBlack: Double {
        (electricVioletLuminance + 0.05) / 0.05
    }

    static var electricVioletContrastWithWhite: Double {
        1.05 / (electricVioletLuminance + 0.05)
    }
    static let neonMagenta = Color(red: 0.96, green: 0.26, blue: 0.74)
    static let playOrange = Color(red: 1.0, green: 0.70, blue: 0.29)
    static let playOrangeDeep = Color(red: 1.0, green: 0.48, blue: 0.30)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.86)
    static let subtleBorder = Color.white.opacity(0.20)

    static let pillRadius: CGFloat = 14
    static let surfaceRadius: CGFloat = 22
    static let minimumTarget: CGFloat = 44
    static let playHeight: CGFloat = 48

    // Fallback palette choices are per-game, not an invented poster. Keep
    // the same five color-pairs as the already validated feed while moving
    // the two duplicated definitions to one shared location.
    static let fallbackPalettes: [[Color]] = [
        [Color(red: 0.31, green: 0.20, blue: 0.67), Color(red: 0.10, green: 0.55, blue: 0.69)],
        [Color(red: 0.86, green: 0.29, blue: 0.48), Color(red: 0.98, green: 0.57, blue: 0.31)],
        [Color(red: 0.10, green: 0.48, blue: 0.39), Color(red: 0.55, green: 0.69, blue: 0.30)],
        [Color(red: 0.16, green: 0.33, blue: 0.68), Color(red: 0.39, green: 0.63, blue: 0.92)],
        [Color(red: 0.49, green: 0.24, blue: 0.59), Color(red: 0.82, green: 0.40, blue: 0.63)]
    ]

    static func fallbackPalette(gameID: String) -> [Color] {
        fallbackPalettes[ForYouPageLayout.fallbackPaletteIndex(
            gameID: gameID, paletteCount: fallbackPalettes.count)]
    }

    static func playGradient(highContrast: Bool = false) -> LinearGradient {
        // Reduce the two-color blend to a solid, very legible button when
        // the user requests increased contrast. No animated glow is required.
        LinearGradient(
            colors: highContrast ? [playOrange, playOrange] : [playOrange, playOrangeDeep],
            startPoint: .leading, endPoint: .trailing
        )
    }
}

/// The cool accent beside the warm play colors.
enum ArcadePulseImmersiveFeedStyle {
    static let cyan = Color(red: 0.32, green: 0.88, blue: 0.98)
}

// The legacy platform-neutral tokens are retained for List, form, library
// and system-sheet presentation. Arcade Pulse tokens above intentionally
// apply only where a dark, media-dominant context is actually being used.
enum HephaestusDesign {
    static let pageBackground = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    static let elevatedBackground = Color(uiColor: .tertiarySystemGroupedBackground)
    static let cardRadius: CGFloat = 22
    static let compactCardRadius: CGFloat = 14
    static let sectionRadius: CGFloat = 20
    static let horizontalInset: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let minimumActionHeight: CGFloat = 44
    static let cardPadding: CGFloat = 24
    static let stateCardMaxWidth: CGFloat = 360
    static let stateIconSize: CGFloat = 40
    static let subtleBorder = Color(uiColor: .separator).opacity(0.18)
}

// MARK: - Shared native primitives

// Native recovery actions are normal-sized text on dark feed surfaces.
// SwiftUI's default .bordered tint can render violet text on deep violet at
// ~3.65:1; default white on this solid violet also misses AA normal text.
// Keep the actual button target and semantic label while using the existing
// >5:1 black-on-electric-violet design token.
struct ArcadePulseRecoveryButtonStyle: ButtonStyle {
    static let minimumHeight: CGFloat = 48
    static var foregroundContrastRatio: Double {
        ArcadePulseTheme.electricVioletContrastWithBlack
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(ArcadePulseTheme.onElectricViolet)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: Self.minimumHeight)
            .background(
                ArcadePulseTheme.electricViolet,
                in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous)
                    .strokeBorder(configuration.isPressed ? Color.white : Color.clear, lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
    }
}

struct ArcadePulsePlayCTA: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Play now", systemImage: "play.fill")
                // Semantic type scales with the user's chosen text size.
                // The previous fixed 20pt accessibility font stopped scaling
                // and failed the large-text design contract in #173.
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.vertical, 8)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, minHeight: ArcadePulseTheme.playHeight)
                .background(
                    ArcadePulseTheme.playGradient(highContrast: contrast == .increased),
                    in: RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius, style: .continuous)
                        .strokeBorder(contrast == .increased ? Color.black : Color.clear, lineWidth: 2)
                }
                .contentShape(RoundedRectangle(cornerRadius: ArcadePulseTheme.pillRadius))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("game.play")
        .accessibilityHint("Opens this game in the player")
    }
}

/// Admit only trusted-form backend creator avatar source URLs. This is an
/// initial URL check, not proof of redirect or content provenance.
enum ArcadePulseCreatorAvatarURLPolicy {
    static func resolvedURL(raw: String?, backendBaseURL: URL) -> URL? {
        guard let raw else { return nil }
        let input = raw.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty, !input.hasPrefix("//"),
              !input.hasPrefix("\\"),
              !input.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }),
              let decoded = input.removingPercentEncoding,
              !decoded.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }),
              let parsed = URL(string: input),
              backendBaseURL.scheme?.lowercased() == "https",
              let backendHost = backendBaseURL.host, !backendHost.isEmpty,
              backendBaseURL.user == nil, backendBaseURL.password == nil else {
            return nil
        }

        // Backend-relative avatar paths may only resolve to the configured
        // HTTPS backend origin. Explicit absolute HTTPS CDN URLs are allowed.
        let isRelative = parsed.scheme == nil && parsed.host == nil
        guard isRelative || parsed.scheme?.lowercased() == "https",
              let resolved = URL(string: input, relativeTo: backendBaseURL)?.absoluteURL,
              resolved.scheme?.lowercased() == "https",
              let host = resolved.host, !host.isEmpty,
              resolved.user == nil, resolved.password == nil else {
            return nil
        }
        if isRelative {
            guard host.caseInsensitiveCompare(backendHost) == .orderedSame,
                  resolved.port == backendBaseURL.port else { return nil }
        }
        return resolved
    }
}
