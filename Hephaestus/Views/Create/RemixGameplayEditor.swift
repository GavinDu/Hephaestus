import SwiftUI

/// Lets a remix change how its parent plays: the way to play (genre), the
/// pace, the goal, and for games with hazards the lives and how hard the
/// hazards press. Shown only for parents whose recipe the backend kept.
struct RemixGameplayEditor: View {
    @Binding var draft: RemixGameplayDraft
    let catalog: GenreCatalog?

    private var genres: [GenreCatalog.Genre] {
        (catalog?.genres ?? []).filter { draft.allows(genre: $0.id) }
    }

    var body: some View {
        Section {
            if genres.count > 1 {
                Picker("Way to play", selection: $draft.genre) {
                    ForEach(genres) { genre in
                        Text(genre.name).tag(genre.id)
                    }
                }
                .accessibilityIdentifier("remix.gameplay.genre")
            }
            Picker("Pace", selection: $draft.pace) {
                ForEach(RemixGameplayDraft.paces, id: \.self) { pace in
                    Text(RemixGameplayDraft.paceName(pace)).tag(pace)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("remix.gameplay.pace")
            Stepper(draft.goalLabel, value: $draft.goal, in: draft.goalRange)
                .accessibilityIdentifier("remix.gameplay.goal")
            if draft.showsLives {
                Stepper("Lives: \(draft.lives)", value: $draft.lives, in: RemixGameplayDraft.livesRange)
                    .accessibilityIdentifier("remix.gameplay.lives")
                Toggle("Gentler hazards", isOn: $draft.gentleHazards)
                    .accessibilityIdentifier("remix.gameplay.gentle")
            }
        } header: {
            Text("How your remix plays")
        } footer: {
            Text(draft.changesGameplay
                 ? "Your remix plays differently from the original."
                 : "Leave these as they are to keep the original's gameplay.")
        }
    }
}
