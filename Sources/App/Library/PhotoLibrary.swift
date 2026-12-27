import Photos
import UIKit

/// Reads the Apple Photos library: which photos were taken on a calendar
/// day in earlier years, with the user's filters applied.
@Observable
final class PhotoLibrary {
    private(set) var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Bumped when the library changes, so views can reload.
    private(set) var changeCount = 0

    private var observer: ChangeObserver?

    init() {
        if status == .authorized || status == .limited { startObserving() }
    }

    var hasAccess: Bool { status == .authorized || status == .limited }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if hasAccess { startObserving() }
    }

    func refreshStatus() {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    private func startObserving() {
        guard observer == nil else { return }
        let observer = ChangeObserver { [weak self] in self?.changeCount += 1 }
        PHPhotoLibrary.shared().register(observer)
        self.observer = observer
    }

    // MARK: Fetching

    /// Photos and videos taken on `date`'s month and day in every earlier
    /// year, or within `spreadDays` days either side, grouped by year.
    func assetsByYear(onSameDayAs date: Date, spreadDays: Int = 0, settings: Settings) -> [Int: [PHAsset]] {
        let query = PhotoQuery(settings: settings)
        return query.assetsByYear(onSameDayAs: date, spreadDays: spreadDays,
                                  firstYear: query.earliestYear(), hiddenInAlbums: query.hiddenAlbumAssets())
    }

    /// Number of memories on each of the given days, for notifications and
    /// the widget. Uses the quick filters only (no image analysis).

    func fetchOptions(settings: Settings) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.includeAssetSourceTypes = settings.includeSharedAlbums
            ? [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
            : [.typeUserLibrary, .typeiTunesSynced]
        return options
    }

    private var mediaPredicate: NSPredicate {
        NSPredicate(format: "mediaType == %d OR mediaType == %d",
                    PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
    }

    private func earliestYear(settings: Settings) -> Int? {
        let options = fetchOptions(settings: settings)
        options.predicate = mediaPredicate
        options.fetchLimit = 1
        guard let first = PHAsset.fetchAssets(with: options).firstObject?.creationDate else { return nil }
        return Calendar.current.component(.year, from: first)
    }

    /// The same month and day in another year; nil for 29 February in a
    /// year without one.
    private func sameDay(as date: Date, inYear year: Int) -> Date? {
        let calendar = Calendar.current
        var c = calendar.dateComponents([.month, .day], from: date)
        c.year = year
        guard let day = calendar.date(from: c),
              calendar.component(.day, from: day) == c.day else { return nil }
        return day
    }

    // MARK: Albums

    func assetIDs(inAlbums albumIDs: Set<String>) -> Set<String> {
        guard !albumIDs.isEmpty else { return [] }
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: Array(albumIDs), options: nil)
            .enumerateObjects { collection, _, _ in
                PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                    ids.insert(asset.localIdentifier)
                }
            }
        return ids
    }

    /// The user's own albums that contain this asset.
    func albums(containing asset: PHAsset) -> [PHAssetCollection] {
        var albums: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
            .enumerateObjects { collection, _, _ in albums.append(collection) }
        return albums
    }

    func album(id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    func asset(id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }
}

/// Tells the app when anything in the library changes. Photos calls this on
/// a background queue.
private final class ChangeObserver: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in onChange() }
    }
}

/// The library query with the filter settings copied, so it can run away
/// from the main thread (PhotoKit fetches are safe on any thread).
nonisolated struct PhotoQuery: Sendable {
    let includeShared: Bool
    let skipScreenshots: Bool
    let hiddenAssets: Set<String>
    let hiddenDays: Set<String>
    let hiddenAlbums: Set<String>

    @MainActor init(settings: Settings) {
        includeShared = settings.includeSharedAlbums
        skipScreenshots = settings.skipScreenshots
        hiddenAssets = settings.hiddenAssets
        hiddenDays = settings.hiddenDays
        hiddenAlbums = settings.hiddenAlbums
    }

    private func options() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.includeAssetSourceTypes = includeShared
            ? [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
            : [.typeUserLibrary, .typeiTunesSynced]
        return options
    }

    private var mediaPredicate: NSPredicate {
        NSPredicate(format: "mediaType == %d OR mediaType == %d",
                    PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
    }

    func earliestYear() -> Int? {
        let options = options()
        options.predicate = mediaPredicate
        options.fetchLimit = 1
        guard let first = PHAsset.fetchAssets(with: options).firstObject?.creationDate else { return nil }
        return Calendar.current.component(.year, from: first)
    }

    func hiddenAlbumAssets() -> Set<String> {
        guard !hiddenAlbums.isEmpty else { return [] }
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: Array(hiddenAlbums), options: nil)
            .enumerateObjects { collection, _, _ in
                PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                    ids.insert(asset.localIdentifier)
                }
            }
        return ids
    }

    func assetsByYear(onSameDayAs date: Date, spreadDays: Int = 0,
                      firstYear: Int?, hiddenInAlbums: Set<String>) -> [Int: [PHAsset]] {
        let calendar = Calendar.current
        let thisYear = calendar.component(.year, from: date)
        guard let firstYear, firstYear < thisYear else { return [:] }

        var ranges: [NSPredicate] = []
        for year in firstYear..<thisYear {
            guard let day = Self.sameDay(as: date, inYear: year),
                  let start = calendar.date(byAdding: .day, value: -spreadDays, to: day),
                  let end = calendar.date(byAdding: .day, value: spreadDays + 1, to: day)
            else { continue }
            ranges.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate))
        }
        guard !ranges.isEmpty else { return [:] }

        let options = options()
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            mediaPredicate,
            NSCompoundPredicate(orPredicateWithSubpredicates: ranges),
        ])

        var result: [Int: [PHAsset]] = [:]
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard let created = asset.creationDate else { return }
            if skipScreenshots,
               asset.mediaSubtypes.contains(.photoScreenshot) || asset.mediaSubtypes.contains(.videoScreenRecording) {
                return
            }
            if hiddenAssets.contains(asset.localIdentifier) { return }
            if hiddenInAlbums.contains(asset.localIdentifier) { return }
            if hiddenDays.contains(created.dayKey) { return }
            result[calendar.component(.year, from: created), default: []].append(asset)
        }
        return result
    }

    /// The photos for several days, in the background; the earliest year and
    /// hidden albums are looked up once for all of them.
    /// `spreadDays: 3` gives the same week instead of the day itself.
    @concurrent func counts(for days: [Date], spreadDays: Int = 0) async -> Unchecked<[Date: [Int: [PHAsset]]]> {
        let firstYear = earliestYear()
        let hidden = hiddenAlbumAssets()
        var result: [Date: [Int: [PHAsset]]] = [:]
        for day in days {
            result[day] = assetsByYear(onSameDayAs: day, spreadDays: spreadDays, firstYear: firstYear, hiddenInAlbums: hidden)
        }
        return Unchecked(result)
    }

    private static func sameDay(as date: Date, inYear year: Int) -> Date? {
        let calendar = Calendar.current
        var c = calendar.dateComponents([.month, .day], from: date)
        c.year = year
        guard let day = calendar.date(from: c),
              calendar.component(.day, from: day) == c.day else { return nil }
        return day
    }
}
