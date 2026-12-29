import Photos
import SwiftUI

/// Pick another day to look back from: a month at a time, by day and month
/// only. Days you've opened this year are filled in, days with memories you
/// haven't opened yet have a ring, and days without memories are faded.
struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(Settings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var month = 1

    private var calendar: Calendar { .current }
    private var thisYear: Int { calendar.component(.year, from: AppModel.today) }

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
        .onAppear { month = calendar.component(.month, from: model.date) }
        .task { await model.memoryDays.scan(settings: settings) }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            arrow("chevron.left", label: "Previous month") { step(-1) }
            Spacer()
            VStack(spacing: 2) {
                Text(calendar.standaloneMonthSymbols[month - 1].capitalized)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                if let progress {
                    Text("\(progress.opened) of \(progress.total) days opened")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .contentTransition(.numericText())
                }
            }
            Spacer()
            arrow("chevron.right", label: "Next month") { step(1) }
        }
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Palette.ink)
        .accessibilityLabel(Text(label))
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
            ForEach(1...daysInMonth, id: \.self) { day in
                DayCell(day: day, month: month, look: look(day: day),
                        isToday: isToday(day: day), isShown: isShown(day: day)) {
                    open(day: day)
                }
            }
        }
        .id(month)
        .transition(.opacity)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Circle().fill(Palette.accent).frame(width: 12, height: 12)
                Text("Opened")
            }
            HStack(spacing: 6) {
                Circle().strokeBorder(Palette.accent, lineWidth: 1.5).frame(width: 12, height: 12)
                Text("Not opened yet")
            }
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(Palette.muted)
        .accessibilityElement(children: .combine)
    }

    // MARK: Days

    /// February has a 29th only in a leap year: this year's day is the one
    /// looked back from.
    private var daysInMonth: Int {
        let start = calendar.date(from: DateComponents(year: thisYear, month: month, day: 1)) ?? .now
        return calendar.range(of: .day, in: .month, for: start)?.count ?? 31
    }

    private func look(day: Int) -> DayCell.Look {
        if model.memoryDays.isOpened(month: month, day: day) { return .opened }
        switch model.memoryDays.hasMemories(month: month, day: day) {
        case true?: return .notOpened
        case false?: return .empty
        case nil: return .unknown
        }
    }

    private var progress: (opened: Int, total: Int)? {
        guard model.memoryDays.withMemories != nil else { return nil }
        let days = (1...daysInMonth).filter { model.memoryDays.hasMemories(month: month, day: $0) == true
            || model.memoryDays.isOpened(month: month, day: $0) }
        return (days.filter { model.memoryDays.isOpened(month: month, day: $0) }.count, days.count)
    }

    private func isToday(day: Int) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: AppModel.today)
        return c.month == month && c.day == day
    }

    private func isShown(day: Int) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: model.date)
        return c.month == month && c.day == day
    }

    private func step(_ delta: Int) {
        month = (month - 1 + delta + 12) % 12 + 1
    }

    /// Looks back from this day in the current year.
    private func open(day: Int) {
        guard let date = calendar.date(from: DateComponents(year: thisYear, month: month, day: day)) else { return }
        model.show(date: date)
        dismiss()
    }
}

/// One day in the calendar.
private struct DayCell: View {
    enum Look { case opened, notOpened, empty, unknown }

    let day: Int
    let month: Int
    let look: Look
    let isToday: Bool
    let isShown: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(day)")
                .font(.system(size: 17, weight: isToday ? .black : .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(textColor)
                .frame(width: 40, height: 40)
                .background {
                    switch look {
                    case .opened: Circle().fill(Palette.accent)
                    case .notOpened: Circle().strokeBorder(Palette.accent, lineWidth: 1.5)
                    case .empty, .unknown: EmptyView()
                    }
                }
                // The day being looked back from: a dark ring around it.
                .padding(3)
                .overlay { if isShown { Circle().strokeBorder(Palette.ink, lineWidth: 2) } }
                .overlay(alignment: .bottom) {
                    if isToday {
                        Circle().fill(look == .opened ? Palette.ink : Palette.coral)
                            .frame(width: 5, height: 5)
                            .offset(y: 1)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibilityText))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private var textColor: Color {
        switch look {
        case .opened: Palette.onAccent
        case .notOpened, .unknown: Palette.ink
        case .empty: Palette.muted.opacity(0.6)
        }
    }

    private var accessibilityText: String {
        let date = Calendar.current.date(from: DateComponents(year: 2000, month: month, day: day)) ?? .now
        let name = date.formatted(.dateTime.day().month(.wide))
        switch look {
        case .opened: return String(localized: "\(name), opened")
        case .notOpened: return String(localized: "\(name), not opened yet")
        case .empty: return String(localized: "\(name), no memories")
        case .unknown: return name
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
