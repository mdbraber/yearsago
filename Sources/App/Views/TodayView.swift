import Photos
import PhotosUI
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model


    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 8)
            if model.library.status == .limited { limitedBanner.padding(.top, 12) }
            if let memories = model.memories, memories.years.isEmpty {
                emptyState
            } else {
                if model.memories?.isWeekFallback == true { fallbackBanner.padding(.top, 12) }
                // The same layout while loading and after, so nothing moves
                // when the photos arrive.
                VStack(spacing: 0) { content(model.memories) }
                    .contentShape(Rectangle())
                    // Swiping forward, as through the photos, opens them.
                    .gesture(swipeToPhotos)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .top) {
            // Just the date; the year only when it's not this year.
            VStack(alignment: .leading, spacing: 0) {
                Text(model.date.formatted(.dateTime.day().month(.wide)))
                    .font(.system(size: 36, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                if Calendar.current.component(.year, from: model.date) != Calendar.current.component(.year, from: .now) {
                    Text(model.date.formatted(.dateTime.year()))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            HStack(spacing: 10) {
                if !model.isToday {
                    RoundButton(systemImage: "arrow.uturn.backward") { model.show(date: AppModel.today) }
                        .accessibilityLabel("Back to today")
                }
                RoundButton(systemImage: "calendar") { model.sheet = .calendar }
                    .accessibilityLabel("Pick a date")
                RoundButton(systemImage: "gearshape.fill") { model.path.append(.settings) }
                    .accessibilityLabel("Settings")
            }
            .padding(.top, 6)
        }
    }

    /// Swiping forward, as through the photos, opens them from the start.
    private var swipeToPhotos: some Gesture {
        DragGesture(minimumDistance: 20).onEnded { value in
            guard let memories = model.memories, model.path.isEmpty,
                  value.translation.width < -70,
                  abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
            model.path.append(.years(startYearsAgo: memories.years.first?.yearsAgo ?? 1))
        }
    }

    /// The photo tapped in the widget in front, the others after it.
    private static func withFront(_ id: String?, in memories: DayMemories?,
                                  _ picks: [(group: YearGroup, item: MemoryItem)]) -> [(group: YearGroup, item: MemoryItem)] {
        guard let id, let memories,
              let group = memories.years.first(where: { $0.items.contains { $0.id == id } }),
              let item = group.items.first(where: { $0.id == id }) else { return picks }
        return Array(([(group: group, item: item)] + picks.filter { $0.item.id != id }).prefix(3))
    }

    @ViewBuilder
    private func content(_ memories: DayMemories?) -> some View {
        let picks = Self.withFront(model.frontPhotoID, in: memories,
                                   memories?.highlightPicks(isFavourite: model.isFavourite, round: model.startRound) ?? [])
        // Tapping the stack opens the front photo.
        let start = picks.first?.group.yearsAgo ?? memories?.years.first?.yearsAgo ?? 1
        let startIndex = picks.first.flatMap { pick in pick.group.items.firstIndex { $0.id == pick.item.id } }
        Spacer(minLength: 8).frame(maxHeight: 36)
        Group {
            if memories != nil {
                // A tap rather than a Button, so a swipe that starts on the
                // photos still reaches the swipe below.
                PolaroidStack(items: picks.map(\.item), shuffle: 0)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.pendingItemIndex = startIndex
                        model.path.append(.years(startYearsAgo: start))
                    }
                    // Also here: the tap above would otherwise take the swipe.
                    .simultaneousGesture(swipeToPhotos)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Show the photos")
                    .accessibilityAction {
                        model.pendingItemIndex = startIndex
                        model.path.append(.years(startYearsAgo: start))
                    }
            } else {
                LoadingPrints()
            }
        }
        .frame(height: 230)
        VStack(spacing: 2) {
            if let memories {
                Text(memories.count == 1 ? String(localized: "1 memory") : String(localized: "\(memories.count) memories"))
                    .font(.system(size: 26, weight: .black, design: .rounded))
                Text(memories.years.count == 1
                     ? String(localized: "from 1 year")
                     : String(localized: "from \(memories.years.count) different years"))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.muted)
            } else {
                Text("Looking back…")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                Text("Finding this day in your photos")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.top, 44)
        // The one thing to press: right under the photos, mid-screen.
        BigButton(title: "Watch everything", systemImage: "play.fill") {
            // From the beginning: last year's first photo.
            model.pendingItemIndex = nil
            model.path.append(.years(startYearsAgo: memories?.years.first?.yearsAgo ?? 1))
        }
        .disabled(memories == nil)
        .opacity(memories == nil ? 0.45 : 1)
        .padding(.horizontal, 32)
        .padding(.top, 18)
        Spacer(minLength: 16)
        // Secondary: jump straight to one year.
        VStack(spacing: 8) {
            Text("Or go to a year")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.muted)
            if let memories {
                YearBubbles(years: memories.years) { yearsAgo in
                    model.path.append(.years(startYearsAgo: yearsAgo))
                }
            } else {
                // Placeholders the size of the year buttons.
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { _ in
                        Capsule().fill(Palette.card).frame(width: 84, height: 38)
                    }
                }
                .padding(.vertical, 6)
            }
            // Room for the places line is kept even before it has loaded.
            Group {
                if let summary = model.placeSummary, !summary.places.isEmpty {
                    Button { model.sheet = .places } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "mappin.and.ellipse")
                            Text(PlaceSummary.list(summary.places.map(\.name), max: 3))
                                .lineLimit(1)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy))
                        }
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
                    .accessibilityHint("Shows the places on a map")
                } else {
                    Color.clear
                }
            }
            .frame(height: 30)
            .padding(.top, 2)
        }
        .padding(.bottom, 14)
        .animation(.easeOut(duration: 0.2), value: model.placeSummary)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image("Mascot")
                .resizable()
                .scaledToFit()
                .frame(width: 150)
                .accessibilityHidden(true)
            Text("Nothing from this week")
                .font(.system(size: 24, weight: .black, design: .rounded))
            Text("You didn't take photos around this date in earlier years. Pick another day to look back at.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 40)
            Button("Pick a date") { model.sheet = .calendar }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
            Spacer()
        }
    }

    private var fallbackBanner: some View {
        Banner(systemImage: "calendar.badge.clock", color: Palette.sky,
               text: "Nothing on this exact day, so here's the same week in earlier years.")
    }

    private var limitedBanner: some View {
        Banner(systemImage: "photo.badge.exclamationmark", color: Palette.sun,
               text: "YearsAgo only sees the photos you picked.",
               actionTitle: "Change") {
            guard let root = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root) { _ in
                Task { @MainActor in model.reload() }
            }
        }
    }
}

