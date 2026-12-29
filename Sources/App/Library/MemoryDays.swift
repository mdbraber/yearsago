import Photos
import SwiftUI

/// For the calendar: which days of the year (day and month, any year) you
/// have opened this year, and which have memories at all.
@Observable
final class MemoryDays {
    /// Days opened this calendar year, as "MM-dd"; starts empty each year.
    private(set) var opened: Set<String>
    /// Days with photos or videos in an earlier year, as "MM-dd"; nil until
    /// the library has been read.
    private(set) var withMemories: Set<String>?
    @ObservationIgnored private var openedYear: Int
    @ObservationIgnored private var scanning = false

    init() {
        openedYear = Calendar.current.component(.year, from: AppModel.today)
        opened = Set(UserDefaults.standard.stringArray(forKey: Self.key(openedYear)) ?? [])
        // Last year's list is no longer needed.
        UserDefaults.standard.removeObject(forKey: Self.key(openedYear - 1))
    }

    private static func key(_ year: Int) -> String { "openedDays.\(year)" }

    static func key(month: Int, day: Int) -> String { String(format: "%02d-%02d", month, day) }

    static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return key(month: c.month ?? 1, day: c.day ?? 1)
    }

    /// Notes that a memory of this day was looked at.
    func markOpened(_ date: Date) {
        let year = Calendar.current.component(.year, from: AppModel.today)
        if year != openedYear {
            // A new year: start over.
            openedYear = year
            opened = []
        }
        let key = Self.key(date)
        guard !opened.contains(key) else { return }
        opened.insert(key)
        UserDefaults.standard.set(opened.sorted(), forKey: Self.key(year))
    }

    func isOpened(month: Int, day: Int) -> Bool { opened.contains(Self.key(month: month, day: day)) }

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
