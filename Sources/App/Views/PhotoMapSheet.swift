import MapKit
import SwiftUI

/// Where one photo was taken: a map around the exact spot, with a button to
/// open it in Maps.
struct PhotoMapSheet: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            Group {
                if let location = item.location {
                    Map(position: $camera) {
                        Marker(placeName ?? "", systemImage: "camera.fill", coordinate: location.coordinate)
                            .tint(Palette.coral)
                    }
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                    }
                    .safeAreaInset(edge: .bottom) { footer(location) }
                    .onAppear {
                        camera = .camera(MapCamera(centerCoordinate: location.coordinate, distance: 1200))
                    }
                } else {
                    ContentUnavailableView("No location", systemImage: "mappin.slash",
                                           description: Text("This photo has no location."))
                }
            }
            .navigationTitle(placeName ?? String(localized: "Map"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var placeName: String? { model.places.name(for: item) }

    private func footer(_ location: CLLocation) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.date.formatted(.dateTime.day().month(.wide).year()))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(item.date.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                let mapItem = MKMapItem(location: location, address: nil)
                mapItem.name = placeName
                mapItem.openInMaps(launchOptions: [
                    MKLaunchOptionsMapCenterKey: NSValue(mkCoordinate: location.coordinate),
                ])
            } label: {
                Label("Open in Maps", systemImage: "map")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.coral)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }
}
