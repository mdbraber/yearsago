import Photos
import SwiftUI

/// For the calendar: which days of the past year you opened, how many of
/// their photos you watched, and which days have memories at all. Kept per
/// date ("yyyy-MM-dd"), for a rolling year: days drop out a year later.
@Observable
final class MemoryDays {
    /// Days opened, as "yyyy-MM-dd".
    private(set) var opened: Set<String>
    /// Per day: the photos and videos watched.
    private(set) var watched: [String: Set<String>]
    /// Per day: its memories when last opened, id → years ago.
    private(set) var dayItems: [String: [String: Int]]
    /// Per day of the year ("MM-dd"): the earliest year with a photo or video
    /// that isn't hidden; nil until the library has been read.
    private(set) var firstYears: [String: Int]?
    @ObservationIgnored private var scanning = false

    private static let openedKey = "calendar.opened"
    private static let watchedKey = "calendar.watched"
    private static let itemsKey = "calendar.dayItems"

    init() {
        let defaults = UserDefaults.standard
        opened = Set(defaults.stringArray(forKey: Self.openedKey) ?? [])
        watched = (defaults.dictionary(forKey: Self.watchedKey) as? [String: [String]])?
            .mapValues(Set.init) ?? [:]
        dayItems = defaults.dictionary(forKey: Self.itemsKey) as? [String: [String: Int]] ?? [:]
        moveFromYearLists()
        forgetOldDays()
    }

    /// Before 0.1.24 the lists were kept per year ("openedDays.2027" with
    /// "MM-dd" days), and a new year started them over.
    private func moveFromYearLists() {
        let defaults = UserDefaults.standard
        var moved = false
        for (key, value) in defaults.dictionaryRepresentation() {
            let parts = key.split(separator: ".")
            guard parts.count == 2, let year = Int(parts[1]) else { continue }
            let full = { (day: String) in "\(year)-\(day)" }
            switch parts[0] {
            case "openedDays":
                opened.formUnion((value as? [String] ?? []).map(full))
            case "watchedPhotos":
                for (day, ids) in value as? [String: [String]] ?? [:] { watched[full(day), default: []].formUnion(ids) }
            case "dayItems":
                for (day, items) in value as? [String: [String: Int]] ?? [:] where dayItems[full(day)] == nil {
                    dayItems[full(day)] = items
                }
            case "dayTotals": break
            default: continue
            }
            defaults.removeObject(forKey: key)
            moved = true
        }
        if moved { saveAll() }
    }

    /// The calendar shows a year back from today; older days go.
    private func forgetOldDays() {
        let calendar = Calendar.current
        guard let cutoff = calendar.date(byAdding: .year, value: -1, to: calendar.startOfDay(for: AppModel.today))
        else { return }
        let old = cutoff.dayKey
        let before = opened.count + watched.count + dayItems.count
        opened = opened.filter { $0 >= old }
        watched = watched.filter { $0.key >= old }
        dayItems = dayItems.filter { $0.key >= old }
        if opened.count + watched.count + dayItems.count != before { saveAll() }
    }

    private func saveAll() {
        let defaults = UserDefaults.standard
        defaults.set(opened.sorted(), forKey: Self.openedKey)
        defaults.set(watched.mapValues { $0.sorted() }, forKey: Self.watchedKey)
        defaults.set(dayItems, forKey: Self.itemsKey)
    }

    /// "MM-dd": the day of the year, any year.
    static func dayOfYear(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return String(format: "%02d-%02d", c.month ?? 1, c.day ?? 1)
    }

    /// Notes that a memory of this day was looked at.
    func markOpened(_ date: Date) {
        let key = date.dayKey
        guard !opened.contains(key) else { return }
        opened.insert(key)
        UserDefaults.standard.set(opened.sorted(), forKey: Self.openedKey)
    }

    /// Notes that photos or videos of this day were watched.
    func markWatched(_ ids: [String], on date: Date) {
        markOpened(date)
        let key = date.dayKey
        let new = Set(ids).subtracting(watched[key] ?? [])
        guard !new.isEmpty else { return }
        watched[key, default: []].formUnion(new)
        UserDefaults.standard.set(watched.mapValues { $0.sorted() }, forKey: Self.watchedKey)
    }

    /// The day's memories, after hiding and folding similar photos.
    func setItems(_ items: [String: Int], on date: Date) {
        let key = date.dayKey
        guard dayItems[key] != items else { return }
        dayItems[key] = items
        UserDefaults.standard.set(dayItems, forKey: Self.itemsKey)
    }

