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

    /// The photos on the start screen's stack: one from each of three years.
    func highlights(isFavourite: (MemoryItem) -> Bool, round: Int = 0) -> [MemoryItem] {
        highlightPicks(isFavourite: isFavourite, round: round).map(\.item)
    }

    /// Three random photos of the day, from any year, front first; a new
    /// draw on each opening of the app (round), the same draw within one
    /// (so the photos loaded ahead are the ones shown). Photos before videos.
    func highlightPicks(isFavourite: (MemoryItem) -> Bool, round: Int = 0) -> [(group: YearGroup, item: MemoryItem)] {
        let all = years.flatMap { group in group.items.map { (group: group, item: $0) } }
        let stills = all.filter { $0.item.kind != .video }
        var pool = stills.count >= min(3, all.count) ? stills : all
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9_7F4A_7C15
                                  ^ UInt64(bitPattern: Int64(date.timeIntervalSinceReferenceDate)))
        var picks: [(group: YearGroup, item: MemoryItem)] = []
        while picks.count < 3, !pool.isEmpty {
            picks.append(pool.remove(at: Int(random.next() % UInt64(pool.count))))
        }
        return picks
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

/// A small seeded random generator (SplitMix64): the same seed gives the
/// same numbers.
nonisolated struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
