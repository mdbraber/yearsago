import Photos
import SwiftUI

enum Route: Hashable {
    /// The years, swiping left and right, starting at this many years ago.
    case years(startYearsAgo: Int)
    case settings
}

enum Sheet: Identifiable {
    case calendar
    case places
    case slideshow(startYearsAgo: Int)
    case thenNow(MemoryItem)
    case hideFromAlbum(MemoryItem)

    var id: String {
        switch self {
        case .calendar: "calendar"
        case .places: "places"
        case .slideshow(let start): "slideshow-\(start)"
        case .thenNow(let item): "thennow-\(item.id)"
        case .hideFromAlbum(let item): "album-\(item.id)"
        }
    }
}

@Observable
final class AppModel {
    let settings = Settings()
    let library = PhotoLibrary()
    let places = PlaceNames()

    /// The day being looked back from; today unless picked in the calendar.
    var date = Calendar.current.startOfDay(for: .now)
    private(set) var memories: DayMemories?
    /// Where the day's memories were taken; filled in after loading.
    private(set) var placeSummary: PlaceSummary?
    private(set) var isLoading = false
    var path: [Route] = []
    var sheet: Sheet?
    /// Opens this item (index within its year) when the year page appears.
    var pendingItemIndex: Int?
    #if DEBUG
    /// Screenshots only: a library photo to use as the "now" picture in Then & Now.
    var demoNowItem: MemoryItem?
    #endif
    /// Favourite changes made here, until Photos reports them back.
    private var favouriteOverrides: [String: Bool] = [:]
    private var loadTask: Task<Void, Never>?

    var isToday: Bool { Calendar.current.isDateInToday(date) }

    // MARK: Loading

    func reload() {
        loadTask?.cancel()
        loadTask = Task { await load() }
    }

    private func load() async {
        guard library.hasAccess else { return }
        isLoading = true
        defer { isLoading = false }
        let day = date
        var byYear = library.assetsByYear(onSameDayAs: day, settings: settings)
        var fallback = false
        if byYear.isEmpty {
            byYear = library.assetsByYear(onSameDayAs: day, spreadDays: 3, settings: settings)
            fallback = !byYear.isEmpty
        }
        let thisYear = Calendar.current.component(.year, from: day)
        // Show the day's photos at once; leaving out documents and folding
        // similar photos (slow, it looks at every photo) follows below.
        // Without this, a newly picked day kept showing the previous day.
        if memories?.date != day {
            let quick = byYear.keys.sorted(by: >).map { year in
                YearGroup(year: year, yearsAgo: thisYear - year, items: byYear[year, default: []].map(MemoryItem.init))
            }
            memories = DayMemories(date: day, isWeekFallback: fallback, years: quick)
            favouriteOverrides = [:]
            placeSummary = nil
        }
        var groups: [YearGroup] = []
        for year in byYear.keys.sorted(by: >) {
            let items = await ImageAnalysis.refine(byYear[year, default: []].map(MemoryItem.init), settings: settings)
            if Task.isCancelled { return }
            if !items.isEmpty {
                groups.append(YearGroup(year: year, yearsAgo: thisYear - year, items: items))
            }
        }
        memories = DayMemories(date: day, isWeekFallback: fallback, years: groups)
        favouriteOverrides = [:]
        placeSummary = nil
        Task { await loadPlaces(for: groups) }
        if isToday { BackgroundRefresh.updateWidgetAndNotifications(model: self) }
    }

    /// Names the places in the memories: one lookup per ~10 km area.
    private func loadPlaces(for groups: [YearGroup]) async {
        var byName: [String: PlaceSummary.Place] = [:]
        var yearCounts: [Int: [String: Int]] = [:]
        var areaNames: [String: String] = [:]
        for group in groups {
            for item in group.items {
                guard let location = item.location else { continue }
                let area = PlaceNames.areaKey(location)
                var name = areaNames[area]
                if name == nil {
                    name = await places.name(near: location)
                    areaNames[area] = name ?? ""
                }
                guard let name, !name.isEmpty else { continue }
                if var place = byName[name] {
                    place.count += 1
                    place.yearsAgo = min(place.yearsAgo, group.yearsAgo)
                    byName[name] = place
                } else {
                    byName[name] = .init(name: name, coordinate: location.coordinate, count: 1, yearsAgo: group.yearsAgo)
                }
                yearCounts[group.yearsAgo, default: [:]][name, default: 0] += 1
            }
        }
        guard groups == memories?.years else { return }
        placeSummary = PlaceSummary(
            places: byName.values.sorted { $0.count > $1.count },
            byYear: yearCounts.mapValues { counts in counts.sorted { $0.value > $1.value }.map(\.key) })
    }

