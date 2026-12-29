import AppIntents
import SwiftUI
import WidgetKit

/// What tapping a widget with a single tap opens (the small widget, and on
/// the Lock Screen); the bigger ones have the photo and its label.
enum WidgetTapAction: String, AppEnum {
    case startScreen, photo

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Small widget opens"
    static let caseDisplayRepresentations: [WidgetTapAction: DisplayRepresentation] = [
        .startScreen: "Start screen",
        .photo: "Photo",
    ]
}

/// What the label on a photo says.
enum WidgetPhotoLabel: String, AppEnum {
    case yearsAgo, year, none

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Label"
    static let caseDisplayRepresentations: [WidgetPhotoLabel: DisplayRepresentation] = [
        .yearsAgo: "Years ago",
        .year: "Year",
        .none: "None",
    ]
}

/// The widget's colours: the app's, or one of its styles.
enum WidgetStyle: String, AppEnum {
    case app, popsicle, sunset, midnight, outlines

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [WidgetStyle: DisplayRepresentation] = [
        .app: "Same as the app",
        .popsicle: "Popsicle",
        .sunset: "Sunset",
        .midnight: "Midnight",
        .outlines: "Bold outlines",
    ]

    var theme: ThemeKind { ThemeKind(rawValue: rawValue) ?? ThemeKind.stored }
}

/// The widget's settings (long press, Edit Widget).
struct WidgetSettingsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "On this day"
    static let description = IntentDescription("Photos from this day in earlier years.")

    @Parameter(title: "Small widget opens", default: .startScreen)
    var tapAction: WidgetTapAction?

    @Parameter(title: "Label", default: .yearsAgo)
    var photoLabel: WidgetPhotoLabel

    @Parameter(title: "Place", default: false)
    var showPlace: Bool

    @Parameter(title: "Style", default: .app)
    var style: WidgetStyle?
}

@main
struct YearsagoWidgets: WidgetBundle {
    var body: some Widget {
        YearsagoWidget()
    }
}

struct YearsagoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Yearsago", intent: WidgetSettingsIntent.self, provider: Provider()) { entry in
            WidgetView(entry: entry)
        }
        .configurationDisplayName("On this day")
        .description("Photos from this day in earlier years.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let day: WidgetDay?
    /// True when the app hasn't prepared this day (it hasn't run for a while).
    let stale: Bool
    /// Which of the day's photos to show; changes every 15 minutes.
    var photoIndex = 0
    /// The next day with memories, for days without.
    var next: WidgetDay?
    /// High on days with memories, so a Smart Stack turns to this widget.
    var relevance: TimelineEntryRelevance?
    /// The label on a photo: "1 year ago", "2025" or none.
    var photoLabel: WidgetPhotoLabel = .yearsAgo
    /// Where the photo was taken, under its label.
    var showPlace = false
    /// The colours to draw with.
    var theme: ThemeKind = ThemeKind.stored
    /// The small widget opens the photo rather than the start screen.
    var opensPhoto = false
}

