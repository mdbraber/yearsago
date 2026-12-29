import Photos
import SwiftUI

/// Pick another day to look back from, a month at a time, over the past
/// twelve months: later days have no photos yet, so tomorrow is reached by
/// going back a year. Days you've opened this year are filled in, days with
/// memories you haven't opened yet have a ring, and days without memories
/// or still to come are faded.
struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(Settings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    /// The first day of the month shown.
    @State private var month = Date.now

    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: AppModel.today) }
    /// The earliest day to pick: tomorrow, a year ago.
    private var earliest: Date {
        calendar.date(byAdding: DateComponents(year: -1, day: 1), to: today) ?? today
    }
    private var firstMonth: Date { startOfMonth(earliest) }
    private var lastMonth: Date { startOfMonth(today) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                header
                grid
                legend
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                withAnimation(.snappy) { step(value.translation.width < 0 ? 1 : -1) }
            })
            .navigationTitle("Look back from")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.paper)
        .foregroundStyle(Palette.ink)
        .onAppear { month = min(max(startOfMonth(model.date), firstMonth), lastMonth) }
        .task { await model.memoryDays.scan(settings: settings) }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            arrow("chevron.left", label: "Previous month", enabled: month > firstMonth) { step(-1) }
            Spacer()
            VStack(spacing: 2) {
                Text(monthTitle)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                if let progress {
                    Text("\(progress.opened) of \(progress.total) days opened")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .contentTransition(.numericText())
                }
            }
            Spacer()
            arrow("chevron.right", label: "Next month", enabled: month < lastMonth) { step(1) }
        }
    }

    /// "December"; with the year when it's last year's.
    private var monthTitle: String {
        let sameYear = calendar.component(.year, from: month) == calendar.component(.year, from: today)
        return sameYear ? month.formatted(.dateTime.month(.wide)).capitalized
            : month.formatted(.dateTime.month(.wide).year()).capitalized
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, enabled: Bool,
                       action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Palette.ink)
        .opacity(enabled ? 1 : 0.25)
        .disabled(!enabled)
        .accessibilityLabel(Text(label))
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
            ForEach(days, id: \.self) { date in
                DayCell(date: date, look: look(date), isToday: date == today,
                        isShown: calendar.isDate(date, inSameDayAs: model.date)) {
                    model.show(date: date)
                    dismiss()
                }
            }
        }
        .id(month)
        .transition(.opacity)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Circle().fill(DayCell.color).frame(width: 12, height: 12)
                Text("Opened")
            }
            HStack(spacing: 6) {
                Circle().strokeBorder(DayCell.color, lineWidth: 2).frame(width: 12, height: 12)
                Text("Not opened yet")
            }
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(Palette.muted)
        .accessibilityElement(children: .combine)
    }

    // MARK: Days

    private func startOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private var days: [Date] {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month) }
    }

    private func isPickable(_ date: Date) -> Bool { date >= earliest && date <= today }

    private func look(_ date: Date) -> DayCell.Look {
        guard isPickable(date) else { return .unavailable }
        let c = calendar.dateComponents([.month, .day], from: date)
        let (m, d) = (c.month ?? 1, c.day ?? 1)
        if model.memoryDays.isOpened(month: m, day: d) { return .opened }
        switch model.memoryDays.hasMemories(month: m, day: d) {
        case true?: return .notOpened
        case false?: return .empty
        case nil: return .unknown
        }
    }

    private var progress: (opened: Int, total: Int)? {
        guard model.memoryDays.withMemories != nil else { return nil }
        let looks = days.map(look)
        let counted = looks.filter { $0 == .opened || $0 == .notOpened }
        return (counted.filter { $0 == .opened }.count, counted.count)
    }

    private func step(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: month),
              next >= firstMonth, next <= lastMonth else { return }
        month = next
    }
}

/// One day in the calendar.
private struct DayCell: View {
    enum Look { case opened, notOpened, empty, unknown, unavailable }

    /// The marks' colour: last year's colour, which shows in every look,
    /// light or dark.
    static var color: Color { Palette.color(yearsAgo: 1) }

    let date: Date
    let look: Look
    let isToday: Bool
    let isShown: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: 17, weight: isToday ? .black : .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(textColor)
                .frame(width: 40, height: 40)
                .background {
                    switch look {
                    case .opened: Circle().fill(Self.color)
                    case .notOpened: Circle().strokeBorder(Self.color, lineWidth: 2)
                    case .empty, .unknown, .unavailable: EmptyView()
                    }
                }
                // The day being looked back from: a ring around it.
                .padding(3)
                .overlay { if isShown { Circle().strokeBorder(Palette.ink, lineWidth: 2) } }
                .overlay(alignment: .bottom) {
                    if isToday {
                        Circle().fill(Palette.ink).frame(width: 5, height: 5).offset(y: 3)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(look == .unavailable)
        .accessibilityLabel(Text(accessibilityText))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private var textColor: Color {
        switch look {
        case .opened: Palette.onYear
        case .notOpened, .unknown: Palette.ink
        case .empty: Palette.muted
        case .unavailable: Palette.muted.opacity(0.35)
        }
    }

    private var accessibilityText: String {
        let name = date.formatted(.dateTime.day().month(.wide))
        switch look {
        case .opened: return String(localized: "\(name), opened")
        case .notOpened: return String(localized: "\(name), not opened yet")
        case .empty: return String(localized: "\(name), no memories")
        case .unknown, .unavailable: return name
        }
    }
}

/// Hide every photo in one of the albums this photo is in.
struct HideAlbumSheet: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var albums: [PHAssetCollection] = []

    var body: some View {
        NavigationStack {
            List {
                if albums.isEmpty {
                    Text("This photo isn't in any of your albums.")
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(albums, id: \.localIdentifier) { album in
                            Button {
                                model.hideAlbum(album)
                                dismiss()
                            } label: {
                                Label(album.localizedTitle ?? String(localized: "Untitled album"), systemImage: "rectangle.stack")
                            }
                        }
                    } footer: {
                        Text("Photos in the album you pick won't show up in YearsAgo. You can show them again in Settings.")
                    }
                }
            }
            .navigationTitle("Hide an album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .onAppear { albums = model.library.albums(containing: item.asset) }
    }
}
