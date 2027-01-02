import Photos
import SwiftUI

/// The main button in the look's accent colour, sinking into its shadow
/// when pressed.
struct BigButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                if let systemImage { Image(systemName: systemImage) }
            }
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .textCase(Palette.outlined ? .uppercase : nil)
            .foregroundStyle(Palette.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
        }
        .buttonStyle(PressDownStyle())
    }
}

/// Sinks into its shadow when pressed.
struct PressDownStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .themedBox(Palette.accent, cornerRadius: 20, raised: !configuration.isPressed)
            .offset(x: configuration.isPressed && Palette.outlined ? 3 : 0, y: configuration.isPressed ? 3 : 0)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// A round button on a white disc (or a material on photos).
struct RoundButton: View {
    let systemImage: String
    var onPhoto = false
    var tint: Color?
    var size: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) { RoundIcon(systemImage: systemImage, onPhoto: onPhoto, tint: tint, size: size) }
            .buttonStyle(.plain)
    }
}

struct RoundIcon: View {
    let systemImage: String
    var onPhoto = false
    var tint: Color?
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(tint ?? (onPhoto ? .white : Palette.ink))
            .frame(width: size, height: size)
            .background {
                if onPhoto {
                    Circle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                } else if Palette.outlined {
                    Circle().fill(Palette.card)
                        .overlay(Circle().stroke(Palette.outline, lineWidth: 2))
                        .background(Circle().fill(Palette.outline).offset(x: 2, y: 2))
                } else {
                    Circle().fill(Palette.card).shadow(color: .black.opacity(0.1), radius: 6, y: 3)
                }
            }
            .contentShape(Circle())
    }
}

/// The coloured label with the year, "7 years ago" and, given the day, its date. With
/// `progress` (0...1) a darker shade fills it from the left, showing how far
/// through the year's photos you are.
struct YearSticker: View {
    let yearsAgo: Int
    /// The year itself, big on the first line; "2 years ago" underneath.
    var year: Int?
    var progress: Double?
    /// Instead of "2 years ago" under the year, e.g. "5 photos · 2 videos".
    var subtitle: String?
    /// The day itself: the year big on the left, and the date ("27 December")
    /// over "7 years ago" on the right.
    var day: Date?

    var body: some View {
        Group {
            if let day, let year {
                HStack(spacing: 10) {
                    Text(verbatim: String(year))
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .fixedSize()
                    Rectangle()
                        .fill(Palette.onYear.opacity(0.4))
                        .frame(width: 1.5, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(day.formatted(.dateTime.day().month(.wide)))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                        Text(yearsAgoText(yearsAgo))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .opacity(0.92)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            } else {
                VStack(spacing: 0) {
                    Text(year.map { String($0) } ?? yearsAgoText(yearsAgo))
                        .font(.system(size: 21, weight: .black, design: .rounded))
                        .lineLimit(1)
                    if year != nil {
                        Text(subtitle ?? yearsAgoText(yearsAgo))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .opacity(0.92)
                    }
                }
            }
        }
        .foregroundStyle(Palette.onYear)
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        // A fixed width, so the header doesn't bounce between years.
        .frame(width: 220)
        .background {
            if let progress {
                GeometryReader { geo in
                    Rectangle()
                        .fill(.black.opacity(0.2))
                        .frame(width: geo.size.width * min(max(progress, 0), 1))
                }
                .clipShape(RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 18, style: .continuous))
                .animation(.easeOut(duration: 0.2), value: progress)
            }
        }
        .themedBox(Palette.fill(yearsAgo: yearsAgo), cornerRadius: 18)
        .accessibilityElement(children: .combine)
    }
}

/// A small pill of text on a photo.
struct PhotoPill: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.system(size: 12, weight: .heavy, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
    }
}

/// A ring that fills while a photo or video downloads from iCloud.
struct DownloadRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.3), lineWidth: 4)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "icloud.and.arrow.down")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 40, height: 40)
        .padding(8)
        .background(.ultraThinMaterial, in: Circle())
        .environment(\.colorScheme, .dark)
        .accessibilityLabel("Downloading from iCloud")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}

/// A picture from the library that fills its frame.
struct AssetThumbnail: View {
    let asset: PHAsset
    var size = CGSize(width: 400, height: 400)
    @State private var image: UIImage?

    init(asset: PHAsset, size: CGSize = CGSize(width: 400, height: 400)) {
        self.asset = asset
        self.size = size
        // Shown at once when it was loaded before (no grey flash).
        _image = State(initialValue: ImageLoader.cachedThumbnail(for: asset, size: Self.pixels(size)))
    }

    static func pixels(_ size: CGSize) -> CGSize {
        CGSize(width: size.width * UIScreen.main.scale, height: size.height * UIScreen.main.scale)
    }

    var body: some View {
        Color.gray.opacity(0.15)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: asset.localIdentifier) {
                guard image == nil else { return }
                guard let ready = await ImageLoader.thumbnail(for: asset, size: Self.pixels(size)) else { return }
                withAnimation(.easeOut(duration: 0.2)) { image = ready }
            }
    }
}

/// "0:12"
func durationText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}

