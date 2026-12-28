import Photos
import SwiftUI
import UniformTypeIdentifiers

/// The big coloured share button: the original, or a story-sized card.
struct ShareButton: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @State private var shareItems: ShareItems?
    @State private var cardPreview: CardPreview?
    @State private var preparing = false

    var body: some View {
        Menu {
            Button {
                prepare { try await originalFile() }
            } label: {
                Label(item.kind == .video ? "Share video" : "Share photo",
                      systemImage: item.kind == .video ? "video" : "photo")
            }
            if item.kind != .video {
                Button {
                    showCardPreview()
                } label: { Label("Share as a card", systemImage: "rectangle.portrait.on.rectangle.portrait") }
            }
        } label: {
            ZStack {
                if preparing {
                    ProgressView().tint(Palette.onYear)
                } else {
                    Image(systemName: "arrowshape.turn.up.right.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Palette.onYear)
                }
            }
            .frame(width: 60, height: 60)
            .themedCircle(Palette.fill(yearsAgo: yearsAgo))
        }
        .accessibilityLabel("Share")
        .sheet(item: $cardPreview) { preview in
            CardPreviewSheet(preview: preview)
        }
        .sheet(item: $shareItems) { items in
            ActivityView(items: items.urls).presentationDetents([.medium, .large])
        }
    }

    private var yearsAgo: Int {
        Calendar.current.component(.year, from: model.date) - Calendar.current.component(.year, from: item.date)
    }

    private func prepare(_ make: @escaping () async throws -> URL) {
        preparing = true
        Task {
            defer { preparing = false }
            if let url = try? await make() { shareItems = ShareItems(urls: [url]) }
        }
    }

    private func originalFile() async throws -> URL {
        if item.kind == .video { return try await ImageLoader.exportVideo(item.asset) }
        guard let (data, type) = await ImageLoader.data(for: item.asset) else { throw CocoaError(.fileReadUnknown) }
        let ext = type.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
        let url = FileManager.default.temporaryDirectory.appending(path: "YearsAgo-\(item.date.dayKey).\(ext)")
        try data.write(to: url, options: .atomic)
        return url
    }

    private func showCardPreview() {
        preparing = true
        Task {
            defer { preparing = false }
            guard let image = await ImageLoader.image(for: item.asset, size: CGSize(width: 1400, height: 1400)) else { return }
            cardPreview = CardPreview(image: image, yearsAgo: yearsAgo, date: item.date,
                                      place: model.places.name(for: item))
        }
    }
}

struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Renders a SwiftUI view to a PNG file in the temporary folder.
func renderPNG<V: View>(_ view: V, size: CGSize, name: String) throws -> URL {
    let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    renderer.scale = 1
    guard let image = renderer.uiImage, let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
    let url = FileManager.default.temporaryDirectory.appending(path: name + ".png")
    try data.write(to: url, options: .atomic)
    return url
}

/// What the heading on the share card says.
enum CardHeading: String, CaseIterable, Identifiable {
    case dateAndYearsAgo, todayAndYearsAgo, date, yearsAgo, none
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .dateAndYearsAgo: "Date and years ago"
        case .todayAndYearsAgo: "Today and years ago"
        case .date: "Date"
        case .yearsAgo: "Years ago"
        case .none: "No heading"
        }
    }
}

/// Where the personal message goes on the share card.
enum MessagePlacement: String, CaseIterable, Identifiable {
    case top, onPhoto, belowPhoto
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .top: "Above the photo"
        case .onPhoto: "On the photo"
        case .belowPhoto: "Below the photo"
        }
    }
}

/// A 9:16 card for stories: the photo as a print with "5 years ago today",
/// and, if chosen, the place, a personal note and a yearsago.org footer.
struct StoryCard: View {
    let image: UIImage
    let yearsAgo: Int
    let date: Date
    let place: String?
    var note: String = ""
    var notePlacement: MessagePlacement = .top
    var heading: CardHeading = .dateAndYearsAgo
    var showFooter = true

    private var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A message above or below the print makes the photo a little smaller.
    private var noteTakesRoom: Bool { !trimmedNote.isEmpty && notePlacement != .onPhoto }

