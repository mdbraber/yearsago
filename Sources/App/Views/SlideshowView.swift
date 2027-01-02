import AVKit
import SwiftUI

/// Every memory of the day, one after another, from the chosen year on.
/// Photos slowly zoom (unless Reduce Motion is on); videos play to the end.
/// The AirPlay button sends it to a TV.
struct SlideshowView: View {
    let startYearsAgo: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var paused = false
    @State private var zoom = false
    @State private var showControls = true

    private static let photoSeconds = 4.0

    private var slides: [(group: YearGroup, item: MemoryItem)] {
        let years = model.memories?.years ?? []
        let ordered = years.drop { $0.yearsAgo != startYearsAgo } + years.prefix { $0.yearsAgo != startYearsAgo }
        return ordered.flatMap { group in group.items.map { (group, $0) } }
    }

    var body: some View {
        let slides = slides
        ZStack {
            Color.black.ignoresSafeArea()
            if slides.indices.contains(index) {
                let slide = slides[index]
                Group {
                    if slide.item.kind == .video {
                        VideoContent(item: slide.item, isActive: !paused) { next(count: slides.count) }
                    } else {
                        PhotoView(item: slide.item)
                            .scaleEffect(zoom && !reduceMotion ? 1.12 : 1)
                    }
                }
                .id(slide.item.id)
                .watchedForTheCalendar(slide.item)
                .transition(.opacity)
                .ignoresSafeArea()

                VStack {
                    if showControls { topBar.transition(.move(edge: .top).combined(with: .opacity)) }
                    Spacer()
                    YearSticker(yearsAgo: slide.group.yearsAgo, year: slide.group.year,
                                day: Calendar.current.date(byAdding: .year, value: -slide.group.yearsAgo, to: model.date))
                        .padding(.bottom, slide.item.kind == .video ? 110 : 50)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation { showControls.toggle() } }
        // Swiping down closes it, as it goes back everywhere else.
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
            if value.translation.height > 100, value.translation.height > abs(value.translation.width) * 1.3 { dismiss() }
        })
        .statusBarHidden(!showControls)
        .task(id: "\(index)-\(paused)") { await runPhotoTimer(slides: slides) }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            RoundButton(systemImage: "xmark", onPhoto: true) { dismiss() }
                .accessibilityLabel("Close")
            Spacer()
            Text("\(index + 1) / \(slides.count)")
                .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            Spacer()
            RoundButton(systemImage: paused ? "play.fill" : "pause.fill", onPhoto: true) { paused.toggle() }
                .accessibilityLabel(paused ? "Play" : "Pause")
            AirPlayButton()
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func runPhotoTimer(slides: [(group: YearGroup, item: MemoryItem)]) async {
        guard slides.indices.contains(index), slides[index].item.kind != .video, !paused else { return }
        zoom = false
        withAnimation(.linear(duration: Self.photoSeconds)) { zoom = true }
        try? await Task.sleep(for: .seconds(Self.photoSeconds))
        if !Task.isCancelled { next(count: slides.count) }
    }

    private func next(count: Int) {
        withAnimation(.easeInOut(duration: 0.8)) {
            if index + 1 < count { index += 1 } else { dismiss() }
        }
    }
}

/// The system AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Palette.color(yearsAgo: 1))
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
