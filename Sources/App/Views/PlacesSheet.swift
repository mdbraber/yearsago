import MapKit
import SwiftUI

/// Every place in the day's memories on a map, coloured by year, with a list.
struct PlacesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let places = model.placeSummary?.places ?? []
        NavigationStack {
            VStack(spacing: 0) {
                Map(initialPosition: .automatic) {
                    ForEach(places) { place in
                        Annotation(place.name, coordinate: place.coordinate) {
                            Text("\(place.count)")
                                .font(.system(size: 13, weight: .black, design: .rounded))
                                .foregroundStyle(Palette.onYear)
                                .frame(minWidth: 30, minHeight: 30)
                                .padding(.horizontal, 4)
                                .themedBox(Palette.fill(yearsAgo: place.yearsAgo), cornerRadius: 15)
                        }
                    }
                }
                .frame(height: 300)
                List(places) { place in
                    HStack(spacing: 12) {
                        Circle().fill(Palette.fill(yearsAgo: place.yearsAgo)).frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(.system(size: 16, weight: .bold, design: .rounded))
                            // A pill per year, each opening that year.
                            FlowLayout(spacing: 5) {
                                ForEach(years(for: place.name)) { group in
                                    Button { open(group) } label: {
                                        Text(verbatim: String(group.year))
                                            .font(.system(size: 12, weight: .black, design: .rounded))
                                            .foregroundStyle(Palette.onYear)
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .themedBox(Palette.fill(yearsAgo: group.yearsAgo), cornerRadius: 8)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(String(group.year))
                                    .accessibilityHint(yearsAgoText(group.yearsAgo))
                                }
                            }
                            .padding(.top, 3)
                        }
                        Spacer()
                        Text(place.count == 1 ? String(localized: "1 photo") : String(localized: "\(place.count) photos"))
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("Places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    /// The years with photos from this place, newest first.
    private func years(for name: String) -> [YearGroup] {
        let yearsAgo = Set((model.placeSummary?.byYear ?? [:]).filter { $0.value.contains(name) }.keys)
        return (model.memories?.years ?? []).filter { yearsAgo.contains($0.yearsAgo) }
    }

    /// Closes the map and opens that year.
    private func open(_ group: YearGroup) {
        if let url = URL(string: "yearsago://year/\(group.yearsAgo)") { model.handle(url: url) }
    }
}

/// Lays its children out in rows, wrapping to the next row when full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