    /// The share of the day's memories watched, 0...1; nil if the day
    /// hasn't been opened.
    func progress(on date: Date) -> Double? {
        let key = date.dayKey
        guard opened.contains(key) else { return nil }
        // Only photos still in the day count (hidden or folded ones drop out).
        guard let items = dayItems[key], !items.isEmpty else { return 0 }
        let seen = items.keys.filter { watched[key]?.contains($0) == true }.count
        return Double(seen) / Double(items.count)
    }

    func isOpened(_ date: Date) -> Bool { opened.contains(date.dayKey) }

    #if DEBUG
    /// Screenshots only: this month's earlier days, watched in full or in part.
    func fillWithExamples(today: Date) {
        let calendar = Calendar.current
        let day = calendar.component(.day, from: today)
        let shares: [Double] = [1, 1, 0.5, 1, 0.25, 1, 1, 0.75, 1, 0, 1, 1, 0.6, 1, 1, 0.3]
        for d in 1..<day {
            let share = shares[d % shares.count]
            guard share > 0, let date = calendar.date(byAdding: .day, value: d - day, to: today) else { continue }
            let key = date.dayKey
            opened.insert(key)
            let ids = (0..<8).map { "example-\(key)-\($0)" }
            dayItems[key] = Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) })
            watched[key] = Set(ids.prefix(Int((share * 8).rounded())))
        }
    }
    #endif

    /// Whether the day has photos from an earlier year; nil while still
    /// reading the library.
    func hasMemories(on date: Date) -> Bool? {
        firstYears.map { first in
            first[Self.dayOfYear(date)].map { $0 < Calendar.current.component(.year, from: date) } ?? false
        }
    }

    /// Reads the dates of every photo before today, in the background,
    /// leaving out what's hidden (photos, albums, days, screenshots).
    func scan(settings: Settings) async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        let query = PhotoQuery(settings: settings)
        firstYears = await query.firstYearsWithMemories(before: Calendar.current.startOfDay(for: AppModel.today))
    }
}

extension PhotoQuery {
    /// Per day of the year ("MM-dd"): the earliest year with a photo or
    /// video before `date` that isn't hidden.
    @concurrent func firstYearsWithMemories(before date: Date) async -> [String: Int] {
        let calendar = Calendar.current
        let hiddenInAlbums = hiddenAlbumAssets()
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = includeShared
            ? [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
            : [.typeUserLibrary, .typeiTunesSynced]
        options.predicate = NSPredicate(format: "(mediaType == %d OR mediaType == %d) AND creationDate < %@",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue,
                                        date as NSDate)
        var days: [String: Int] = [:]
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard let created = asset.creationDate else { return }
            if skipScreenshots,
               asset.mediaSubtypes.contains(.photoScreenshot) || asset.mediaSubtypes.contains(.videoScreenRecording) {
                return
            }
            if hiddenAssets.contains(asset.localIdentifier) || hiddenInAlbums.contains(asset.localIdentifier)
                || hiddenDays.contains(created.dayKey) { return }
            let c = calendar.dateComponents([.year, .month, .day], from: created)
            let day = String(format: "%02d-%02d", c.month ?? 1, c.day ?? 1)
            days[day] = min(days[day] ?? .max, c.year ?? 0)
        }
        return days
    }
}

extension View {
    /// The day's memories on screen for a second (a year's grid, a photo
    /// or the slideshow) count as opening the day, for the calendar.
    func countsAsOpeningTheDay() -> some View { modifier(OpensTheDay()) }
}

private struct OpensTheDay: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task(id: model.date) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, model.memories?.years.isEmpty == false else { return }
            model.memoryDays.markOpened(model.date)
        }
    }
}

extension View {
    /// A photo or video on screen counts as watched, for the calendar's
    /// progress rings.
    func watchedForTheCalendar(_ item: MemoryItem, when active: Bool = true) -> some View {
        modifier(WatchesItem(ids: [item.id], active: active))
    }

    /// A year's grid on screen counts as watching all of it.
    func watchedForTheCalendar(_ items: [MemoryItem], when active: Bool) -> some View {
        modifier(WatchesItem(ids: items.map(\.id), active: active))
    }
}

private struct WatchesItem: ViewModifier {
    let ids: [String]
    let active: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        // As soon as it's on screen: a quick swipe past still saw it.
        content.onChange(of: active, initial: true) { _, active in
            if active { model.memoryDays.markWatched(ids, on: model.date) }
        }
    }
}
