import CoreLocation
import Photos

enum MediaKind: Hashable {
    case photo
    case livePhoto
    case video
}

/// One photo or video shown in the app.
struct MemoryItem: Identifiable, Hashable {
    /// The Photos library's local identifier.
    let id: String
    let asset: PHAsset
    let date: Date
    let kind: MediaKind
    /// Number of near-identical photos folded into this one.
    var similarCount = 0

    init(asset: PHAsset) {
        self.id = asset.localIdentifier
        self.asset = asset
        self.date = asset.creationDate ?? .distantPast
        if asset.mediaType == .video {
            kind = .video
        } else if asset.mediaSubtypes.contains(.photoLive) {
            kind = .livePhoto
        } else {
            kind = .photo
        }
    }

    var duration: TimeInterval { asset.duration }
    var location: CLLocation? { asset.location }
    var aspectRatio: CGFloat {
        asset.pixelHeight > 0 ? CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight) : 1
    }
}

/// Everything from one earlier year.
struct YearGroup: Identifiable, Hashable {
    var id: Int { year }
    let year: Int
    let yearsAgo: Int
    var items: [MemoryItem]

    var photoCount: Int { items.filter { $0.kind != .video }.count }
    var videoCount: Int { items.filter { $0.kind == .video }.count }
}

/// What the app shows for the date being looked back from.
struct DayMemories: Hashable {
    /// The date being looked back from (normally today).
    let date: Date
    /// True when the day itself had nothing and these are from the same week.
    let isWeekFallback: Bool
    var years: [YearGroup]

    var count: Int { years.reduce(0) { $0 + $1.items.count } }

    /// The photos on the start screen's stack: one per year for the first
    /// three years, a favourite first, then the year's other photos in turn.
    func highlights(isFavourite: (MemoryItem) -> Bool, round: Int = 0) -> [MemoryItem] {
        let picks = years.compactMap { group -> MemoryItem? in
            // Photos before videos, favourites first; each opening of the
            // app (round) shows the next one.
            let stills = group.items.filter { $0.kind != .video }
            let candidates = stills.isEmpty ? group.items
                : stills.filter(isFavourite) + stills.filter { !isFavourite($0) }
            guard !candidates.isEmpty else { return nil }
            return candidates[((round % candidates.count) + candidates.count) % candidates.count]
        }
        return Array(picks.prefix(3))
    }
    func group(yearsAgo: Int) -> YearGroup? { years.first { $0.yearsAgo == yearsAgo } }
}

extension Date {
    /// "2019-12-27", used to remember hidden days and name widget files.
    nonisolated var dayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func fromDayKey(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// Wraps a value that is safe to pass between threads in practice but not
/// marked Sendable by its framework (photos, players, assets).
nonisolated struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