    var body: some View {
        ZStack {
            Image(uiImage: image).resizable().scaledToFill()
                .blur(radius: 60).overlay(Color.black.opacity(0.2))
                .frame(width: 1080, height: 1920).clipped()
            VStack(spacing: noteTakesRoom ? 54 : 70) {
                if heading != .none { headingBox }

                if !trimmedNote.isEmpty, notePlacement == .top { noteText }

                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 820, height: noteTakesRoom ? 860 : 980).clipped()
                    .overlay(alignment: .bottom) {
                        if !trimmedNote.isEmpty, notePlacement == .onPhoto {
                            noteText
                                .padding(.horizontal, 40).padding(.top, 120).padding(.bottom, 44)
                                .frame(width: 820)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.55)],
                                                           startPoint: .top, endPoint: .bottom))
                        }
                    }
                    .padding(28).padding(.bottom, place == nil ? 28 : 90)
                    .background(Color.white)
                    .overlay(alignment: .bottom) {
                        // The place, centred under the photo on the print.
                        if let place {
                            Label(place, systemImage: "mappin")
                                .font(.system(size: 36, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color(hex: 0x1E1A2B).opacity(0.75))
                                .lineLimit(1)
                                .frame(maxWidth: 800)
                                .padding(.bottom, 26)
                        }
                    }
                    .shadow(color: .black.opacity(0.3), radius: 40, y: 20)

                if !trimmedNote.isEmpty, notePlacement == .belowPhoto { noteText }

                if showFooter {
                    Text(verbatim: "yearsago.org")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
    }

    /// "28 December 2016" (or "Today") over "10 years ago", or one of them.
    private var headingBox: some View {
        let dateText = date.formatted(.dateTime.day().month(.wide).year())
        return VStack(spacing: 6) {
            switch heading {
            case .dateAndYearsAgo, .todayAndYearsAgo:
                Text(verbatim: heading == .todayAndYearsAgo ? String(localized: "Today") : dateText)
                    .font(.system(size: 72, weight: .black, design: .rounded))
                Text(verbatim: yearsAgoText(yearsAgo))
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .opacity(0.92)
            case .date:
                Text(verbatim: dateText)
                    .font(.system(size: 72, weight: .black, design: .rounded))
            case .yearsAgo, .none:
                Text(verbatim: yearsAgoText(yearsAgo))
                    .font(.system(size: 72, weight: .black, design: .rounded))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(Palette.onYear)
        .padding(.horizontal, 60).padding(.vertical, 30)
        .background(Palette.fill(yearsAgo: yearsAgo), in: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 50, style: .continuous))
        .background(RoundedRectangle(cornerRadius: Palette.outlined ? 0 : 50, style: .continuous).fill(.black.opacity(0.2)).offset(y: 14))
        .frame(maxWidth: 960)
    }

    private var noteText: some View {
        Text(trimmedNote)
            .font(.system(size: 46, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.6)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            .frame(maxWidth: 900)
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct CardPreview: Identifiable {
    let id = UUID()
    let image: UIImage
    let yearsAgo: Int
    let date: Date
    let place: String?
}

/// Shows the card ("5 years ago today") before sharing it, with options for
/// the place, a personal note and the yearsago.org footer.
struct CardPreviewSheet: View {
    let preview: CardPreview
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardShowsFooter") private var showFooter = true
    @AppStorage("cardShowsPlace") private var showPlace = true
    @AppStorage("cardMessagePlacement") private var notePlacement = MessagePlacement.top
    @AppStorage("cardHeading") private var heading = CardHeading.dateAndYearsAgo
    @State private var note = ""
    @State private var shareItems: ShareItems?
    @State private var saved = false
    @FocusState private var writing: Bool

    private var card: StoryCard {
        StoryCard(image: preview.image, yearsAgo: preview.yearsAgo, date: preview.date,
                  place: showPlace ? preview.place : nil, note: note, notePlacement: notePlacement, heading: heading, showFooter: showFooter)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GeometryReader { geo in
                    let scale = min(geo.size.width / 1080, geo.size.height / 1920)
                    card
                        .frame(width: 1080, height: 1920)
                        .scaleEffect(scale)
                        .frame(width: 1080 * scale, height: 1920 * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(.snappy, value: showFooter)
                        .animation(.snappy, value: showPlace)
                        .animation(.snappy, value: notePlacement)
                        .animation(.snappy, value: heading)
                }
                .onTapGesture { writing = false }

                HStack(spacing: 10) {
                    TextField("Message", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($writing)
                        .submitLabel(.done)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .themedBox(AnyShapeStyle(Palette.card), cornerRadius: 14)
                        .onChange(of: note) { _, new in
                            if new.contains("\n") { note = new.replacingOccurrences(of: "\n", with: ""); writing = false }
                        }
                    // What else goes on the card.
                    Menu {
                        Picker(selection: $heading) {
                            ForEach(CardHeading.allCases) { Text($0.title).tag($0) }
                        } label: {
                            Label("Heading", systemImage: "textformat.size")
                        }
                        .pickerStyle(.menu)
                        if preview.place != nil {
                            Toggle(isOn: $showPlace) { Label("Location", systemImage: "mappin") }
                        }
                        Toggle(isOn: $showFooter) { Label("yearsago.org", systemImage: "link") }
                        Picker(selection: $notePlacement) {
                            ForEach(MessagePlacement.allCases) { Text($0.title).tag($0) }
                        } label: {
                            Label("Message", systemImage: "text.bubble")
                        }
                        .pickerStyle(.menu)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 46, height: 46)
                            .themedBox(AnyShapeStyle(Palette.card), cornerRadius: 14)
                    }
                    .accessibilityLabel("Card options")
                }
                .padding(.horizontal, 20)

                HStack(spacing: 12) {
                    Button {
                        Task {
                            if let url = try? renderPNG(card, size: CGSize(width: 1080, height: 1920), name: "YearsAgo-card"),
                               let data = try? Data(contentsOf: url),
                               (try? await LibraryWriter.saveToThenNowAlbum(photos: [data], videos: [])) != nil {
                                saved = true
                            }
                        }
                    } label: {
                        Label(saved ? "Saved" : "Save", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .themedBox(AnyShapeStyle(Palette.card), cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(saved)
                    Button {
                        if let url = try? renderPNG(card, size: CGSize(width: 1080, height: 1920), name: "YearsAgo-card") {
                            shareItems = ShareItems(urls: [url])
                        }
                    } label: {
                        Label("Share", systemImage: "arrowshape.turn.up.right.fill")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(Palette.onYear)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .themedBox(Palette.fill(yearsAgo: preview.yearsAgo), cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 12)
            .foregroundStyle(Palette.ink)
            .background(Palette.paper)
            .navigationTitle(yearsAgoText(preview.yearsAgo))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(item: $shareItems) { ActivityView(items: $0.urls).presentationDetents([.medium, .large]) }
            .sensoryFeedback(.success, trigger: saved)
            // A changed card can be saved again.
            .onChange(of: note) { saved = false }
            .onChange(of: showFooter) { saved = false }
            .onChange(of: showPlace) { saved = false }
            .onChange(of: notePlacement) { saved = false }
            .onChange(of: heading) { saved = false }
        }
    }
}

