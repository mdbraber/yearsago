import Photos
import SwiftUI

/// One page in the sideways pager: a photo from last year, or an older year.
enum PagerPage: Identifiable, Hashable {
    /// One photo or video from last year, with its place in that year.
    case photo(MemoryItem, group: YearGroup, index: Int)
    /// An older year, shown as a grid.
    case year(YearGroup)

    var id: String {
        switch self {
        case .photo(let item, _, _): "photo-" + item.id
        case .year(let group): "year-\(group.yearsAgo)"
        }
    }

    var group: YearGroup {
        switch self {
        case .photo(_, let group, _), .year(let group): group
        }
    }
}

/// Swipe left and right: last year's photos one at a time, then a page per
/// older year.
struct YearsPagerView: View {
    let startYearsAgo: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The page on screen.
    @State private var selection: String
    /// The page to open on, worked out once.
    private let startID: String

    init(startYearsAgo: Int, startIndex: Int? = nil, memories: DayMemories?) {
        self.startYearsAgo = startYearsAgo
        let pages = Self.pages(for: memories)
        let id = "year-\(startYearsAgo)"
        startID = pages.contains { $0.id == id } ? id : (pages.first?.id ?? id)
        _selection = State(initialValue: startID)
        // Last year opens one photo at a time (its grid is a swipe up away),
        // as does an older year with a photo given.
        let startIndex = startIndex ?? (startYearsAgo == 1 ? 0 : nil)
        if let startIndex, let group = memories?.group(yearsAgo: startYearsAgo),
           group.items.indices.contains(startIndex) {
            _feedYear = State(initialValue: startYearsAgo)
            _feedItemID = State(initialValue: group.items[startIndex].id)
        }
    }

    static func pages(for memories: DayMemories?) -> [PagerPage] {
        guard let memories else { return [] }
        // Every year as a grid; its photos open one at a time over it.
        return memories.years.map { PagerPage.year($0) }
    }

    /// The older year whose photos are open one at a time, if any.
    @State private var feedYear: Int?
    /// The photo shown in that one-at-a-time view.
    @State private var feedItemID: String?
    /// The list of years, from tapping the year label, is open.
    @State private var choosingYear = false
    /// Per year: its grid is scrolled to the top (or doesn't scroll), so
    /// swiping down goes back to the start screen rather than scrolls.
    @State private var gridAtTop: [Int: Bool] = [:]

