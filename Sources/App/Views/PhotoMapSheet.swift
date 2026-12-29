import MapKit
import SwiftUI

/// Where one photo was taken: a map around the exact spot, with a button to
/// open it in Maps.
struct PhotoMapSheet: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .automatic
    /// The street address of the spot.
    @State private var address: String?
    /// What's registered right there (shops, restaurants, sights), nearest first.
    @State private var nearby: [MKMapItem] = []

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
                        camera = .camera(MapCamera(centerCoordinate: location.coordinate, distance: 600))
                    }
                    .task { await lookUp(location) }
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
        VStack(alignment: .leading, spacing: 10) {
            if let address {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            if !nearby.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Here")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(.secondary)
                    ForEach(nearby.prefix(3), id: \.self) { place in
                        Button { place.openInMaps() } label: { nearbyRow(place, from: location) }
                            .buttonStyle(.plain)
                    }
                }
            }
            when(location)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    private func nearbyRow(_ place: MKMapItem, from location: CLLocation) -> some View {
        HStack(spacing: 10) {
            Image(systemName: Self.symbol(for: place.pointOfInterestCategory))
                .font(.system(size: 14, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Palette.coral.opacity(0.15)))
                .foregroundStyle(Palette.coral)
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name ?? "")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(Self.distanceText(place.location.distance(from: location)))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func when(_ location: CLLocation) -> some View {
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
    }

    /// The address, and the places within about 75 metres.
    private func lookUp(_ location: CLLocation) async {
        if let request = MKReverseGeocodingRequest(location: location),
           let item = try? await request.mapItems.first {
            address = item.address?.shortAddress ?? item.address?.fullAddress
        }
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 75)
        if let response = try? await MKLocalSearch(request: request).start() {
            let distance = { (item: MKMapItem) -> CLLocationDistance in item.location.distance(from: location) }
            nearby = response.mapItems.sorted { distance($0) < distance($1) }
        }
    }

    private static func distanceText(_ meters: CLLocationDistance) -> String {
        let measurement = Measurement(value: meters, unit: UnitLength.meters)
        return measurement.formatted(.measurement(width: .abbreviated, usage: .road))
    }

    /// A symbol for a kind of place.
    private static func symbol(for category: MKPointOfInterestCategory?) -> String {
        switch category {
        case .restaurant: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .bakery: "birthday.cake.fill"
        case .brewery, .winery, .nightlife: "wineglass.fill"
        case .hotel: "bed.double.fill"
        case .museum: "building.columns.fill"
        case .park, .nationalPark: "tree.fill"
        case .beach: "beach.umbrella.fill"
        case .school, .university: "graduationcap.fill"
        case .store: "bag.fill"
        case .foodMarket: "cart.fill"
        case .theater, .movieTheater: "theatermasks.fill"
        case .stadium: "sportscourt.fill"
        case .publicTransport: "tram.fill"
        case .airport: "airplane"
        case .hospital, .pharmacy: "cross.case.fill"
        case .amusementPark: "ferris.wheel"
        case .zoo, .aquarium: "pawprint.fill"
        case .library: "books.vertical.fill"
        case .landmark, .castle, .fortress: "star.fill"
        default: "mappin"
        }
    }
}
