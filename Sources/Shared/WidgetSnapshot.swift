import Foundation

/// What the widget shows for one day. The app works these out for the next
/// days (the widget itself cannot read the photo library) and stores them
/// in the shared app group folder.
nonisolated struct WidgetDay: Codable, Hashable, Sendable {
    /// Start of the day this entry is for.
    var date: Date
    /// Number of photos and videos from this day in earlier years.
    var count: Int
    /// How many years ago each year with memories was, newest first.
    var yearsAgo: [Int]
    /// File name of a small picture in the shared folder, if any.
    var thumbnail: String?
    /// How many years ago the thumbnail was taken.
    var thumbnailYearsAgo: Int?
}

nonisolated struct WidgetSnapshot: Codable, Sendable {
    var days: [WidgetDay]
    var updated: Date

    func day(for date: Date, calendar: Calendar = .current) -> WidgetDay? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }
}

nonisolated enum SharedStore {
    static var groupID: String {
        Bundle.main.object(forInfoDictionaryKey: "YAAppGroup") as? String ?? "group.org.yearsago.app"
    }

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    private static var snapshotURL: URL? {
        folder?.appending(path: "widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let url = snapshotURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func fileURL(_ name: String) -> URL? {
        folder?.appending(path: name)
    }
}
