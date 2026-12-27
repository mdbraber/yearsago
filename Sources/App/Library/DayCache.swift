import Foundation

/// Remembers which photos were left after leaving out documents and folding
/// similar photos, per day. Opening the app again on the same day then shows
/// the photos at once instead of analysing them again. A result is only used
/// when the day's photos and the settings are still the same.
struct DayCache {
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

    mutating func store(day: String, signature: String, kept: [String: Int]) {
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