struct Banner: View {
    let systemImage: String
    let color: Color
    let text: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
            }
        }
        .padding(12)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 20)
    }
}

/// Up to three photos as tilted polaroids; tapping them opens the photos.
struct PolaroidStack: View {
    let items: [MemoryItem]
    let shuffle: Int

    private let tilts: [Double] = [-2, -11, 10]
    private let offsets: [CGSize] = [CGSize(width: 0, height: -6), CGSize(width: -58, height: 14), CGSize(width: 58, height: 18)]

    var body: some View {
        ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let slot = (index + shuffle) % max(items.count, 1)
                // Only the photo on top says its year and place.
                Polaroid(item: item, captioned: slot == 0)
                    .rotationEffect(.degrees(tilts[slot]))
                    .offset(offsets[slot])
                    .zIndex(Double(items.count - slot))
            }
        }
    }
}

struct Polaroid: View {
    @Environment(AppModel.self) private var model
    let item: MemoryItem
    /// Shows the year and place under the photo.
    var captioned = true
    static let thumbnailSize = CGSize(width: 170, height: 190)

    var body: some View {
        AssetThumbnail(asset: item.asset, size: Self.thumbnailSize)
            .frame(width: 160, height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(9)
            .padding(.bottom, 26)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottom) {
                if captioned {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.date.formatted(.dateTime.year()))
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                        Spacer(minLength: 0)
                        if let place = model.places.name(for: item) {
                            HStack(spacing: 2) {
                                Image(systemName: "mappin")
                                    .font(.system(size: 9, weight: .heavy))
                                Text(place)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                    }
                    .foregroundStyle(Color(hex: 0x1E1A2B).opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 7)
                    .task(id: item.id) { await model.places.lookUp(item) }
                }
            }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}

/// A button per earlier year: the year and how many photos and videos it has.
struct YearBubbles: View {
    let years: [YearGroup]
    let open: (Int) -> Void

    var body: some View {
        // Every year as its own button; the row scrolls sideways.
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(years) { yearButton($0) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .frame(minWidth: UIScreen.main.bounds.width)
        }
        .scrollIndicators(.hidden)
    }

    private func yearButton(_ group: YearGroup) -> some View {
        Button { open(group.yearsAgo) } label: {
            HStack(spacing: 7) {
                Circle().fill(Palette.fill(yearsAgo: group.yearsAgo)).frame(width: 10, height: 10)
                Text(String(group.year))
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                Text(String(group.items.count))
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(Palette.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(yearsAgoText(group.yearsAgo)), \(group.items.count) memories")
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// While the day loads: three blank prints where the photos will be, with
/// a spinner in the front one.
struct LoadingPrints: View {
    private let tilts: [Double] = [-2, -11, 10]
    private let offsets: [CGSize] = [CGSize(width: 0, height: -6), CGSize(width: -58, height: 14), CGSize(width: 58, height: 18)]

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { slot in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Palette.card)
                    .frame(width: 160, height: 180)
                    .overlay {
                        if slot == 0 { ProgressView().controlSize(.large).tint(Palette.muted) }
                    }
                    .padding(9)
                    .padding(.bottom, 26)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
                    .rotationEffect(.degrees(tilts[slot]))
                    .offset(offsets[slot])
                    .zIndex(Double(3 - slot))
            }
        }
        .accessibilityLabel("Loading")
    }
}
