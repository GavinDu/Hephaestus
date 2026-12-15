import SwiftUI

/// Lets a creator choose how their game plays (genre) and how it looks
/// (style). Styles follow the genre: only the ones it lists are offered.
private struct PickerChip: Identifiable {
    let id: String
    let title: String
}

struct GenreStylePicker: View {
    let catalog: GenreCatalog
    @Binding var selection: GenreStyleSelection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How it plays")
                .font(.subheadline.weight(.semibold))
            chipRow(
                items: catalog.genres.map { PickerChip(id: $0.id, title: $0.name) },
                selected: selection.shownGenreID(in: catalog),
                idPrefix: "create.genre"
            ) { selection.pickGenre($0, in: catalog) }
            if let genre = catalog.genre(selection.shownGenreID(in: catalog)) {
                Text(genre.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("How it looks")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)
            let styles = catalog.styles(for: selection.genreID)
            chipRow(
                items: styles.map { PickerChip(id: $0.id, title: $0.name) },
                selected: selection.shownStyleID(in: catalog),
                idPrefix: "create.style"
            ) { selection.pickStyle($0, in: catalog) }
            if let style = styles.first(where: { $0.id == selection.shownStyleID(in: catalog) }) {
                Text(style.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create.genreStylePicker")
    }

    private func chipRow(
        items: [PickerChip],
        selected: String?,
        idPrefix: String,
        onPick: @escaping (String) -> Void
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    let isOn = item.id == selected
                    Button {
                        onPick(item.id)
                    } label: {
                        Text(item.title)
                            .font(.subheadline.weight(isOn ? .bold : .regular))
                            .padding(.horizontal, 14)
                            .frame(minHeight: ArcadePulseTheme.minimumTarget)
                    }
                    .buttonStyle(.bordered)
                    .tint(isOn ? ArcadePulseTheme.electricViolet : .secondary)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("\(idPrefix).\(item.id)")
                }
            }
        }
    }
}