    var body: some View {
        let pages = Self.pages(for: model.memories)
        let years = model.memories?.years ?? []
        ZStack(alignment: .top) {
            // The system page view: it always lands on a whole page, also on
            // slower iPhones, and opens straight on the page to start with.
            Pager(ids: pages.map(\.id), selection: $selection, onSwipeBeforeFirst: { dismiss() },
                  // Swiping down on a grid goes back to the start screen, once
                  // a long grid is scrolled to the top.
                  onSwipeDown: {
                      if let page = pages.first(where: { $0.id == selection }),
                         gridAtTop[page.group.yearsAgo] ?? true { dismiss() }
                  }) { id, offset in
                if let page = pages.first(where: { $0.id == id }) {
                    switch page {
                    case .photo(let item, _, _):
                        MediaPage(item: item, isActive: selection == page.id, onTap: { zone in
                            switch zone {
                            case .middle: dismiss()
                            // Tapping swaps the photo at once; swiping slides.
                            case .forward:
                                if let index = pages.firstIndex(of: page), pages.indices.contains(index + 1) {
                                    swap { selection = pages[index + 1].id }
                                }
                            case .back:
                                if let index = pages.firstIndex(of: page), index > 0 {
                                    swap { selection = pages[index - 1].id }
                                } else {
                                    dismiss()
                                }
                            }
                        }) {
                            advance(from: page, in: pages)
                        }
                    case .year(let group):
                        YearPage(group: group, isVisible: selection == page.id,
                                 showingFeed: feedBinding(for: group), currentID: $feedItemID,
                                 atTop: { gridAtTop[group.yearsAgo] = $0 })
                    }
                }
            }
            .ignoresSafeArea()

            // Last year's photo buttons stay put while the photos slide.
            if case .photo(let item, let group, let index)? = pages.first(where: { $0.id == selection }) {
                MediaControls(item: item, position: index + 1, total: group.items.count)
                    .ignoresSafeArea()
            }

            // Photos one at a time, on through all the years.
            if feedYear != nil {
                YearPhotoPager(years: years, currentID: $feedItemID, leave: { dismiss() }) {
                    withAnimation(.snappy) { feedYear = nil }
                }
                .transition(.opacity)
            }

            // The bar stays put while the pages move underneath.
            if let page = pages.first(where: { $0.id == selection }) {
                header(for: page, years: years)
                    .animation(.easeOut(duration: 0.2), value: selection)
                    .animation(.easeOut(duration: 0.2), value: feedYear)
            }

            if choosingYear {
                YearChooser(years: years,
                            current: pages.first(where: { $0.id == selection })?.group.yearsAgo,
                            choose: { go(to: $0) },
                            startScreen: { choosingYear = false; dismiss() },
                            close: { withAnimation(.snappy(duration: 0.25)) { choosingYear = false } })
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .background(Color.black)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: feedItemID) { _, id in
            // Swiping on into another year: keep the pager underneath (and so
            // the header) on that year, so closing shows its grid.
            guard feedYear != nil, let id,
                  let group = years.first(where: { group in group.items.contains { $0.id == id } }) else { return }
            feedYear = group.yearsAgo
            let pageID = "year-\(group.yearsAgo)"
            if pageID != selection {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { selection = pageID }
            }
        }
        .onChange(of: selection) {
            // Leaving an older year closes its one-at-a-time view.
            if let feedYear, pages.first(where: { $0.id == selection })?.group.yearsAgo != feedYear {
                self.feedYear = nil
            }
        }
        .onAppear { model.pendingItemIndex = nil }
        .onChange(of: pages.map(\.id)) { _, now in
            if now.isEmpty {
                dismiss()
            } else if !now.contains(selection) {
                selection = now[0]
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func feedBinding(for group: YearGroup) -> Binding<Bool> {
        Binding { feedYear == group.yearsAgo } set: { feedYear = $0 ? group.yearsAgo : nil }
    }

    /// The fixed bar for the page on screen.
    @ViewBuilder
    private func header(for page: PagerPage, years: [YearGroup]) -> some View {
        let group = page.group
        let yearIndex = years.firstIndex { $0.yearsAgo == group.yearsAgo } ?? 0
        switch page {
        case .photo(let item, _, let index):
            YearHeader(group: group,
                       yearIndex: yearIndex, yearCount: years.count, onPhoto: true,
                       progress: Double(index + 1) / Double(max(group.items.count, 1)),
                       position: String(localized: "\(index + 1) of \(group.items.count)"),
                       chooseYear: { withAnimation(.snappy(duration: 0.25)) { choosingYear = true } },
                       back: { dismiss() }) {
                YearMenu(group: group, item: item)
            }
        case .year:
            let inFeed = feedYear == group.yearsAgo
            let item = inFeed ? group.items.first { $0.id == feedItemID } ?? group.items.first : nil
            let index = item.flatMap { item in group.items.firstIndex { $0.id == item.id } }
            YearHeader(group: group,
                       yearIndex: yearIndex, yearCount: years.count, onPhoto: inFeed,
                       progress: index.map { Double($0 + 1) / Double(max(group.items.count, 1)) },
                       position: index.map { String(localized: "\($0 + 1) of \(group.items.count)") },
                       chooseYear: { withAnimation(.snappy(duration: 0.25)) { choosingYear = true } },
                       back: {
                           if inFeed { withAnimation(.snappy) { feedYear = nil } } else { dismiss() }
                       }) {
                YearMenu(group: group, item: item)
            }
        }
    }

    static func timeText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide)) + " " + date.formatted(.dateTime.hour().minute())
    }

    /// From the list of years: that year's first page.
    private func go(to group: YearGroup) {
        // One step without animation: a fade-out running while the pages
        // change could leave the list behind, invisible, catching taps.
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            choosingYear = false
            selection = "year-\(group.yearsAgo)"
            // Last year opens on its first photo, older years on their grid.
            if group.yearsAgo == 1, let first = group.items.first {
                feedItemID = first.id
                feedYear = 1
            } else {
                feedYear = nil
            }
        }
    }

    /// After a video ends, move on to the next page.
    private func advance(from page: PagerPage, in pages: [PagerPage]) {
        guard let index = pages.firstIndex(of: page), pages.indices.contains(index + 1) else { return }
        withAnimation(.smooth) { selection = pages[index + 1].id }
    }
}

