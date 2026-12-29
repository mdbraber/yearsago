import AVFoundation
import AVKit
import Photos
import PhotosUI
import SwiftUI

/// One photo, Live Photo or video filling the screen, on a blurred copy of
/// itself. Its buttons and labels are in `MediaControls`, which the pagers
/// keep in place above the pages, so only the photo moves when swiping.
struct MediaPage: View {
    let item: MemoryItem
    let isActive: Bool
    /// Pages further away show nothing and load nothing.
    var isNear = true
    /// What tapping a photo does, by where it's tapped: the left side goes
    /// back, the right side on, the middle back to the overview (videos
    /// keep the middle for pause).
    var onTap: ((TapZone) -> Void)?
    let onFinished: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.pagerIsSwiping) private var pagerIsSwiping
    @State private var backdrop: UIImage?
    @State private var width: CGFloat = 1

    var body: some View {
        if isNear { content } else { Color.black }
    }

    private var content: some View {
        ZStack {
            // A blurred copy of the photo fills the page behind it.
            Color.black
                .overlay {
                    if let backdrop {
                        Image(uiImage: backdrop).resizable().scaledToFill()
                    }
                }
                .overlay(Color.black.opacity(0.3))
                .clipped()
                // It spills past the page; the photo next door must not take taps here.
                .allowsHitTesting(false)
                .task(id: item.id) {
                    backdrop = await ImageLoader.backdrop(for: item.asset)
                }
            Group {
                switch item.kind {
                case .photo:
                    PhotoView(item: item)
                        .pinchToZoom()
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { tapped(at: $0) }
                case .livePhoto:
                    LivePhotoContent(item: item, isActive: isActive)
                        .pinchToZoom()
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { tapped(at: $0) }
                case .video:
                    VideoContent(item: item, isActive: isActive, onFinished: onFinished)
                        // The sides go back and on; the middle is the video's.
                        .overlay {
                            HStack(spacing: 0) {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { if !pagerIsSwiping { onTap?(.back) } }
                                    .frame(width: width / 4)
                                Spacer().allowsHitTesting(false)
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { if !pagerIsSwiping { onTap?(.forward) } }
                                    .frame(width: width / 4)
                            }
                            .padding(.vertical, 140)
                        }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            .padding(.vertical, item.kind == .video ? 0 : 0)
        }
        .clipped()
        .task(id: isActive) { if isActive { await model.places.lookUp(item) } }
        .watchedForTheCalendar(item, when: isActive)
    }
}

extension MediaPage {
    private func tapped(at point: CGPoint) {
        guard !pagerIsSwiping else { return }
        let x = point.x / width
        onTap?(x < 0.3 ? .back : x > 0.7 ? .forward : .middle)
    }
}

/// Where a photo was tapped.
enum TapZone { case back, middle, forward }

extension View {
    /// Pinch to look closer; the photo springs back when you let go, so
    /// swiping keeps working.
    func pinchToZoom() -> some View { modifier(PinchToZoom()) }
}

private struct PinchToZoom: ViewModifier {
    @GestureState private var zoom: CGFloat = 1
    @State private var anchor: UnitPoint = .center

    func body(content: Content) -> some View {
        content
            .scaleEffect(zoom, anchor: anchor)
            .zIndex(zoom > 1 ? 1 : 0)
            .animation(.spring(duration: 0.3), value: zoom)
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($zoom) { value, zoom, _ in zoom = min(max(value.magnification, 1), 5) }
                    .onChanged { anchor = $0.startAnchor }
            )
    }
}

/// The buttons and labels for the photo on screen: position, place, the
/// Live Photo switch, Then & Now, favourite and share. They stay put while
/// the photos slide underneath.
struct MediaControls: View {
    let item: MemoryItem
    let position: Int
    let total: Int
    /// The arrow on the position pill: which way the next photo is.
    var nextSymbol = "chevron.right"

    @Environment(AppModel.self) private var model
    @Environment(Settings.self) private var settings
    @State private var favouriteBounce = 0

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                if item.kind == .livePhoto { liveSwitch }
            }
            .overlay(alignment: .bottomLeading) { pills }
            .overlay(alignment: .bottomTrailing) { rail }
    }

    private var liveSwitch: some View {
        // Tap to turn Live Photos on or off (for all of them, like Photos).
        Button {
            @Bindable var settings = settings
            withAnimation(.snappy) { settings.livePhotosOn.toggle() }
        } label: {
            PhotoPill(text: settings.livePhotosOn ? String(localized: "LIVE") : String(localized: "LIVE OFF"),
                      systemImage: settings.livePhotosOn ? "livephoto" : "livephoto.slash")
                .opacity(settings.livePhotosOn ? 1 : 0.8)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(settings.livePhotosOn ? "Live Photo on" : "Live Photo off")
        .accessibilityHint("Turns Live Photos on or off")
        .sensoryFeedback(.selection, trigger: settings.livePhotosOn)
        .padding(.leading, 14)
        .padding(.top, 150)
    }

    private var pills: some View {
        VStack(alignment: .leading, spacing: 8) {
            // When it was taken: "Friday 11:04".
            PhotoPill(text: YearsPagerView.timeText(item.date))
                .allowsHitTesting(false)
            if let place = model.places.name(for: item) {
                // Tap for a map with the exact spot.
                Button { model.sheet = .photoMap(item) } label: {
                    PhotoPill(text: place, systemImage: "mappin")
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(place))
                .accessibilityHint("Shows where this photo was taken on a map")
                .accessibilityIdentifier("PlacePill")
            }
        }
        .padding(.leading, 14)
        .padding(.bottom, item.kind == .video ? 100 : 40)
    }

    private var rail: some View {
        VStack(spacing: 14) {
            Button { model.sheet = .thenNow(item) } label: {
                VStack(spacing: 4) {
                    RoundIcon(systemImage: "camera.viewfinder", size: 48)
                    Text("Then & Now")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                        .fixedSize()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Then and Now: retake this photo")
            .opacity(item.kind == .video ? 0 : 1)
            .disabled(item.kind == .video)

            Button {
                model.toggleFavourite(item)
                favouriteBounce += 1
            } label: {
                RoundIcon(systemImage: model.isFavourite(item) ? "heart.fill" : "heart",
                          tint: model.isFavourite(item) ? Color(hex: 0xFF3B6B) : nil, size: 48)
                    .symbolEffect(.bounce, value: favouriteBounce)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: favouriteBounce)
            .accessibilityLabel(model.isFavourite(item) ? "Remove from favourites" : "Add to favourites")

            ShareButton(item: item)
        }
        .padding(.trailing, 14)
        .padding(.bottom, item.kind == .video ? 96 : 34)
    }
}

/// A still photo, sharpening when the full version arrives.
struct PhotoView: View {
    let item: MemoryItem
    @State private var image: UIImage?
    @State private var progress: Double?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let progress, progress < 1 {
                DownloadRing(progress: progress)
            }
        }
        .task(id: item.id) {
            let size = CGSize(width: UIScreen.main.bounds.width * UIScreen.main.scale,
                              height: UIScreen.main.bounds.height * UIScreen.main.scale)
            for await loaded in ImageLoader.images(for: item.asset, size: size, progress: { value in
                Task { @MainActor in progress = value }
            }) {
                image = await ImageLoader.prepared(Unchecked(loaded))
            }
            progress = nil
        }
    }
}

