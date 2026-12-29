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
    /// A few photos to rotate through, one year after another; for the
    /// coming week only.
    var photos: [WidgetPhoto]? = nil
    /// True when the day itself has nothing and `photos` are from the same
    /// week in earlier years.
    var isWeek: Bool? = nil

    var year: Int { Calendar.current.component(.year, from: date) }
}

/// A small copy of one photo in the shared folder.
nonisolated struct WidgetPhoto: Codable, Hashable, Sendable {
    /// File name in the shared folder.
    var file: String
    /// The photo's identifier in the library, to open it from the widget.
    var id: String
    var yearsAgo: Int
    /// Where it was taken ("Haarlem"), if known.
    var place: String? = nil
}

/// Links the widget opens.
nonisolated enum WidgetLink {
    /// One photo; `yearsAgo` opens its year if the photo itself is gone.
    static func photo(_ photo: WidgetPhoto, day: Date) -> URL {
        var c = URLComponents()
        c.scheme = "yearsago"; c.host = "photo"
        c.queryItems = [URLQueryItem(name: "id", value: photo.id),
                        URLQueryItem(name: "y", value: String(photo.yearsAgo)),
                        URLQueryItem(name: "date", value: dayKey(day))]
        return c.url ?? URL(string: "yearsago://today")!
    }

    /// The start screen with this photo in front of the stack.
    static func front(_ photo: WidgetPhoto, day: Date) -> URL {
        var c = URLComponents()
        c.scheme = "yearsago"; c.host = "today"
        c.queryItems = [URLQueryItem(name: "front", value: photo.id),
                        URLQueryItem(name: "date", value: dayKey(day))]
        return c.url ?? URL(string: "yearsago://today")!
    }

    /// One year of a day.
    static func year(_ yearsAgo: Int, day: Date) -> URL {
        URL(string: "yearsago://year/\(yearsAgo)?date=\(dayKey(day))")!
    }

    private static func dayKey(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

nonisolated struct WidgetSnapshot: Codable, Sendable {
    var days: [WidgetDay]
    var updated: Date

    func day(for date: Date, calendar: Calendar = .current) -> WidgetDay? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    /// The first day after `date` that has memories.
    func nextDay(after date: Date, calendar: Calendar = .current) -> WidgetDay? {
        let start = calendar.startOfDay(for: date)
        return days.first { $0.date > start && $0.count > 0 }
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