/// All the years as their coloured labels, and the start screen, over the
/// dimmed page: a wheel, with the label in the middle largest. Tapping one
/// goes there; tapping beside them closes the list.
struct YearChooser: View {
    let years: [YearGroup]
    let current: Int?
    let choose: (YearGroup) -> Void
    let startScreen: () -> Void
    let close: () -> Void

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 18) {
                        Button(action: startScreen) {
                            Label("Start screen", systemImage: "house.fill")
                                .font(.system(size: 17, weight: .heavy, design: .rounded))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 220, height: 52)
                                .themedBox(AnyShapeStyle(Palette.card), cornerRadius: 18)
                        }
                        .buttonStyle(.plain)
                        .modifier(WheelItem())
                        .id(0)
                        ForEach(years) { group in
                            Button { choose(group) } label: {
                                YearSticker(yearsAgo: group.yearsAgo, year: group.year,
                                            subtitle: MosaicView.countsText(group))
                                    .overlay {
                                        if group.yearsAgo == current {
                                            // Square in the outlined look, as the labels are.
                                            RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 22, style: .continuous)
                                                .strokeBorder(.white, lineWidth: 3)
                                                .padding(-5)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .modifier(WheelItem())
                            .id(group.yearsAgo)
                            .accessibilityAddTraits(group.yearsAgo == current ? .isSelected : [])
                        }
                    }
                    .scrollTargetLayout()
                    // Room above and below, so the first and last labels can
                    // reach the middle; taps there close the list.
                    .padding(.vertical, max(geo.size.height / 2 - 30, 0))
                    .frame(maxWidth: .infinity)
                    .background {
                        Button(action: close) { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityHidden(true)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
            }
        }
        // Light, so the page stays visible behind the labels.
        .background(Color.black.opacity(0.3).ignoresSafeArea())
        // VoiceOver's two-finger scrub closes the list.
        .accessibilityAction(.escape, close)
    }
}

/// A label in the wheel: full size in the middle, smaller and fainter
/// towards the top and bottom.
private struct WheelItem: ViewModifier {
    func body(content: Content) -> some View {
        content.visualEffect { content, proxy in
            let frame = proxy.frame(in: .scrollView)
            let height = proxy.bounds(of: .scrollView)?.height ?? 800
            let distance = min(abs(frame.midY - height / 2) / (height / 2), 1)
            return content
                .scaleEffect(1.15 - 0.4 * distance)
                .opacity(1 - 0.55 * distance)
        }
    }
}

/// The top of a year's page: back, the coloured year label, more options,
/// and the dots showing which year this is.
struct YearHeader<MenuContent: View>: View {
    let group: YearGroup
    let yearIndex: Int
    let yearCount: Int
    let onPhoto: Bool
    /// How far through last year's photos (0...1), shown in the year label.
    var progress: Double?
    /// "3 of 8" for VoiceOver; the year label's bar shows it on screen.
    var position: String?
    /// Tapping the year label: the list of all years.
    var chooseYear: (() -> Void)?
    let back: () -> Void
    @ViewBuilder let menu: () -> MenuContent
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                RoundButton(systemImage: "chevron.left", onPhoto: onPhoto, action: back)
                    .accessibilityLabel("Back")
                Spacer()
                Button { chooseYear?() } label: {
                    YearSticker(yearsAgo: group.yearsAgo, year: group.year, progress: progress,
                                day: Calendar.current.date(byAdding: .year, value: -group.yearsAgo, to: model.date))
                }
                .buttonStyle(.plain)
                .accessibilityValue(position ?? "")
                .accessibilityHint("Choose a year")
                Spacer()
                Menu(content: menu) { RoundIcon(systemImage: "ellipsis", onPhoto: onPhoto) }
                    .accessibilityLabel("More")
            }
            YearDots(count: yearCount, current: yearIndex, onPhoto: onPhoto)
        }
        .padding(.horizontal, 14)
        .padding(.top, 60)
    }
}

/// Opening a photo in Photos. iOS has no way for apps to open one specific
/// photo there, but Shortcuts' "Open Photo" action can: with the setting on,
/// the user's "Open in Photos" shortcut gets the day and the photo's place
/// among that day's photos ("2025-12-28|3|5": 3rd of 5), finds that day's
/// photos, takes that one and opens it. (Find Photos compares dates by day,
/// not by time.) Without it, Photos opens where it was.
enum PhotosLink {
    static let shortcutName = "Open in Photos"
    /// The shortcut, shared from iCloud: opens in Shortcuts with "Add Shortcut".
    static let shortcutLink = URL(string: "https://www.icloud.com/shortcuts/dba9eb36ef5b432d80022d1b1968ec98")!

