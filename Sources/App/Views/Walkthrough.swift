import SwiftUI

/// A short tour of the gestures and screens, shown once on first opening
/// and again from Settings. Each page has a small animated phone that
/// shows the gesture.
struct Walkthrough: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    /// Seen once: not shown again on opening.
    static let seenKey = "walkthroughSeen"

    private struct Step {
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        let demo: Demo
    }

    private let steps: [Step] = [
        Step(title: "This day, years ago",
             text: "Every day, YearsAgo shows the photos and videos you took on this day in earlier years.",
             demo: .stack),
        Step(title: "Swipe through the years",
             text: "Swipe left for the next photo. Last year comes one photo at a time, older years as a grid.",
             demo: .swipe),
        Step(title: "Tap to move on",
             text: "On a photo, tap the right side to go on and the left side to go back. Tap the middle, or swipe down, to go back to the grid. Swipe down on the grid for the start screen.",
             demo: .tapZones),
        Step(title: "Jump to a year",
             text: "Tap the year at the top for a list of all the years, and the start screen.",
             demo: .yearLabel),
        Step(title: "Look back from another day",
             text: "The calendar picks another day. A full circle means you've seen all its photos this year, a ring that you've seen some.",
             demo: .calendar),
        Step(title: "Keep and share",
             text: "Tap the heart to keep a favourite, share a photo as a card, retake it with Then & Now, and add the widget to your Home Screen.",
             demo: .actions),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { finish() }
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.muted)
                    .opacity(page < steps.count - 1 ? 1 : 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)

            TabView(selection: $page) {
                ForEach(steps.indices, id: \.self) { index in
                    stepView(steps[index], active: page == index).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            dots.padding(.bottom, 20)

            BigButton(title: page < steps.count - 1 ? "Next" : "Get started") {
                if page < steps.count - 1 {
                    withAnimation(.snappy) { page += 1 }
                } else {
                    finish()
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
    }

    private func stepView(_ step: Step, active: Bool) -> some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            PhoneDemo(demo: step.demo, active: active)
                .frame(height: 300)
            VStack(spacing: 10) {
                Text(step.title)
                    .font(.system(size: 28, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(step.text)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(steps.indices, id: \.self) { index in
                Capsule()
                    .fill(index == page ? Palette.color(yearsAgo: 1) : Palette.muted.opacity(0.3))
                    .frame(width: index == page ? 20 : 7, height: 7)
            }
        }
        .animation(.snappy, value: page)
        .accessibilityHidden(true)
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        dismiss()
    }
}

/// What a page's little phone shows.
private enum Demo { case stack, swipe, tapZones, yearLabel, calendar, actions }

/// A small phone drawing with the gesture played on it, over and over.
private struct PhoneDemo: View {
    let demo: Demo
    let active: Bool
    @State private var phase = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let width: CGFloat = 150
    private let height: CGFloat = 300

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color.black)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.card)
                .padding(6)
            screen
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(6)
            Capsule().fill(Color.black).frame(width: 44, height: 12).offset(y: -height / 2 + 16)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        .accessibilityHidden(true)
        .task(id: active) {
            phase = 0
            guard active, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                withAnimation(.easeInOut(duration: 0.6)) { phase = (phase + 1) % 4 }
            }
        }
    }

    private var inner: CGSize { CGSize(width: width - 12, height: height - 12) }

    @ViewBuilder
    private var screen: some View {
        switch demo {
        case .stack: stack
        case .swipe: swipe
        case .tapZones: tapZones
        case .yearLabel: yearLabel
        case .calendar: calendar
        case .actions: actions
        }
    }

    // MARK: Pieces

    private func photo(_ yearsAgo: Int) -> some View {
        LinearGradient(colors: Palette.colors(yearsAgo: yearsAgo).count > 1 ? Palette.colors(yearsAgo: yearsAgo)
                       : [Palette.color(yearsAgo: yearsAgo), Palette.color(yearsAgo: yearsAgo).opacity(0.6)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Image(systemName: "photo")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
    }

    private func sticker(_ text: String, yearsAgo: Int = 1) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .black, design: .rounded))
            .foregroundStyle(Palette.onYear)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Palette.fill(yearsAgo: yearsAgo), in: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 8))
    }

    private func finger(_ systemImage: String = "hand.point.up.left.fill") -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 34))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }

    private var stack: some View {
        ZStack {
            Palette.paper
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 4)
                    .fill(.white)
                    .frame(width: 84, height: 100)
                    .overlay(alignment: .top) {
                        photo(i + 1).frame(width: 74, height: 76).clipShape(RoundedRectangle(cornerRadius: 2)).padding(.top, 5)
                    }
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                    .rotationEffect(.degrees([-3, -12, 10][i] + (phase % 2 == 1 ? [2, -3, 3][i] : 0)))
                    .offset(x: [0, -26, 26][i], y: [0, 10, 12][i])
                    .zIndex(Double(3 - i))
            }
            .offset(y: -20)
            VStack {
                Spacer()
                Capsule().fill(Palette.accent).frame(width: 96, height: 22)
                    .overlay(Text(verbatim: "▶").font(.system(size: 10)).foregroundStyle(Palette.onAccent))
                    .padding(.bottom, 34)
            }
        }
    }

    private var swipe: some View {
        let shift = phase == 1 || phase == 2 ? -inner.width : 0
        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                photo(1).frame(width: inner.width)
                photo(2).frame(width: inner.width)
            }
            .frame(width: inner.width, alignment: .leading)
            .offset(x: shift)
            sticker(phase == 1 || phase == 2 ? "2 of 8" : "1 of 8").padding(.top, 34)
            finger()
                .offset(x: phase == 1 ? -30 : 30, y: inner.height / 2)
                .opacity(phase == 0 || phase == 1 ? 1 : 0)
        }
        .frame(width: inner.width, height: inner.height)
    }

    private var tapZones: some View {
        // 0: right (on), 1: left (back), 2: middle (grid), 3: pause.
        let zone = phase
        return ZStack {
            photo(1)
            HStack(spacing: 0) {
                Color.white.opacity(zone == 1 ? 0.35 : 0).frame(width: inner.width * 0.3)
                Color.white.opacity(zone == 2 ? 0.35 : 0)
                Color.white.opacity(zone == 0 ? 0.35 : 0).frame(width: inner.width * 0.3)
            }
            HStack {
                Image(systemName: "chevron.left").opacity(zone == 1 ? 1 : 0.4)
                Spacer()
                Image(systemName: "square.grid.2x2.fill").opacity(zone == 2 ? 1 : 0.4)
                Spacer()
                Image(systemName: "chevron.right").opacity(zone == 0 ? 1 : 0.4)
            }
            .font(.system(size: 16, weight: .black))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .offset(y: -40)
            finger("hand.tap.fill")
                .offset(x: zone == 0 ? 46 : zone == 1 ? -46 : 0, y: 30)
                .opacity(zone == 3 ? 0 : 1)
        }
        .frame(width: inner.width, height: inner.height)
    }

    private var yearLabel: some View {
        ZStack(alignment: .top) {
            photo(3)
            if phase >= 2 {
                Color.black.opacity(0.55)
                VStack(spacing: 8) {
                    ForEach(1..<6) { i in
                        sticker(String(2026 - i), yearsAgo: i)
                            .scaleEffect(i == 3 ? 1.2 : 0.9)
                            .opacity(i == 3 ? 1 : 0.7)
                    }
                }
                .padding(.top, 70)
                .transition(.opacity)
            } else {
                sticker("2023", yearsAgo: 3).padding(.top, 34)
            }
            finger("hand.tap.fill")
                .offset(x: 18, y: 44)
                .opacity(phase == 1 ? 1 : 0)
        }
        .frame(width: inner.width, height: inner.height)
    }

    private var calendar: some View {
        let color = Palette.color(yearsAgo: 1)
        return VStack(spacing: 8) {
            Text(verbatim: "· · ·").font(.system(size: 12, weight: .black)).foregroundStyle(Palette.muted)
                .padding(.top, 34)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(15), spacing: 2), count: 7), spacing: 4) {
                ForEach(1...28, id: \.self) { day in
                    ZStack {
                        if [3, 9, 14, 20].contains(day) || (day == 24 && phase >= 2) {
                            Circle().fill(color)
                        } else if [6, 17, 22].contains(day) || day == 24 {
                            Circle().trim(from: 0, to: day == 24 ? CGFloat(0.25 + 0.25 * Double(phase)) : 0.6)
                                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        Text(verbatim: "\(day)")
                            .font(.system(size: 7, weight: .bold, design: .rounded))
                            .foregroundStyle([3, 9, 14, 20].contains(day) || (day == 24 && phase >= 2) ? Palette.onYear : Palette.ink)
                    }
                    .frame(width: 15, height: 15)
                }
            }
            Spacer()
        }
        .frame(width: inner.width, height: inner.height)
        .background(Palette.paper)
    }

    private var actions: some View {
        ZStack(alignment: .bottomTrailing) {
            photo(2)
            VStack(spacing: 10) {
                ForEach(Array(["camera.viewfinder", "heart.fill", "square.and.arrow.up"].enumerated()), id: \.offset) { i, symbol in
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(i == 1 && phase % 2 == 1 ? Color(hex: 0xFF3B6B) : .white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(.black.opacity(0.35)))
                        .scaleEffect(i == phase % 3 ? 1.2 : 1)
                }
            }
            .padding(10)
            .padding(.bottom, 14)
        }
        .frame(width: inner.width, height: inner.height)
    }
}