/// A Live Photo that plays its clip once when it comes into view.
struct LivePhotoContent: View {
    let item: MemoryItem
    let isActive: Bool
    @Environment(Settings.self) private var settings
    @State private var livePhoto: PHLivePhoto?

    var body: some View {
        ZStack {
            PhotoView(item: item)
            if let livePhoto, settings.livePhotosOn {
                LivePhotoRepresentable(livePhoto: livePhoto, isActive: isActive, muted: !settings.soundOn)
            }
        }
        .task(id: item.id) {
            let size = CGSize(width: UIScreen.main.bounds.width * UIScreen.main.scale,
                              height: UIScreen.main.bounds.height * UIScreen.main.scale)
            livePhoto = await ImageLoader.livePhoto(for: item.asset, size: size)
        }
    }
}

struct LivePhotoRepresentable: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    let isActive: Bool
    let muted: Bool

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        view.livePhoto = livePhoto
        view.isMuted = muted
        if isActive && !context.coordinator.played {
            context.coordinator.played = true
            view.startPlayback(with: .full)
        } else if !isActive {
            context.coordinator.played = false
            view.stopPlayback()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var played = false }
}

// MARK: Video

/// Plays a video when it's on screen; muted unless sound is on in Settings.
@Observable
final class VideoPlayback {
    let player = AVPlayer()
    var time: Double = 0
    var duration: Double = 0
    var isPlaying = false
    var progress: Double?
    var finished = 0
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    func load(_ asset: PHAsset) async {
        let box = Unchecked(self)
        guard let avAsset = await ImageLoader.video(for: asset, progress: { value in
            Task { @MainActor in box.value.progress = value }
        }) else { return }
        progress = nil
        let item = AVPlayerItem(asset: avAsset)
        player.replaceCurrentItem(with: item)
        duration = asset.duration
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { time in
            MainActor.assumeIsolated { box.value.time = time.seconds }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                             object: item, queue: .main) { _ in
            MainActor.assumeIsolated {
                box.value.isPlaying = false
                box.value.finished += 1
            }
        }
    }

    func play() {
        if duration > 0, time >= duration - 0.1 { player.seek(to: .zero) }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        time = seconds
    }

    func stop() {
        pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
    }
}

struct VideoContent: View {
    let item: MemoryItem
    let isActive: Bool
    let onFinished: () -> Void
    @Environment(Settings.self) private var settings
    @State private var playback = VideoPlayback()
    @State private var scrubbing = false

    var body: some View {
        ZStack {
            PhotoView(item: item)
            PlayerLayerView(player: playback.player)
            if let progress = playback.progress, progress < 1 { DownloadRing(progress: progress) }
        }
        .contentShape(Rectangle())
        .onTapGesture { playback.isPlaying ? playback.pause() : playback.play() }
        .overlay(alignment: .bottom) { controls }
        .task(id: item.id) {
            await playback.load(item.asset)
            playback.player.isMuted = !settings.soundOn
            if isActive { playback.play() }
        }
        .onChange(of: isActive) { _, active in
            if active { playback.play() } else { playback.pause() }
        }
        .onChange(of: settings.soundOn) { _, on in playback.player.isMuted = !on }
        .onChange(of: playback.finished) { onFinished() }
        .onDisappear { playback.pause() }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            RoundButton(systemImage: settings.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", onPhoto: true, size: 34) {
                settings.soundOn.toggle()
            }
            .accessibilityLabel(settings.soundOn ? "Mute" : "Sound on")
            RoundButton(systemImage: playback.isPlaying ? "pause.fill" : "play.fill", onPhoto: true, size: 34) {
                playback.isPlaying ? playback.pause() : playback.play()
            }
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
            Slider(value: Binding(get: { playback.time }, set: { playback.seek(to: $0) }),
                   in: 0...max(playback.duration, 0.1)) { editing in
                scrubbing = editing
                if editing { playback.pause() } else { playback.play() }
            }
            .tint(.white)
            Text(durationText(max(0, playback.duration - playback.time)))
                .font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 36)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.bottom, 34)
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
    }

    final class PlayerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
