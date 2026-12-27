import CoreLocation
import MapKit

/// Turns a photo's location into a place name ("Amsterdam"), on the phone
/// via Apple's maps service, remembering earlier answers.
@Observable
final class PlaceNames {
    private var names: [String: String] = [:]
    private var pending: Set<String> = []

    func name(for item: MemoryItem) -> String? {
        names[item.id]
    }

    func lookUp(_ item: MemoryItem) async {
        guard let location = item.location, names[item.id] == nil, !pending.contains(item.id) else { return }
        // Nearby photos share a name: round to roughly a kilometre.
        let key = String(format: "%.2f,%.2f", location.coordinate.latitude, location.coordinate.longitude)
        if let cached = UserDefaults.standard.string(forKey: "place." + key) {
            names[item.id] = cached
            return
        }
        pending.insert(item.id)
        defer { pending.remove(item.id) }
        guard let request = MKReverseGeocodingRequest(location: location),
              let mapItem = try? await request.mapItems.first else { return }
        let name = mapItem.addressRepresentations?.cityName ?? mapItem.name
        guard let name, !name.isEmpty else { return }
        names[item.id] = name
        UserDefaults.standard.set(name, forKey: "place." + key)
    }

    /// The town or city at a location, shared by everything within about
    /// 10 km. Remembered between launches.
    func name(near location: CLLocation) async -> String? {
        let key = "area." + Self.areaKey(location)
        if let cached = UserDefaults.standard.string(forKey: key) { return cached }
        guard let request = MKReverseGeocodingRequest(location: location),
              let mapItem = try? await request.mapItems.first,
              let name = mapItem.addressRepresentations?.cityName ?? mapItem.name, !name.isEmpty else { return nil }
        UserDefaults.standard.set(name, forKey: key)
        return name
    }

    static func areaKey(_ location: CLLocation) -> String {
        String(format: "%.1f,%.1f", location.coordinate.latitude, location.coordinate.longitude)
    }
}

/// Where the memories of the day were taken.
struct PlaceSummary: Equatable {
    struct Place: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let coordinate: CLLocationCoordinate2D
        var count: Int
        /// The most recent year with photos here, for its colour.
        var yearsAgo: Int

        static func == (a: Place, b: Place) -> Bool { a.name == b.name && a.count == b.count && a.yearsAgo == b.yearsAgo }
    }

    /// All places, most photos first.
    var places: [Place]
    /// Place names per year (years ago), most photos first.
    var byYear: [Int: [String]]

    /// "Amsterdam, Copenhagen and 3 more"
    static func list(_ names: [String], max: Int) -> String {
        guard names.count > max else { return names.formatted(.list(type: .and)) }
        let shown = names.prefix(max).joined(separator: ", ")
        let more = names.count - max
        return more == 1 ? String(localized: "\(shown) and 1 more") : String(localized: "\(shown) and \(more) more")
    }
}
