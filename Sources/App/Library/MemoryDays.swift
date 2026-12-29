import Photos
import SwiftUI

/// For the calendar: which days of the year (day and month, any year) you
/// have opened this year, how many of their photos you've watched, and
/// which days have memories at all.
@Observable
final class MemoryDays {
    /// Days opened this calendar year, as "MM-dd"; starts empty each year.
    private(set) var opened: Set<String>
    /// Per day ("MM-dd"): the photos and videos watched this year.
    private(set) var watched: [String: Set<String>]
    /// Per day ("MM-dd"): its memories when last opened, id → years ago.
    private(set) var dayItems: [String: [String: Int]]
    /// Days with photos or videos in an earlier year, as "MM-dd"; nil until
    /// the library has been read.
    private(set) var withMemories: Set<String>?
    @ObservationIgnored private var openedYear: Int
    @ObservationIgnored private var scanning = false

    init() {
        let year = Calendar.current.component(.year, from: AppModel.today)
        openedYear = year
        let defaults = UserDefaults.standard
        opened = Set(defaults.stringArray(forKey: Self.key(year)) ?? [])
        watched = (defaults.dictionary(forKey: Self.watchedKey(year)) as? [String: [String]])?
            .mapValues(Set.init) ?? [:]
        dayItems = defaults.dictionary(forKey: Self.itemsKey(year)) as? [String: [String: Int]] ?? [:]
        // Last year's lists are no longer needed.
        for key in [Self.key(year - 1), Self.watchedKey(year - 1), Self.itemsKey(year - 1),
                    "dayTotals.\(year)" /* replaced by the day's photos */] {
            defaults.removeObject(forKey: key)
        }
    }

    private static func key(_ year: Int) -> String { "openedDays.\(year)" }
    private static func watchedKey(_ year: Int) -> String { "watchedPhotos.\(year)" }
    private static func itemsKey(_ year: Int) -> String { "dayItems.\(year)" }

    static func key(month: Int, day: Int) -> String { String(format: "%02d-%02d", month, day) }

    static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return key(month: c.month ?? 1, day: c.day ?? 1)
    }

    /// A new year starts over.
    private func startOverIfNewYear() -> Int {
        let year = Calendar.current.component(.year, from: AppModel.today)
        if year != openedYear {
            openedYear = year
            opened = []
            watched = [:]
            dayItems = [:]
        }
        return year
    }

    /// Notes that a memory of this day was looked at.
    func markOpened(_ date: Date) {
        let year = startOverIfNewYear()
        let key = Self.key(date)
        guard !opened.contains(key) else { return }
        opened.insert(key)
        UserDefaults.standard.set(opened.sorted(), forKey: Self.key(year))
    }

    /// Notes that photos or videos of this day were watched.
    func markWatched(_ ids: [String], on date: Date) {
        markOpened(date)
        let year = startOverIfNewYear()
        let key = Self.key(date)
        let new = Set(ids).subtracting(watched[key] ?? [])
        guard !new.isEmpty else { return }
        watched[key, default: []].formUnion(new)
        UserDefaults.standard.set(watched.mapValues { $0.sorted() }, forKey: Self.watchedKey(year))
    }

    /// The day's memories, after hiding and folding similar photos.
    func setItems(_ items: [String: Int], on date: Date) {
        let year = startOverIfNewYear()
        let key = Self.key(date)
        guard dayItems[key] != items else { return }
        dayItems[key] = items
        UserDefaults.standard.set(dayItems, forKey: Self.itemsKey(year))
    }

    /// The share of the day's memories watched this year, 0...1; nil if
    /// the day hasn't been opened.
    func progress(month: Int, day: Int) -> Double? {
        let key = Self.key(month: month, day: day)
        guard opened.contains(key) else { return nil }
        // Only photos still in the day count (hidden or folded ones drop out).
        guard let items = dayItems[key], !items.isEmpty else { return 0 }
        let seen = items.keys.filter { watched[key]?.contains($0) == true }.count
        return Double(seen) / Double(items.count)
    }

    func isOpened(month: Int, day: Int) -> Bool { opened.contains(Self.key(month: month, day: day)) }

    #if DEBUG
    /// Screenshots only: this month's earlier days, watched in full or in part.
    func fillWithExamples(today: Date) {
        let calendar = Calendar.current
        let day = calendar.component(.day, from: today)
        let month = calendar.component(.month, from: today)
        let shares: [Double] = [1, 1, 0.5, 1, 0.25, 1, 1, 0.75, 1, 0, 1, 1, 0.6, 1, 1, 0.3]
        for d in 1..<day {
            let share = shares[d % shares.count]
            guard share > 0 else { continue }
            let key = Self.key(month: month, day: d)
            opened.insert(key)
            let ids = (0..<8).map { "example-\(key)-\($0)" }
            dayItems[key] = Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) })
            watched[key] = Set(ids.prefix(Int((share * 8).rounded())))
        }
    }
    #endif

    /// Nil while still reading the library.
    func hasMemories(month: Int, day: Int) -> Bool? {
        withMemories.map { $0.contains(Self.key(month: month, day: day)) }
    }

    /// Reads the dates of every photo before this year, in the background,
    /// leaving out what's hidden (photos, albums, days, screenshots).
    func scan(settings: Settings) async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        let query = PhotoQuery(settings: settings)
        let before = Calendar.current.date(from: DateComponents(
            year: Calendar.current.component(.year, from: AppModel.today), month: 1, day: 1)) ?? .now
        withMemories = await query.daysWithMemories(before: before)
    }
}

extension PhotoQuery {
    /// Every day of the year ("MM-dd") with a photo or video before `date`
    /// that isn't hidden.
    @concurrent func daysWithMemories(before date: Date) async -> Set<String> {
        let calendar = Calendar.current
        let hiddenInAlbums = hiddenAlbumAssets()
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = includeShared
            ? [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
            : [.typeUserLibrary, .typeiTunesSynced]
        options.predicate = NSPredicate(format: "(mediaType == %d OR mediaType == %d) AND creationDate < %@",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue,
                                        date as NSDate)
        var days = Set<String>()
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard let created = asset.creationDate else { return }
            if skipScreenshots,
               asset.mediaSubtypes.contains(.photoScreenshot) || asset.mediaSubtypes.contains(.videoScreenRecording) {
                return
            }
            if hiddenAssets.contains(asset.localIdentifier) || hiddenInAlbums.contains(asset.localIdentifier)
                || hiddenDays.contains(created.dayKey) { return }
            let c = calendar.dateComponents([.month, .day], from: created)
            days.insert(String(format: "%02d-%02d", c.month ?? 1, c.day ?? 1))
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