    static func url(for item: MemoryItem, viaShortcut: Bool) -> URL {
        guard viaShortcut else { return URL(string: "photos-redirect://")! }
        var c = URLComponents()
        c.scheme = "shortcuts"; c.host = "run-shortcut"
        c.queryItems = [URLQueryItem(name: "name", value: shortcutName),
                        URLQueryItem(name: "input", value: "text"),
                        URLQueryItem(name: "text", value: shortcutInput(for: item.asset))]
        return c.url ?? URL(string: "photos-redirect://")!
    }

    /// "2025-12-28|3|5": the day in local time, which of that day's photos
    /// and videos it is (oldest first, counting from 1) and how many there are.
    static func shortcutInput(for asset: PHAsset) -> String {
        let taken = asset.creationDate ?? .now
        let day = Calendar.current.dateInterval(of: .day, for: taken)
            ?? DateInterval(start: Calendar.current.startOfDay(for: taken), duration: 86_400)
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeiTunesSynced]
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@",
                                        day.start as NSDate, day.end as NSDate)
        let sameDay = PHAsset.fetchAssets(with: options)
        var position = 1
        sameDay.enumerateObjects { other, index, stop in
            if other.localIdentifier == asset.localIdentifier { position = index + 1; stop.pointee = true }
        }
        return "\(day.start.dayKey)|\(position)|\(sameDay.count)"
    }
}

/// The "more" menu for a year or one of its photos.
struct YearMenu: View {
    let group: YearGroup
    var item: MemoryItem?
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.sheet = .slideshow(startYearsAgo: group.yearsAgo) } label: {
            Label("Slideshow", systemImage: "play.rectangle.on.rectangle")
        }
        if let item {
            Button {
                UIApplication.shared.open(PhotosLink.url(for: item, viaShortcut: model.settings.openWithShortcut))
            } label: { Label("Open Photos", systemImage: "photo.on.rectangle") }
        }
        if let item {
            Section {
                Button { model.hide(item) } label: {
                    Label(item.kind == .video ? "Hide this video" : "Hide this photo", systemImage: "eye.slash")
                }
                Button { model.sheet = .hideFromAlbum(item) } label: {
                    Label("Hide an album…", systemImage: "rectangle.stack.badge.minus")
                }
            }
        }
        Section {
            Button(role: .destructive) { model.hideDay(of: group) } label: {
                Label("Hide this day", systemImage: "calendar.badge.minus")
            }
        }
    }
}

/// An older year: a grid that fills the screen. Tapping a photo opens the
/// year's photos one at a time (YearPhotoPager). The bar above belongs to
/// the pager.
struct YearPage: View {
    let group: YearGroup
    let isVisible: Bool
    @Binding var showingFeed: Bool
    @Binding var currentID: String?
    var atTop: (Bool) -> Void = { _ in }

    var body: some View {
        MosaicView(group: group, atTop: atTop) { item in
            currentID = item.id
            withAnimation(.snappy) { showingFeed = true }
        }
        .watchedForTheCalendar(group.items, when: isVisible && !showingFeed)
    }
}

/// One year's photos and videos, one at a time, swiping left and right.
struct YearPhotoPager: View {
    /// All years: swiping past a year's last photo goes on to the next year.
    let years: [YearGroup]
    @Binding var currentID: String?
    /// Back to the start screen (swiping or tapping back past the first photo).
    var leave: () -> Void = {}
    /// Back to the grid (tapping the middle of a photo, or swiping down).
    let close: () -> Void
    @State private var selection: String
    private let items: [(item: MemoryItem, group: YearGroup, index: Int)]

    init(years: [YearGroup], currentID: Binding<String?>, leave: @escaping () -> Void = {},
         close: @escaping () -> Void) {
        self.years = years
        self.leave = leave
        self.close = close
        _currentID = currentID
        let items = years.flatMap { group in group.items.enumerated().map { (item: $0.element, group: group, index: $0.offset) } }
        self.items = items
        _selection = State(initialValue: currentID.wrappedValue ?? items.first?.item.id ?? "")
    }