    /// Called when the app comes to the front: moves on to the new day if
    /// the user was looking at today, and loads if nothing is loaded yet.
    func becameActive() {
        library.refreshStatus()
        let today = Calendar.current.startOfDay(for: .now)
        if followsToday && date != today {
            date = today
            path = []
            reload()
        } else if memories == nil {
            reload()
        }
    }

    /// False while the user looks at a day picked in the calendar.
    private var followsToday = true

    func show(date newDate: Date) {
        date = Calendar.current.startOfDay(for: newDate)
        followsToday = isToday
        path = []
        reload()
    }

    // MARK: Favourites

    func isFavourite(_ item: MemoryItem) -> Bool {
        favouriteOverrides[item.id] ?? item.asset.isFavorite
    }

    func toggleFavourite(_ item: MemoryItem) {
        let new = !isFavourite(item)
        favouriteOverrides[item.id] = new
        Task {
            do {
                try await LibraryWriter.setFavourite(new, assetID: item.id, alsoAlbum: settings.favouritesAlbum)
            } catch {
                favouriteOverrides[item.id] = !new
            }
        }
    }

    // MARK: Hiding

    func hide(_ item: MemoryItem) {
        settings.hiddenAssets.insert(item.id)
        remove { $0.id == item.id }
    }

    func hideDay(of group: YearGroup) {
        let keys = Set(group.items.map(\.date.dayKey))
        settings.hiddenDays.formUnion(keys)
        remove { keys.contains($0.date.dayKey) }
    }

    func hideAlbum(_ album: PHAssetCollection) {
        settings.hiddenAlbums.insert(album.localIdentifier)
        let ids = library.assetIDs(inAlbums: [album.localIdentifier])
        remove { ids.contains($0.id) }
    }

    private func remove(where shouldRemove: (MemoryItem) -> Bool) {
        guard var memories else { return }
        for index in memories.years.indices {
            memories.years[index].items.removeAll(where: shouldRemove)
        }
        memories.years.removeAll { $0.items.isEmpty }
        self.memories = memories
    }

    // MARK: Links

    /// yearsago://today, yearsago://year/5, yearsago://date/2026-12-27,
    /// yearsago://slideshow, yearsago://settings
    func handle(url: URL) {
        guard url.scheme == "yearsago" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        sheet = nil
        switch url.host() {
        case "today":
            show(date: .now)
        case "date":
            if let key = parts.first, let day = Date.fromDayKey(key) { show(date: day) }
        case "year":
            pendingItemIndex = parts.dropFirst().first.flatMap(Int.init)
            path = [.years(startYearsAgo: parts.first.flatMap(Int.init) ?? 1)]
        case "slideshow":
            sheet = .slideshow(startYearsAgo: parts.first.flatMap(Int.init) ?? 1)
        case "settings":
            path = [.settings]
        case "places":
            sheet = .places
        case "theme":
            if let name = parts.first, let kind = ThemeKind(rawValue: name) { settings.theme = kind }
        case "thennow":
            let yearsAgo = parts.first.flatMap(Int.init) ?? 1
            let index = parts.dropFirst().first.flatMap(Int.init) ?? 0
            if let items = memories?.group(yearsAgo: yearsAgo)?.items, items.indices.contains(index) {
                #if DEBUG
                // yearsago://thennow/1/3/5 uses item 5 as the new photo (Simulator has no camera).
                if let now = parts.dropFirst(2).first.flatMap(Int.init), items.indices.contains(now) {
                    demoNowItem = items[now]
                }
                #endif
                sheet = .thenNow(items[index])
            }
        default:
            break
        }
    }
}