struct Provider: AppIntentTimelineProvider {
    /// How long each photo stays before the next one: short, so a glance
    /// at the phone usually shows another photo (iOS shows these planned
    /// entries without waking the app; widgets can't react to unlocking).
    static let rotation: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, day: WidgetDay(date: .now, count: 12, yearsAgo: [1, 3, 7]), stale: false)
    }

    func snapshot(for configuration: WidgetSettingsIntent, in context: Context) async -> Entry {
        let snapshot = SharedStore.load()
        var entry = snapshot.flatMap { self.entry(at: .now, snapshot: $0, until: .now.addingTimeInterval(Self.rotation)) }
            ?? placeholder(in: context)
        entry.photoLabel = configuration.photoLabel
        entry.showPlace = configuration.showPlace
        entry.theme = (configuration.style ?? .app).theme
        entry.opensPhoto = configuration.tapAction == .photo
        return entry
    }

    /// An entry every 15 minutes for the next day; the app refreshes the
    /// data at least once a day.
    func timeline(for configuration: WidgetSettingsIntent, in context: Context) async -> Timeline<Entry> {
        let theme = (configuration.style ?? .app).theme
        let now = Date.now
        var times: [Date] = [now]
        // The next quarter of an hour.
        var t = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / Self.rotation).rounded(.down) * Self.rotation + Self.rotation)
        let end = now.addingTimeInterval(24 * 3600)
        while t < end {
            times.append(t)
            t = t.addingTimeInterval(Self.rotation)
        }
        let snapshot = SharedStore.load()
        let entries = times.enumerated().map { i, time in
            let until = i + 1 < times.count ? times[i + 1] : time.addingTimeInterval(Self.rotation)
            var entry = snapshot.flatMap { entry(at: time, snapshot: $0, until: until) }
                ?? Entry(date: time, day: nil, stale: true)
            entry.photoLabel = configuration.photoLabel
            entry.showPlace = configuration.showPlace
            entry.theme = theme
            entry.opensPhoto = configuration.tapAction == .photo
            return entry
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entry(at time: Date, snapshot: WidgetSnapshot, until: Date) -> Entry? {
        guard let day = snapshot.day(for: time) else { return nil }
        let start = Calendar.current.startOfDay(for: time)
        let photoCount = max(day.photos?.count ?? 0, 1)
        let index = Int(time.timeIntervalSince(start) / Self.rotation) % photoCount
        let score: Float = day.count > 0 ? 0.3 + 0.7 * Float(min(day.count, 30)) / 30
            : (day.isWeek == true ? 0.1 : 0)
        return Entry(date: time, day: day, stale: false, photoIndex: index,
                     next: day.count > 0 ? nil : snapshot.nextDay(after: time),
                     relevance: TimelineEntryRelevance(score: score, duration: until.timeIntervalSince(time)))
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        // Each widget can have its own style; the views read the palette.
        Palette.theme = .of(entry.theme)
        return content.widgetURL(tapURL)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        case .systemLarge: large
        default: small
        }
    }

    private var day: WidgetDay? { entry.day }
    private var count: Int { day?.count ?? 0 }
    private var isWeek: Bool { day?.isWeek == true }
    private var dayDate: Date { day?.date ?? entry.date }
    private var thisYear: Int { Calendar.current.component(.year, from: dayDate) }

    /// The day's photos, starting at the one for this hour.
    private var photos: [WidgetPhoto] {
        guard let all = day?.photos, !all.isEmpty else { return [] }
        let start = entry.photoIndex % all.count
        return Array(all[start...] + all[..<start])
    }

    private var photo: WidgetPhoto? { photos.first }

    /// Years with memories, newest first; for a week, the years of its photos.
    private var yearsAgo: [Int] {
        if count > 0 { return day?.yearsAgo ?? [] }
        return Array(Set((day?.photos ?? []).map(\.yearsAgo))).sorted()
    }

    private static let startScreen = URL(string: "yearsago://today")!

    /// The whole widget's tap: what the settings say for the small widget
    /// (the bigger ones send their photo to the start screen and their
    /// label to the photo).
    private var tapURL: URL? {
        let single = family == .systemSmall || family == .accessoryCircular
            || family == .accessoryRectangular || family == .accessoryInline
        if single, entry.opensPhoto, let photo { return WidgetLink.photo(photo, day: dayDate) }
        return Self.startScreen
    }

    private var countText: String {
        count == 1 ? String(localized: "1 memory") : String(localized: "\(count) memories")
    }

    /// What to say on a day without memories.
    private var emptyText: String {
        if entry.stale { return String(localized: "Open YearsAgo to catch up") }
        if isWeek { return String(localized: "This week in earlier years") }
        return String(localized: "Nothing from this day")
    }

    /// "Next: Sat 3 Jan, 12 memories".
    private var nextText: String? {
        guard let next = entry.next else { return nil }
        let when = next.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let memories = next.count == 1 ? String(localized: "1 memory") : String(localized: "\(next.count) memories")
        return String(localized: "Next: \(when), \(memories)")
    }

    private func image(_ photo: WidgetPhoto?) -> UIImage? {
        photo.flatMap { SharedStore.fileURL($0.file) }.flatMap { UIImage(contentsOfFile: $0.path()) }
    }

    // MARK: Lock Screen

    private var inline: some View {
        Label(count > 0 ? countText : String(localized: "No memories today"), systemImage: "photo.stack")
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -2) {
                Image(systemName: "photo.stack").font(.system(size: 12, weight: .bold))
                Text("\(count)").font(.system(size: 20, weight: .black, design: .rounded))
            }
        }
        .containerBackground(for: .widget) {}
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("On this day", systemImage: "photo.stack")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
            if count > 0 {
                Text(countText).font(.system(size: 15, weight: .bold, design: .rounded))
                Text(yearsAgo.prefix(5).map { String(thisYear - $0) }.joined(separator: ", "))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .lineLimit(1)
            } else {
                Text(entry.stale ? String(localized: "Open YearsAgo") : String(localized: "Nothing today"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                if let nextText {
                    Text(nextText).font(.system(size: 12, weight: .medium, design: .rounded)).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {}
    }

    // MARK: Home Screen

    private var small: some View {
        ZStack(alignment: .bottom) {
            if let photo {
                VStack(spacing: 4) {
                    label(photo.yearsAgo)
                    place(photo)
                    if count == 0 {
                        Text("This week")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.5), radius: 3)
                    }
                }
                .padding(12)
            } else {
                emptyFace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .containerBackground(for: .widget) { photoBackground(photo) }
    }

    private var medium: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear
                if let photo {
                    VStack(spacing: 4) {
                        yearLink(photo) { label(photo.yearsAgo) }
                        place(photo)
                    }
                    .padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { photoBackground(photo) }
            .clipped()
            VStack(alignment: .leading, spacing: 6) {
                Text(dayDate.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.system(size: 26, weight: .black, design: .rounded))
                if count == 0 {
                    Text(emptyText)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                }
                if !yearsAgo.isEmpty {
                    yearChips(limit: 6).padding(.top, 2)
                } else if let nextText {
                    Text(nextText)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(for: .widget) { Palette.paper }
    }

    /// The date and count on top, a photo from each of up to four years below.
    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayDate.formatted(.dateTime.day().month(.wide)))
                    .font(.system(size: 24, weight: .black, design: .rounded))
                Spacer()
                if count == 0 {
                    Text(emptyText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Palette.ink)
            let tiles = Array(photos.prefix(4))
            if tiles.isEmpty {
                emptyFace
            } else {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        tile(tiles[0])
                        if tiles.count > 1 { tile(tiles[1]) }
                    }
                    if tiles.count > 2 {
                        GridRow {
                            tile(tiles[2])
                            if tiles.count > 3 { tile(tiles[3]) } else { yearChips(limit: 6).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        }
                    }
                }
            }
        }
        .padding(14)
        .containerBackground(for: .widget) { Palette.paper }
    }

    /// The photo opens the start screen; its label opens the photo itself.
    private func tile(_ photo: WidgetPhoto) -> some View {
        ZStack(alignment: .bottom) {
            Link(destination: Self.startScreen) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { photoBackground(photo) }
            }
            VStack(spacing: 3) {
                yearLink(photo) { label(photo.yearsAgo) }
                place(photo)
            }
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 12, style: .continuous))
    }

    /// The label opens the photo itself (medium and large widgets; the small
    /// one has a single tap, to the start screen).
    private func yearLink(_ photo: WidgetPhoto, @ViewBuilder _ content: () -> some View) -> some View {
        Link(destination: WidgetLink.photo(photo, day: dayDate)) { content() }
    }

    /// "📍 Haarlem" under the label, if chosen and known.
    @ViewBuilder
    private func place(_ photo: WidgetPhoto) -> some View {
        if entry.showPlace, let place = photo.place {
            Label(place, systemImage: "mappin")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.6), radius: 3)
        }
    }

    @ViewBuilder
    private func photoBackground(_ photo: WidgetPhoto?) -> some View {
        if let image = image(photo) {
            Image(uiImage: image).resizable().scaledToFill()
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom))
        } else {
            Palette.paper
        }
    }

    private var emptyFace: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image("Mascot").resizable().scaledToFit().frame(height: 54)
            Spacer()
            Text(emptyText)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
            if let nextText {
                Text(nextText)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The years with memories ("2025", "2023"), each opening its year.
    private func yearChips(limit: Int) -> some View {
        let shown = yearsAgo.count > limit ? Array(yearsAgo.prefix(limit - 1)) : yearsAgo
        let more = yearsAgo.count - shown.count
        return Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(Array(stride(from: 0, to: shown.count + (more > 0 ? 1 : 0), by: 3)), id: \.self) { row in
                GridRow {
                    ForEach(row..<min(row + 3, shown.count + (more > 0 ? 1 : 0)), id: \.self) { i in
                        if i < shown.count {
                            Link(destination: Self.startScreen) {
                                yearSticker(shown[i], size: 11)
                            }
                        } else {
                            Text(verbatim: "+\(more)")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
        }
    }

    /// The label on a photo, as chosen in the widget's settings.
    @ViewBuilder
    private func label(_ yearsAgo: Int) -> some View {
        switch entry.photoLabel {
        case .yearsAgo: sticker(yearsAgo)
        case .year: yearSticker(yearsAgo)
        case .none: EmptyView()
        }
    }

    /// "2025" in that year's colour.
    private func yearSticker(_ yearsAgo: Int, size: CGFloat = 12) -> some View {
        Text(verbatim: String(thisYear - yearsAgo))
            .font(.system(size: size, weight: .black, design: .rounded))
            .foregroundStyle(Palette.onYear)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Palette.fill(yearsAgo: yearsAgo), in: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 7, style: .continuous))
    }

    /// "1 year ago" in that year's colour.
    private func sticker(_ yearsAgo: Int) -> some View {
        Text(yearsAgoText(yearsAgo))
            .font(.system(size: 12, weight: .black, design: .rounded))
            .foregroundStyle(Palette.onYear)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Palette.fill(yearsAgo: yearsAgo), in: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 8, style: .continuous))
    }
}