    var body: some View {
        let current = items.firstIndex { $0.item.id == selection } ?? 0
        Pager(ids: items.map(\.item.id), selection: $selection, onSwipeBeforeFirst: leave,
              onSwipeDown: close) { id, offset in
            MediaPage(item: items[offset].item, isActive: selection == id, onTap: { zone in
                switch zone {
                case .middle: close()
                // Tapping swaps the photo at once; swiping slides.
                case .forward where items.indices.contains(offset + 1):
                    swap { selection = items[offset + 1].item.id }
                case .back where offset > 0:
                    swap { selection = items[offset - 1].item.id }
                case .back: leave()
                default: break
                }
            }) {
                if items.indices.contains(offset + 1) {
                    withAnimation(.easeOut(duration: 0.25)) { selection = items[offset + 1].item.id }
                }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if items.indices.contains(current) {
                let entry = items[current]
                MediaControls(item: entry.item, position: entry.index + 1, total: entry.group.items.count)
                    .ignoresSafeArea()
            }
        }
        .onChange(of: selection) { _, new in currentID = new }
        // Full screen, like the main pager, so photos are centred on the
        // whole screen and nothing shows through at the edges.
        .ignoresSafeArea()
        .background(Color.black)
    }
}

/// Which year you're on, as a row of dots.
struct YearDots: View {
    let count: Int
    let current: Int
    var onPhoto = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? (onPhoto ? Color.white : Palette.ink) : (onPhoto ? Color.white.opacity(0.4) : Palette.ink.opacity(0.18)))
                    .frame(width: i == current ? 18 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Older years: a mosaic with a mix of tile sizes.
struct MosaicView: View {
    let group: YearGroup
    /// Whether the grid is scrolled to the top (always, when it doesn't scroll).
    var atTop: (Bool) -> Void = { _ in }
    let open: (MemoryItem) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.pagerIsSwiping) private var pagerIsSwiping

    private let gap: CGFloat = 5

    /// Space above the grid: the year label and the summary line.
    private let topSpace: CGFloat = 150 + 30 + 12
    private let bottomSpace: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 16
            let fillHeight = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom - topSpace - bottomSpace
            let content = VStack(spacing: 12) {
                // "5 photos · 2 videos" on the left, "Amsterdam" on the right.
                HStack(spacing: 12) {
                    Text(counts)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 0)
                    if let places {
                        HStack(spacing: 3) {
                            Image(systemName: "mappin")
                                .font(.system(size: 11, weight: .heavy))
                            Text(places)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        .foregroundStyle(Palette.muted)
                    }
                }
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .frame(height: 30)
                .padding(.horizontal, 6)
                grid(width: width, fillHeight: fillHeight)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, bottomSpace)
            // A grid that fits (nearly always: rows grow to fill the screen)
            // stands still; only a longer one scrolls, in the space below the
            // year bar, never underneath it.
            let fits = fillHeight <= 0 || naturalHeight(width: width) <= fillHeight + 1
            Group {
                if fits {
                    content
                } else {
                    ScrollView { content }
                        .scrollIndicators(.hidden)
                        .clipped()
                        .onScrollGeometryChange(for: Bool.self) { geo in
                            geo.contentOffset.y <= 4
                        } action: { _, top in atTop(top) }
                }
            }
            // A grid starts at the top; one that doesn't scroll stays there.
            .onChange(of: fits, initial: true) { _, _ in atTop(true) }
            .padding(.top, 150)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(Palette.paper.ignoresSafeArea())
    }

    /// The grid's height before rows grow to fill the screen.
    private func naturalHeight(width: CGFloat) -> CGFloat {
        let cell = (width - gap * 2) / 3
        let blocks = Self.layout(count: group.items.count)
        return blocks.map { $0.shape.units * cell }.reduce(0, +) + gap * CGFloat(max(blocks.count - 1, 0))
    }

    /// "5 photos · 2 videos".
    private var counts: String { Self.countsText(group) }

    static func countsText(_ group: YearGroup) -> String {
        let photos = group.photoCount, videos = group.videoCount
        var parts: [String] = []
        if photos > 0 { parts.append(photos == 1 ? String(localized: "1 photo") : String(localized: "\(photos) photos")) }
        if videos > 0 { parts.append(videos == 1 ? String(localized: "1 video") : String(localized: "\(videos) videos")) }
        return parts.joined(separator: " · ")
    }

    /// "Amsterdam" or "Amsterdam and Utrecht", once the places are known.
    private var places: String? {
        guard let places = model.placeSummary?.byYear[group.yearsAgo], !places.isEmpty else { return nil }
        return PlaceSummary.list(places, max: 2)
    }

    /// The rows of the grid. When they're shorter than the screen they all
    /// grow taller in proportion, so the grid reaches the bottom.
    private func grid(width: CGFloat, fillHeight: CGFloat) -> some View {
        let cell = (width - gap * 2) / 3
        let blocks = Self.layout(count: group.items.count)
        let natural = blocks.map { $0.shape.units * cell }
        let gaps = gap * CGFloat(max(blocks.count - 1, 0))
        let total = natural.reduce(0, +)
        let scale = total > 0 && total + gaps < fillHeight ? (fillHeight - gaps) / total : 1
        return VStack(spacing: gap) {
            ForEach(Array(blocks.enumerated()), id: \.element) { index, block in
                row(block, cell: cell, height: natural[index] * scale)
            }
        }
    }

