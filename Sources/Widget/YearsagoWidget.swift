import SwiftUI
import WidgetKit

@main
struct YearsagoWidgets: WidgetBundle {
    var body: some Widget {
        YearsagoWidget()
    }
}

struct YearsagoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Yearsago", provider: Provider()) { entry in
            WidgetView(entry: entry)
                .widgetURL(URL(string: "yearsago://today"))
        }
        .configurationDisplayName("On this day")
        .description("A photo from this day in an earlier year.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let day: WidgetDay?
    /// True when the app hasn't prepared this day (it hasn't run for a week).
    let stale: Bool
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, day: WidgetDay(date: .now, count: 12, yearsAgo: [1, 3, 7]), stale: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(entry(for: .now) ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Palette.theme = .of(ThemeKind.stored)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var entries: [Entry] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            entries.append(entry(for: day) ?? Entry(date: day, day: nil, stale: true))
        }
        entries[0] = Entry(date: .now, day: entries[0].day, stale: entries[0].stale)
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(for date: Date) -> Entry? {
        guard let snapshot = SharedStore.load(), let day = snapshot.day(for: date) else { return nil }
        return Entry(date: Calendar.current.startOfDay(for: date), day: day, stale: false)
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var count: Int { entry.day?.count ?? 0 }
    private var years: [Int] { entry.day?.yearsAgo ?? [] }

    private var countText: String {
        count == 1 ? String(localized: "1 memory") : String(localized: "\(count) memories")
    }

    private var image: UIImage? {
        entry.day?.thumbnail.flatMap(SharedStore.fileURL).flatMap { UIImage(contentsOfFile: $0.path()) }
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
                Text(years.prefix(4).map { yearsAgoText($0) }.joined(separator: ", "))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .lineLimit(1)
            } else {
                Text(entry.stale ? String(localized: "Open YearsAgo") : String(localized: "Nothing today"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {}
    }

    // MARK: Home Screen

    private var small: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Color.clear
            } else {
                emptyFace
            }
            if count > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    if let yearsAgo = entry.day?.thumbnailYearsAgo {
                        sticker(yearsAgo)
                    }
                    Text(countText)
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 3)
                }
                .padding(12)
            }
        }
        .containerBackground(for: .widget) { background }
    }

    private var medium: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                if let yearsAgo = entry.day?.thumbnailYearsAgo { sticker(yearsAgo).padding(10) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background }
            .clipped()
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.date.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.system(size: 26, weight: .black, design: .rounded))
                Text(count > 0 ? countText : (entry.stale ? String(localized: "Open YearsAgo to catch up") : String(localized: "Nothing today")))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.muted)
                HStack(spacing: 5) {
                    ForEach(years.prefix(5), id: \.self) { yearsAgo in
                        Text("\(yearsAgo)")
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(Palette.onYear)
                            .frame(width: 24, height: 24)
                            .background(Palette.fill(yearsAgo: yearsAgo), in: Circle())
                    }
                }
                .padding(.top, 2)
            }
            .foregroundStyle(Palette.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(for: .widget) { Palette.paper }
    }

    @ViewBuilder
    private var background: some View {
        if let image {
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
            Text(entry.stale ? String(localized: "Open YearsAgo to catch up") : String(localized: "Nothing from this day"))
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func sticker(_ yearsAgo: Int) -> some View {
        Text(yearsAgoText(yearsAgo))
            .font(.system(size: 12, weight: .black, design: .rounded))
            .foregroundStyle(Palette.onYear)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Palette.fill(yearsAgo: yearsAgo), in: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 8, style: .continuous))
    }
}
