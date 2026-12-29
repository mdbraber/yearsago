import SwiftUI

/// Pages side by side, swiped one at a time. The page follows the finger and
/// only turns over when swiped more than about a third of the way (or with a
/// clear flick); otherwise it slides back. Settling uses a plain ease-out, so
/// nothing overshoots or springs.
struct Pager<ID: Hashable, Page: View>: View {
    let ids: [ID]
    @Binding var selection: ID
    /// Pages this far from the one on screen are built (and so can load).
    var window = 2
    /// Swiping back past the first page (for example back to the start screen).
    var onSwipeBeforeFirst: (() -> Void)?
    /// A clear swipe up or down (for example back to the overview).
    var onSwipeVertically: (() -> Void)?
    /// A clear swipe down only: back one level.
    var onSwipeDown: (() -> Void)?
    @ViewBuilder let page: (_ id: ID, _ index: Int) -> Page

    @State private var offset: CGFloat = 0
    @State private var axis: Axis?
    /// Where the drag that set `axis` started: a new start is a new drag
    /// (a drag the system cancels never reports its end).
    @State private var axisStart: CGPoint?
    @GestureState private var touching = false
    @State private var settling = false
    /// True while a swipe moves the pages, and a moment after: taps on the
    /// pages are ignored then (the finger often lifts over the photo it
    /// started on, which would otherwise count as a tap and open it).
    @State private var swiping = false

    /// Swipes starting this close to the bottom are left to the controls
    /// there (such as a video's slider).
    private let controlsHeight: CGFloat = 110

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let index = ids.firstIndex(of: selection) ?? 0
            ZStack {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    if abs(i - index) <= window {
                        page(id, i)
                            .frame(width: width, height: geo.size.height)
                            // Touches only within its own page.
                            .contentShape(Rectangle())
                            .offset(x: CGFloat(i - index) * width + offset)
                            .transition(.identity)
                    }
                }
            }
            .frame(width: width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .environment(\.pagerIsSwiping, swiping)
            .simultaneousGesture(drag(width: width, height: geo.size.height, index: index))
            .onChange(of: touching) { _, now in
                guard !now else { return }
                // The drag is over; if it was cancelled rather than ended,
                // slide back and accept taps again.
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !settling else { return }
                    axis = nil
                    axisStart = nil
                    if offset != 0 { withAnimation(.easeOut(duration: 0.2)) { offset = 0 } }
                    endSwipe()
                }
            }
        }
    }

    private func drag(width: CGFloat, height: CGFloat, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard !settling else { return }
                if axisStart != value.startLocation {
                    axis = nil
                    axisStart = value.startLocation
                }
                if axis == nil {
                    let horizontal = abs(value.translation.width) > abs(value.translation.height)
                    let inControls = value.startLocation.y > height - controlsHeight
                    axis = horizontal && !inControls ? .horizontal : .vertical
                    // Any drag, also up and down, is no tap.
                    swiping = true
                }
                guard axis == .horizontal else { return }
                var x = value.translation.width
                // At the last page (and the first, unless there's somewhere
                // to go back to), give way only a little.
                if (index == 0 && x > 0 && onSwipeBeforeFirst == nil) || (index == ids.count - 1 && x < 0) { x /= 3 }
                offset = x
            }
            .onEnded { value in
                defer { axis = nil; axisStart = nil }
                guard axis == .horizontal, !settling else {
                    let dy = value.translation.height, dx = value.translation.width
                    if !settling, abs(dy) > abs(dx) * 1.3,
                       abs(dy) > 90 || abs(value.predictedEndTranslation.height) > 260 {
                        onSwipeVertically?()
                        if dy > 0 { onSwipeDown?() }
                    }
                    if !settling { endSwipe() }
                    return
                }
                let moved = value.translation.width
                let flung = value.predictedEndTranslation.width
                if index == 0, let onSwipeBeforeFirst, moved > width * 0.35 || flung > width * 0.8 {
                    onSwipeBeforeFirst()
                    offset = 0
                    endSwipe()
                    return
                }
                var target = index
                if (moved < -width * 0.35 || flung < -width * 0.8), index < ids.count - 1 {
                    target = index + 1
                } else if (moved > width * 0.35 || flung > width * 0.8), index > 0 {
                    target = index - 1
                }
                settling = true
                withAnimation(.easeOut(duration: 0.22)) {
                    offset = CGFloat(index - target) * width
                } completion: {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        if target != index { selection = ids[target] }
                        offset = 0
                    }
                    settling = false
                    endSwipe()
                }
            }
    }

    private func endSwipe() {
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            swiping = false
        }
    }
}

extension EnvironmentValues {
    /// True while the pager is being swiped: pages ignore taps then.
    @Entry var pagerIsSwiping = false
}
