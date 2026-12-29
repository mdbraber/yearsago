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
    case photoMap(MemoryItem)
    case walkthrough

    var id: String {
        switch self {
        case .calendar: "calendar"
        case .places: "places"
        case .slideshow(let start): "slideshow-\(start)"
        case .thenNow(let item): "thennow-\(item.id)"
        case .hideFromAlbum(let item): "album-\(item.id)"
        case .photoMap(let item): "map-\(item.id)"
        case .walkthrough: "walkthrough"
        }
    }
}

@Observable
final class AppModel {
    let settings = Settings()
    let library = PhotoLibrary()
    let places = PlaceNames()
    /// Which days you've opened this year, for the calendar.
    let memoryDays = MemoryDays()

    /// The day being looked back from; today unless picked in the calendar.
    var date = Calendar.current.startOfDay(for: AppModel.today)
    private(set) var memories: DayMemories? {
        // The calendar shows how much of each day you've watched.
        didSet {
            guard let memories else { return }
            var items: [String: Int] = [:]
            for group in memories.years { for item in group.items { items[item.id] = group.yearsAgo } }
            memoryDays.setItems(items, on: memories.date)
        }
    }
    /// Where the day's memories were taken; filled in after loading.
    private(set) var placeSummary: PlaceSummary?
    private(set) var isLoading = false
    var path: [Route] = []
    var sheet: Sheet?
    /// Opens this item (index within its year) when the year page appears.
    var pendingItemIndex: Int?
    /// A photo to put in front of the start screen's stack (tapped in the
    /// small widget), until the app goes to the background.
    var frontPhotoID: String?
    #if DEBUG
    /// Screenshots only: a library photo to use as the "now" picture in Then & Now.
    var demoNowItem: MemoryItem?
    #endif
    /// Favourite changes made here, until Photos reports them back.
    private var favouriteOverrides: [String: Bool] = [:]
    /// Favourites as Photos last reported them: screens that were opened
    /// earlier still hold the photos as they were then.
    private var favourites: [String: Bool] = [:]
    private var loadTask: Task<Void, Never>?
    @ObservationIgnored private let dayCache = DayCache()

