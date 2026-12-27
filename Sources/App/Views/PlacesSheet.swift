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
                            Text(years(for: place.name)).font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.muted)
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

    /// "2025, 2021, 2019": the years with photos from this place, newest first.
    private func years(for name: String) -> String {
        let yearsAgo = (model.placeSummary?.byYear ?? [:]).filter { $0.value.contains(name) }.keys.sorted()
        let groups = model.memories?.years ?? []
        return yearsAgo.compactMap { ago in groups.first { $0.yearsAgo == ago }.map { String($0.year) } }
            .joined(separator: ", ")
    }
}
