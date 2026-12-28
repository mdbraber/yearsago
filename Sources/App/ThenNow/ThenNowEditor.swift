import AVFoundation
import PhotosUI
import SwiftUI

/// Then & Now: share the old photo on its own, or retake it with the camera
/// (or pick a photo from the library) and combine the two.
struct ThenNowEditor: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var then: UIImage?
    @State private var now: UIImage?
    @State private var thenOnly = false
    @State private var layout: ThenNowLayout = .split
    @State private var colorIndex = 0
    @State private var mirrored = false
    @State private var flash: AVCaptureDevice.FlashMode = .auto
    @State private var camera = CameraController()
    @State private var cameraAllowed = true
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    @State private var saved = false
    @State private var failed = false
    @State private var shareItems: ShareItems?
    @State private var shutter = 0
    /// Which part of the old photo shows (dragged in the preview).
    @State private var thenPan = CGPoint(x: 0.5, y: 0.5)

    private var yearsAgo: Int {
        Calendar.current.component(.year, from: model.date) - Calendar.current.component(.year, from: item.date)
    }
    private var hasCamera: Bool { CameraController.isAvailable && cameraAllowed }
    /// Something to share: the old photo alone, or both photos.
    private var canShare: Bool { then != nil && (thenOnly || now != nil) }

    var body: some View {
        VStack(spacing: 18) {
            topBar
            Spacer(minLength: 0)
            if let then {
                preview(then)
                    .padding(.horizontal, 16)
            } else {
                ProgressView().tint(.white)
            }
            if !thenOnly { cameraBar }
            Spacer(minLength: 0)
            bottomBar
        }
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [Color(hex: 0x2A2630), Color(hex: 0x15131A)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .task { await load() }
        .onChange(of: thenOnly) { _, only in
            if only { camera.stop() } else if hasCamera && now == nil { camera.start() }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    withAnimation(.snappy) { now = image }
                    camera.stop()
                }
                picked = nil
            }
        }
        .onDisappear { camera.stop() }
        .sheet(item: $shareItems) { ActivityView(items: $0.urls).presentationDetents([.medium, .large]) }
        .alert("Couldn't save to Photos", isPresented: $failed) { Button("OK") {} }
        .sensoryFeedback(.impact(weight: .heavy), trigger: shutter)
        .sensoryFeedback(.success, trigger: saved)
        .preferredColorScheme(.dark)
    }

    // MARK: Parts

    private var topBar: some View {
        ZStack {
            Picker("Mode", selection: $thenOnly) {
                Text("Then").tag(true)
                Text("Then & Now").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            HStack {
                Spacer()
                RoundButton(systemImage: "xmark", onPhoto: true) { dismiss() }
                    .accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func preview(_ then: UIImage) -> some View {
        let size = ThenNowCard.size(thenOnly: thenOnly, layout: layout)
        return TimelineView(.animation(paused: thenOnly || layout != .wipe || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ThenNowCard(then: then, now: nowContent, thenOnly: thenOnly, layout: layout, yearsAgo: yearsAgo,
                        colorIndex: colorIndex, mirrored: mirrored,
                        wipe: layout == .wipe && !reduceMotion ? WipeTiming.progress(at: t.truncatingRemainder(dividingBy: WipeTiming.total)) : 0.5,
                        thenPan: thenPan, onPanThen: { thenPan = $0 })
        }
        .aspectRatio(size, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
        .animation(.snappy, value: thenOnly)
        .animation(.snappy, value: layout)
    }

    private var nowContent: NowContent {
        if let now { return .photo(now) }
        return hasCamera ? .camera(camera.session) : .empty
    }

    /// Mirror, switch camera, shutter, flash, and picking from the library.
    private var cameraBar: some View {
        HStack(spacing: 22) {
            Button { mirrored.toggle() } label: { Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                .accessibilityLabel("Mirror the new photo")
            Button { camera.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                .disabled(!hasCamera || now != nil)
                .accessibilityLabel("Switch camera")
            Button { takeOrRetake() } label: {
                Circle()
                    .fill(now == nil ? AnyShapeStyle(Palette.fill(yearsAgo: yearsAgo)) : AnyShapeStyle(Color.white.opacity(0.25)))
                    .frame(width: 58, height: 58)
                    .padding(5)
                    .overlay(Circle().stroke(.white, lineWidth: 4))
                    .overlay { if now != nil { Image(systemName: "arrow.counterclockwise").font(.system(size: 22, weight: .bold)) } }
            }
            .disabled(!hasCamera)
            .accessibilityLabel(now == nil ? "Take photo" : "Retake")
            Button { flash = flash == .auto ? .on : (flash == .on ? .off : .auto) } label: {
                Image(systemName: flash == .off ? "bolt.slash" : (flash == .on ? "bolt.fill" : "bolt.badge.automatic"))
            }
            .disabled(!hasCamera || now != nil)
            .accessibilityLabel("Flash")
            PhotosPicker(selection: $picked, matching: .images) {
                Image(systemName: "photo.on.rectangle")
            }
            .accessibilityLabel("Choose the new photo from your library")
        }
        .font(.system(size: 22, weight: .semibold))
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .background(.white.opacity(0.1), in: Capsule())
    }

    private var bottomBar: some View {
        HStack(alignment: .top, spacing: 18) {
            tool(thenOnly ? "Then" : String(localized: "Layout"),
                 systemImage: layout.systemImage, disabled: thenOnly) {
                withAnimation(.snappy) { layout = layout.next }
            }
            tool(String(localized: "Colour"), systemImage: "paintpalette") {
                withAnimation(.snappy) { colorIndex = (colorIndex + 1) % Palette.theme.years.count }
            }
            tool(saved ? String(localized: "Saved") : String(localized: "Save"),
                 systemImage: saved ? "checkmark" : "square.and.arrow.down", disabled: !canShare || busy || saved) {
                Task { await save() }
            }
            Spacer()
            Button { Task { await share() } } label: {
                VStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.right.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Palette.onYear)
                        .frame(width: 64, height: 64)
                        .themedCircle(Palette.fill(yearsAgo: yearsAgo))
                    Text("Share").font(.system(size: 12, weight: .bold, design: .rounded))
                }
            }
            .buttonStyle(.plain)
            .disabled(!canShare || busy)
            .opacity(canShare ? 1 : 0.4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .overlay { if busy { ProgressView() } }
    }

    private func tool(_ title: String, systemImage: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 54, height: 54)
                    .background(Circle().stroke(.white.opacity(0.35), lineWidth: 1.5))
                Text(title).font(.system(size: 12, weight: .bold, design: .rounded))
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    // MARK: Actions

    private func load() async {
        then = await ImageLoader.image(for: item.asset, size: CGSize(width: 2000, height: 2000))
        colorIndex = (max(yearsAgo, 1) - 1) % Palette.theme.years.count
        #if DEBUG
        if let demo = model.demoNowItem {
            model.demoNowItem = nil
            now = await ImageLoader.image(for: demo.asset, size: CGSize(width: 2000, height: 2000))
        }
        #endif
        guard CameraController.isAvailable, now == nil else { return }
        cameraAllowed = await CameraController.requestAccess()
        if cameraAllowed && !thenOnly { camera.start() }
    }

    private func takeOrRetake() {
        if now != nil {
            withAnimation(.snappy) { now = nil }
            camera.start()
            return
        }
        shutter += 1
        Task {
            if let data = await camera.capture(flash: camera.hasFlash ? flash : .off), let image = UIImage(data: data) {
                withAnimation(.snappy) { now = image }
                camera.stop()
            }
        }
    }

    /// The finished card (or wipe video) as a file.
    private func export() async throws -> URL {
        guard let then else { throw CocoaError(.fileReadUnknown) }
        let size = ThenNowCard.size(thenOnly: thenOnly, layout: layout)
        let name = "YearsAgo-\(item.date.dayKey)"
        if !thenOnly, layout == .wipe, let now {
            let frame = { (p: Double) -> CGImage? in
                let r = ImageRenderer(content: ThenNowCard(then: then, now: .photo(now), layout: .wipe, yearsAgo: yearsAgo,
                                                           colorIndex: colorIndex, mirrored: mirrored, wipe: p, hideDivider: true,
                                                           thenPan: thenPan)
                    .frame(width: size.width, height: size.height))
                r.scale = 1
                return r.cgImage
            }
            guard let a = frame(0), let b = frame(1) else { throw CocoaError(.fileWriteUnknown) }
            let url = FileManager.default.temporaryDirectory.appending(path: name + ".mp4")
            try await WipeVideoMaker.make(then: Unchecked(a), now: Unchecked(b), size: size, to: url)
            return url
        }
        let card = ThenNowCard(then: then, now: now.map(NowContent.photo) ?? .empty, thenOnly: thenOnly, layout: layout,
                               yearsAgo: yearsAgo, colorIndex: colorIndex, mirrored: mirrored, thenPan: thenPan)
        return try renderPNG(card, size: size, name: name)
    }

    private func share() async {
        busy = true
        defer { busy = false }
        if let url = try? await export() { shareItems = ShareItems(urls: [url]) }
    }

    /// Saves the card (and the new photo itself) to the "YearsAgo" album.
    private func save() async {
        busy = true
        defer { busy = false }
        do {
            let url = try await export()
            var photos: [Data] = []
            var videos: [URL] = []
            if url.pathExtension == "mp4" { videos.append(url) } else { photos.append(try Data(contentsOf: url)) }
            if !thenOnly, let now, let data = now.jpegData(compressionQuality: 0.92) { photos.append(data) }
            try await LibraryWriter.saveToThenNowAlbum(photos: photos, videos: videos)
            saved = true
        } catch {
            failed = true
        }
    }
}
