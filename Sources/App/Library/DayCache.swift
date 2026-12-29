import Foundation
import Photos

/// Remembers which photos were left after leaving out documents and folding
/// similar photos, per day. Opening the app again on the same day then shows
/// the photos at once instead of analysing them again. A result is only used
/// when the day's photos and the settings are still the same.
final class DayCache {
    private struct Entry: Codable {
        let signature: String
        /// Kept photo id → number of similar photos folded into it.
        let kept: [String: Int]
    }

    private var entries: [String: Entry]
    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "days-v2.json")

    init() {
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: url))) ?? [:]
    }

    /// What identifies the input: the settings that change the result and
    /// every photo the day starts with.
    static func signature(settings: Settings, ids: [String]) -> String {
        var hasher = FNV1a()
        hasher.add("\(settings.skipDocuments)-\(settings.collapseSimilar)")
        for id in ids.sorted() { hasher.add(id) }
        return String(hasher.value, radix: 16)
    }

    func kept(day: String, signature: String) -> [String: Int]? {
        guard let entry = entries[day], entry.signature == signature else { return nil }
        return entry.kept
    }

    func store(day: String, signature: String, kept: [String: Int]) {
        entries[day] = Entry(signature: signature, kept: kept)
        // Keep the last few weeks of days.
        if entries.count > 40 {
            for key in entries.keys.sorted().prefix(entries.count - 40) { entries[key] = nil }
        }
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}

/// A stable hash (Swift's own Hasher changes between launches).
private struct FNV1a {
    private(set) var value: UInt64 = 0xcbf29ce484222325
    mutating func add(_ string: String) {
        for byte in string.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x100000001b3
        }
        value ^= 0xff
    }
}

/// A day's photos as the start screen shows them: documents left out and
/// near-identical shots folded into one. From the day cache when the day
/// was analysed before (and nothing changed), else analysed now and
/// remembered. Used for the start screen and for the reminder's count.
enum DayRefiner {
    /// Nil when the task was cancelled half way.
    static func groups(day: Date, byYear: [Int: [PHAsset]], settings: Settings, cache: DayCache,
                       progress: (String) -> Void = { _ in }) async -> [YearGroup]? {
        let thisYear = Calendar.current.component(.year, from: day)
        let signature = DayCache.signature(settings: settings, ids: byYear.values.flatMap { $0.map(\.localIdentifier) })
        var groups: [YearGroup] = []
        if let kept = cache.kept(day: day.dayKey, signature: signature) {
            for year in byYear.keys.sorted(by: >) {
                let items = byYear[year, default: []].compactMap { asset -> MemoryItem? in
                    guard let similar = kept[asset.localIdentifier] else { return nil }
                    var item = MemoryItem(asset: asset)
                    item.similarCount = similar
                    return item
                }
                if !items.isEmpty { groups.append(YearGroup(year: year, yearsAgo: thisYear - year, items: items)) }
            }
            return groups
        }
        for year in byYear.keys.sorted(by: >) {
            let items = await ImageAnalysis.refine(byYear[year, default: []].map(MemoryItem.init), settings: settings)
            if Task.isCancelled { return nil }
            progress("analysed \(year): \(byYear[year, default: []].count) → \(items.count)")
            if !items.isEmpty { groups.append(YearGroup(year: year, yearsAgo: thisYear - year, items: items)) }
        }
        var kept: [String: Int] = [:]
        for group in groups { for item in group.items { kept[item.id] = item.similarCount } }
        cache.store(day: day.dayKey, signature: signature, kept: kept)
        return groups
    }
}