    /// A row of the grid: which items, in which shape.
    struct Block: Hashable {
        enum Shape {
            case bigLeft, bigRight, three, wideLeft, wideRight, two, one

            /// Natural height, in cells (a third of the width).
            var units: CGFloat {
                switch self {
                case .bigLeft, .bigRight: 2
                case .three, .wideLeft, .wideRight: 1
                case .two: 1.25
                case .one: 1.6
                }
            }

            var size: Int {
                switch self {
                case .bigLeft, .bigRight, .three: 3
                case .wideLeft, .wideRight, .two: 2
                case .one: 1
                }
            }
        }
        let shape: Shape
        let start: Int
    }

    static func layout(count: Int) -> [Block] {
        // Small years get a layout made to fill one screen.
        let small: [Int: [Block.Shape]] = [
            1: [.one],
            2: [.one, .one],
            3: [.one, .two],
            4: [.two, .two],
            5: [.bigLeft, .two],
            6: [.bigLeft, .three],
            7: [.bigLeft, .two, .two],
        ]
        let shapes: [Block.Shape]
        if let fixed = small[count] {
            shapes = fixed
        } else {
            let cycle: [Block.Shape] = [.bigLeft, .three, .wideRight, .three, .bigRight, .wideLeft]
            var list: [Block.Shape] = []
            var used = 0, step = 0
            while used < count {
                var shape = cycle[step % cycle.count]
                let left = count - used
                if left < shape.size { shape = left == 2 ? .two : (left == 1 ? .one : .three) }
                list.append(shape)
                used += shape.size
                step += 1
            }
            shapes = list
        }
        var blocks: [Block] = []
        var start = 0
        for shape in shapes {
            blocks.append(Block(shape: shape, start: start))
            start += shape.size
        }
        return blocks
    }

    @ViewBuilder
    private func row(_ block: Block, cell: CGFloat, height: CGFloat) -> some View {
        let s = block.start
        let wide = cell * 2 + gap
        let full = cell * 3 + gap * 2
        let half = (full - gap) / 2
        let stacked = (height - gap) / 2
        switch block.shape {
        case .bigLeft:
            HStack(spacing: gap) {
                tile(s, width: wide, height: height)
                VStack(spacing: gap) { tile(s + 1, width: cell, height: stacked); tile(s + 2, width: cell, height: stacked) }
            }
        case .bigRight:
            HStack(spacing: gap) {
                VStack(spacing: gap) { tile(s, width: cell, height: stacked); tile(s + 1, width: cell, height: stacked) }
                tile(s + 2, width: wide, height: height)
            }
        case .three:
            HStack(spacing: gap) { ForEach(0..<3, id: \.self) { tile(s + $0, width: cell, height: height) } }
        case .wideLeft:
            HStack(spacing: gap) { tile(s, width: wide, height: height); tile(s + 1, width: cell, height: height) }
        case .wideRight:
            HStack(spacing: gap) { tile(s, width: cell, height: height); tile(s + 1, width: wide, height: height) }
        case .two:
            HStack(spacing: gap) { tile(s, width: half, height: height); tile(s + 1, width: half, height: height) }
        case .one:
            tile(s, width: full, height: height)
        }
    }

    @ViewBuilder
    private func tile(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        if group.items.indices.contains(index) {
            let item = group.items[index]
            Button { if !pagerIsSwiping { open(item) } } label: {
                AssetThumbnail(asset: item.asset, size: CGSize(width: width, height: height))
                    .frame(width: width, height: height)
                    .clipped()
                    // The cropped-off part of the photo must not take taps
                    // meant for the tile next to it.
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottomTrailing) {
                        if item.kind == .video {
                            PhotoPill(text: durationText(item.duration), systemImage: "play.fill").padding(6)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if model.isFavourite(item) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color(hex: 0xFF3B6B))
                                .shadow(color: .black.opacity(0.3), radius: 2)
                                .padding(7)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.kind == .video ? "Video, \(durationText(item.duration))" : "Photo")
        } else {
            Color.clear.frame(width: width, height: height)
        }
    }
}


/// Changes the photo on screen without sliding.
func swap(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
}
