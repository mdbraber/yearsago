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
    @ViewBuilder let page: (_ id: ID, _ index: Int) -> Page

    @State private var offset: CGFloat = 0
    @State private var axis: Axis?
    @State private var settling = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let index = ids.firstIndex(of: selection) ?? 0
            ZStack {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    if abs(i - index) <= window {
                        page(id, i)
                            .frame(width: width, height: geo.size.height)
                            .offset(x: CGFloat(i - index) * width + offset)
                            .transition(.identity)
                    }
                }
            }
            .frame(width: width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(drag(width: width, index: index))
        }
    }

    private func drag(width: CGFloat, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !settling else { return }
                if axis == nil {
                    axis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                guard axis == .horizontal else { return }
                var x = value.translation.width
                // At the first or last page, give way only a little.
                if (index == 0 && x > 0) || (index == ids.count - 1 && x < 0) { x /= 3 }
                offset = x
            }
            .onEnded { value in
                defer { axis = nil }
                guard axis == .horizontal, !settling else { return }
                let moved = value.translation.width
                let flung = value.predictedEndTranslation.width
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
                }
            }
    }
}