    var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: Self.today) }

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
        // Another day than the one shown: show the loading screen, never
        // the previous day's photos.
        if memories?.date != day {
            memories = nil
            placeSummary = nil
            favouriteOverrides = [:]
        }
        #if DEBUG
        let clock = ContinuousClock(); let t0 = clock.now
        func mark(_ what: String) { print("YA load \(what): \(clock.now - t0)") }
        #else
        func mark(_ what: String) {}
        #endif
        var byYear = library.assetsByYear(onSameDayAs: day, settings: settings)
        var fallback = false
        if byYear.isEmpty {
            byYear = library.assetsByYear(onSameDayAs: day, spreadDays: 3, settings: settings)
            fallback = !byYear.isEmpty
        }
        mark("fetched \(byYear.values.reduce(0) { $0 + $1.count }) photos in \(byYear.count) years")
        guard let groups = await DayRefiner.groups(day: day, byYear: byYear, settings: settings, cache: dayCache,
                                                   progress: { mark($0) }) else { return }
        if Task.isCancelled { return }
        let loaded = DayMemories(date: day, isWeekFallback: fallback, years: groups)
        // Load the start screen's photos before showing the day, so they
        // don't appear grey after the loading spinner.
        await withTaskGroup(of: Void.self) { group in
            for item in loaded.highlights(isFavourite: { $0.asset.isFavorite }, round: startRound) {
                let asset = Unchecked(item.asset)
                group.addTask { [asset] in await Self.preloadPolaroid(asset) }
            }
        }
        mark("start-screen photos loaded")
        if Task.isCancelled { return }
        memories = loaded
        // Keep a favourite change until Photos reports it: right after the
        // change, the library can still hand back the old value.
        favourites = Dictionary(loaded.years.flatMap(\.items).map { ($0.id, $0.asset.isFavorite) },
                                    uniquingKeysWith: { a, _ in a })
        favouriteOverrides = favouriteOverrides.filter { id, value in favourites[id].map { $0 != value } ?? false }
        placeSummary = nil
        Task { await loadPlaces(for: groups) }
        if isToday { BackgroundRefresh.updateWidgetAndNotifications(model: self) }
    }

    private static func preloadPolaroid(_ asset: Unchecked<PHAsset>) async {
        _ = await ImageLoader.thumbnail(for: asset.value, size: AssetThumbnail.pixels(Polaroid.thumbnailSize))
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
        let next = startRound + 1
        UserDefaults.standard.set(next, forKey: "startScreenRound")
        let today = Calendar.current.startOfDay(for: Self.today)
        if followsToday && date != today {
            startRound = next
            date = today
            path = []
            reload()
        } else if let memories {
            // Back in the app: the start screen shows the next photos,
            // loaded first so they don't appear grey.
            Task {
                let items = memories.highlights(isFavourite: { $0.asset.isFavorite }, round: next)
                await withTaskGroup(of: Void.self) { group in
                    for item in items {
                        let asset = Unchecked(item.asset)
                        group.addTask { [asset] in await Self.preloadPolaroid(asset) }
                    }
                }
                startRound = next
            }
        } else {
            startRound = next
            reload()
        }
    }

    /// Which of each year's photos the start screen shows; one step on
    /// every time the app opens.
    private(set) var startRound = UserDefaults.standard.integer(forKey: "startScreenRound")

    /// Today; in debug builds `-YADate 2026-12-27` pretends it is another
    /// day (screenshots of the sample library, whose photos have one date).
    static var today: Date {
        #if DEBUG
        if let key = UserDefaults.standard.string(forKey: "YADate"), let day = Date.fromDayKey(key) { return day }
        #endif
        return .now
    }

    private func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Runs `action` once `day` is shown and loaded.
    private func afterLoading(_ day: Date, _ action: @escaping @MainActor () -> Void) {
        let day = Calendar.current.startOfDay(for: day)
        if date != day { show(date: day) }
        Task {
            while isLoading || memories?.date != day {
                try? await Task.sleep(for: .milliseconds(100))
                if date != day { return }   // the user went elsewhere
            }
            action()
        }
    }

    /// Opens a photo full screen in its year; its year if the photo is no
    /// longer there (folded into a similar one, hidden or deleted).
    private func openPhoto(id: String?, yearsAgo: Int?) {
        guard let memories else { return }
        for group in memories.years {
            if let index = group.items.firstIndex(where: { $0.id == id }) {
                open(.years(startYearsAgo: group.yearsAgo), index: index)
                return
            }
        }
        if let yearsAgo, memories.group(yearsAgo: yearsAgo) != nil {
            open(.years(startYearsAgo: yearsAgo), index: nil)
        }
    }

    /// Opens a screen fresh, also when the same one is already open.
    private func open(_ route: Route, index: Int?) {
        sheet = nil
        path = []
        Task {
            await Task.yield()
            pendingItemIndex = index
            path = [route]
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
        favouriteOverrides[item.id] ?? favourites[item.id] ?? item.asset.isFavorite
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
            // From the small widget: its photo goes in front of the stack.
            if let key = query(url, "date"), let day = Date.fromDayKey(key) { show(date: day) } else { show(date: Self.today) }
            frontPhotoID = query(url, "front")
        case "date":
            if let key = parts.first, let day = Date.fromDayKey(key) { show(date: day) }
        case "year":
            let yearsAgo = parts.first.flatMap(Int.init) ?? 1
            let index = parts.dropFirst().first.flatMap(Int.init)
            if let key = query(url, "date"), let day = Date.fromDayKey(key) {
                // From the widget: that day's year, once the day is loaded.
                afterLoading(day) { [weak self] in self?.open(.years(startYearsAgo: yearsAgo), index: nil) }
            } else {
                pendingItemIndex = index
                path = [.years(startYearsAgo: yearsAgo)]
            }
        case "photo":
            // yearsago://photo?id=…&y=3&date=2026-12-28, from the widget.
            let day = query(url, "date").flatMap(Date.fromDayKey) ?? Self.today
            let id = query(url, "id")
            let yearsAgo = query(url, "y").flatMap(Int.init)
            afterLoading(day) { [weak self] in self?.openPhoto(id: id, yearsAgo: yearsAgo) }
        case "slideshow":
            sheet = .slideshow(startYearsAgo: parts.first.flatMap(Int.init) ?? 1)
        case "settings":
            path = [.settings]
        case "places":
            sheet = .places
        case "calendar":
            #if DEBUG
            // Screenshots: some days watched in full, some in part.
            if parts.first == "demo" { memoryDays.fillWithExamples(today: Self.today) }
            #endif
            sheet = .calendar
        case "map":
            // yearsago://map/1/3: where photo 3 of last year was taken.
            let yearsAgo = parts.first.flatMap(Int.init) ?? 1
            let index = parts.dropFirst().first.flatMap(Int.init) ?? 0
            if let items = memories?.group(yearsAgo: yearsAgo)?.items, items.indices.contains(index) {
                Task { await places.lookUp(items[index]) }
                sheet = .photoMap(items[index])
            }
        case "walkthrough":
            sheet = .walkthrough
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
