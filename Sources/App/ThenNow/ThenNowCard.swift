import AVFoundation
import SwiftUI

/// How the old and new photo are combined.
enum ThenNowLayout: String, CaseIterable, Identifiable {
    case split, stacked, wipe
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .split: "Side by side"
        case .stacked: "Stacked"
        case .wipe: "Wipe video"
        }
    }

    var systemImage: String {
        switch self {
        case .split: "rectangle.split.2x1"
        case .stacked: "rectangle.split.1x2"
        case .wipe: "slider.horizontal.below.rectangle"
        }
    }

    var next: ThenNowLayout {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// What fills the "now" half: the live camera, a photo, or nothing yet.
enum NowContent {
    case camera(AVCaptureSession)
    case photo(UIImage)
    case empty
}

/// The picture that gets shared: the old photo with a "7 years ago" band,
/// or old and new together with "7 years ago" and "and now" bands.
/// Drawn at 1080 points wide and scaled to whatever space it gets.
struct ThenNowCard: View {
    let then: UIImage
    var now: NowContent = .empty
    /// Only the old photo ("Then").
    var thenOnly = false
    var layout: ThenNowLayout = .split
    let yearsAgo: Int
    /// Index into the year colours for the bands.
    var colorIndex: Int
    var mirrored = false
    /// Wipe position, 0 (old) to 1 (new).
    var wipe: Double = 0.5
    var hideDivider = false
    /// Which part of the old photo shows when it's cropped: 0...1 on each
    /// axis, 0.5 is the middle.
    var thenPan = CGPoint(x: 0.5, y: 0.5)
    /// Dragging the old photo moves it (in the editor; not when exporting).
    var onPanThen: ((CGPoint) -> Void)?

    static func size(thenOnly: Bool, layout: ThenNowLayout) -> CGSize {
        if thenOnly { return CGSize(width: 1080, height: 1200) }
        switch layout {
        case .split: return CGSize(width: 1080, height: 1080)
        case .stacked: return CGSize(width: 1080, height: 1500)
        case .wipe: return CGSize(width: 1080, height: 1350)
        }
    }

    private var thenColor: AnyShapeStyle { Palette.fill(Palette.theme.years[colorIndex % Palette.theme.years.count]) }
    private var nowColor: AnyShapeStyle { Palette.fill(Palette.theme.years[(colorIndex + 1) % Palette.theme.years.count]) }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 1080
            Group {
                if thenOnly {
                    VStack(spacing: 0) {
                        band(yearsAgoText(yearsAgo), thenColor, s)
                        thenPhoto
                    }
                } else {
                    switch layout {
                    case .split:
                        HStack(spacing: 0) {
                            VStack(spacing: 0) { band(yearsAgoText(yearsAgo), thenColor, s); thenPhoto }
                            VStack(spacing: 0) { band(String(localized: "and now"), nowColor, s); nowView }
                        }
                    case .stacked:
                        VStack(spacing: 0) {
                            thenPhoto
                            HStack(spacing: 0) {
                                band(yearsAgoText(yearsAgo), thenColor, s)
                                band(String(localized: "and now"), nowColor, s)
                            }
                            nowView
                        }
                    case .wipe:
                        ZStack(alignment: .leading) {
                            thenPhoto
                            nowView.mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * wipe) }
                            if !hideDivider {
                                Rectangle().fill(.white).frame(width: 6 * s).offset(x: geo.size.width * wipe - 3 * s)
                            }
                        }
                        .overlay(alignment: .top) {
                            HStack(spacing: 0) {
                                band(yearsAgoText(yearsAgo), thenColor, s)
                                band(String(localized: "and now"), nowColor, s)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private func band(_ text: String, _ fill: AnyShapeStyle, _ s: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 52 * s, weight: .black, design: .rounded))
            .textCase(.uppercase)
            .foregroundStyle(Palette.onYear)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .frame(height: 120 * s)
            .background(fill)
    }

    private var thenPhoto: some View {
        PannablePhoto(image: then, pan: thenPan, onPan: onPanThen)
    }

    private func photo(_ image: UIImage) -> some View {
        Color.clear
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipped()
    }

    @ViewBuilder
    private var nowView: some View {
        Group {
            switch now {
            case .photo(let image): photo(image)
            case .camera(let session): CameraPreview(session: session)
            case .empty:
                ZStack {
                    Color(hex: 0x2A2A33)
                    Image(systemName: "camera.fill").font(.system(size: 40)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }
}

/// A photo filling its frame, showing the part `pan` points at; dragging
/// moves it when `onPan` is set.
struct PannablePhoto: View {
    let image: UIImage
    let pan: CGPoint
    var onPan: ((CGPoint) -> Void)?
    @State private var start: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let size = image.size
            let scale = size.width > 0 && size.height > 0
                ? max(geo.size.width / size.width, geo.size.height / size.height) : 1
            let w = size.width * scale, h = size.height * scale
            let extraX = w - geo.size.width, extraY = h - geo.size.height
            Image(uiImage: image).resizable()
                .frame(width: w, height: h)
                .offset(x: -extraX * pan.x, y: -extraY * pan.y)
                .contentShape(Rectangle())
                .gesture(onPan == nil ? nil : DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        let from = start ?? pan
                        if start == nil { start = pan }
                        // Dragging left shows more of the right side.
                        let x = extraX > 0 ? from.x - value.translation.width / extraX : 0.5
                        let y = extraY > 0 ? from.y - value.translation.height / extraY : 0.5
                        onPan?(CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1)))
                    }
                    .onEnded { _ in start = nil })
        }
        .clipped()
    }
}
