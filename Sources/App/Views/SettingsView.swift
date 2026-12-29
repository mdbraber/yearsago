import Photos
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Settings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Look") {
                ThemePicker(selection: $settings.theme)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section("App icon") {
                AppIconPicker()
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section {
                Toggle("Notify me on days with memories", isOn: $settings.notificationsOn)
                    .onChange(of: settings.notificationsOn) { _, on in
                        Task {
                            if on, await !BackgroundRefresh.requestNotificationPermission() {
                                settings.notificationsOn = false
                            }
                            BackgroundRefresh.updateWidgetAndNotifications(model: model, force: true)
                        }
                    }
                if settings.notificationsOn {
                    DatePicker("Time", selection: notificationTime, displayedComponents: .hourAndMinute)
                        .onChange(of: settings.notificationMinute) {
                            BackgroundRefresh.updateWidgetAndNotifications(model: model, force: true)
                        }
                }
            } header: {
                Text("Daily reminder")
            } footer: {
                Text("No notification on days without photos from earlier years.")
            }

            Section("Videos") {
                Toggle("Play with sound", isOn: $settings.soundOn)
            }

            Section {
                Toggle("Also add to an album", isOn: $settings.favouritesAlbum)
            } header: {
                Text("Favourites")
            } footer: {
                Text("The heart marks a photo as a favourite in Apple Photos, on all your devices. With this on, favourites also go into a “\(LibraryWriter.favouritesAlbumTitle)” album.")
            }

            Section {
                Toggle("Skip screenshots and screen recordings", isOn: $settings.skipScreenshots)
                Toggle("Skip photos of documents and receipts", isOn: $settings.skipDocuments)
                Toggle("Show one of a series of similar photos", isOn: $settings.collapseSimilar)
                Toggle("Include shared albums", isOn: $settings.includeSharedAlbums)
            } header: {
                Text("Which photos")
            } footer: {
                Text("Photos are checked on your iPhone. Nothing is uploaded.")
            }

            Section {
                Toggle("Open photos with a shortcut", isOn: $settings.openWithShortcut)
                Link("Get the shortcut", destination: PhotosLink.shortcutLink)
            } header: {
                Text("Open Photos")
            } footer: {
                Text("iOS doesn't let apps open one photo in Photos. With this on, “Open Photos” runs your shortcut named “\(PhotosLink.shortcutName)”, which opens the exact photo. Without it, Photos opens where you left it.")
            }

            Section("Hidden") {
                NavigationLink {
                    HiddenItemsView()
                } label: {
                    LabeledContent("Hidden photos, days and albums", value: "\(hiddenCount)")
                }
            }

            Section {
                LabeledContent("Access", value: accessText)
                if model.library.status == .limited {
                    Button("Choose photos") { presentLimitedPicker() }
                }
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } header: {
                Text("Photo access")
            }

            Section {
                Button("Show the walkthrough") { model.sheet = .walkthrough }
            } header: {
                Text("Help")
            }

            Section {
                Text("YearsAgo has no account and no servers. Your photos and everything it learns about them stay on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Link("yearsago.org", destination: URL(string: "https://yearsago.org")!)
            } header: {
                Text("Privacy")
            }
        }
        .navigationTitle("Settings")
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
    }

    private var hiddenCount: Int {
        settings.hiddenAssets.count + settings.hiddenDays.count + settings.hiddenAlbums.count
    }

    private var accessText: String {
        switch model.library.status {
        case .authorized: String(localized: "All photos")
        case .limited: String(localized: "Selected photos")
        default: String(localized: "None")
        }
    }

    private var notificationTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: settings.notificationMinute / 60,
                                  minute: settings.notificationMinute % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.notificationMinute = (c.hour ?? 9) * 60 + (c.minute ?? 0)
        }
    }

    private func presentLimitedPicker() {
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in
            Task { @MainActor in model.reload() }
        }
    }
}

/// Everything the user hid, to show it again.
struct HiddenItemsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Settings.self) private var settings

    var body: some View {
        List {
            if settings.hiddenAssets.isEmpty && settings.hiddenDays.isEmpty && settings.hiddenAlbums.isEmpty {
                Text("Nothing is hidden.").foregroundStyle(.secondary)
            }
            if !settings.hiddenAssets.isEmpty {
                Section("Photos and videos") {
                    ForEach(settings.hiddenAssets.sorted(), id: \.self) { id in
                        HStack(spacing: 12) {
                            if let asset = model.library.asset(id: id) {
                                AssetThumbnail(asset: asset, size: CGSize(width: 50, height: 50))
                                    .frame(width: 50, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Text(asset.creationDate?.formatted(date: .long, time: .shortened) ?? "")
                            } else {
                                Text("Deleted photo").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Show") { settings.hiddenAssets.remove(id) }
                        }
                    }
                }
            }
            if !settings.hiddenDays.isEmpty {
                Section("Days") {
                    ForEach(settings.hiddenDays.sorted(by: >), id: \.self) { key in
                        HStack {
                            Text(Date.fromDayKey(key)?.formatted(date: .complete, time: .omitted) ?? key)
                            Spacer()
                            Button("Show") { settings.hiddenDays.remove(key) }
                        }
                    }
                }
            }
            if !settings.hiddenAlbums.isEmpty {
                Section("Albums") {
                    ForEach(settings.hiddenAlbums.sorted(), id: \.self) { id in
                        HStack {
                            Text(model.library.album(id: id)?.localizedTitle ?? String(localized: "Deleted album"))
                            Spacer()
                            Button("Show") { settings.hiddenAlbums.remove(id) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Hidden")
        .buttonStyle(.borderless)
    }
}

/// The four looks side by side, each as a small preview.
struct ThemePicker: View {
    @Binding var selection: ThemeKind

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ThemeKind.allCases) { kind in
                Button {
                    withAnimation(.snappy) { selection = kind }
                } label: {
                    VStack(spacing: 6) {
                        ThemePreview(theme: .of(kind))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(selection == kind ? Palette.ink : .clear, lineWidth: 2.5)
                                    .padding(-4)
                            )
                        Text(kind.name)
                            .font(.system(size: 11, weight: selection == kind ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(kind.name)
                .accessibilityAddTraits(selection == kind ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// A tiny start screen in a look: background, three year tiles and the button.
struct ThemePreview: View {
    let theme: Theme

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    tile(theme.years[i])
                }
            }
            RoundedRectangle(cornerRadius: theme.outlined ? 0 : 5, style: .continuous)
                .fill(fill(theme.accent))
                .frame(height: 12)
                .overlay {
                    if theme.outlined {
                        Rectangle().stroke(Color(hex: 0x111111), lineWidth: 1.5)
                    }
                }
        }
        .padding(8)
        .frame(height: 74)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, theme.alwaysDark ? .dark : .light)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.black.opacity(0.08)))
    }

    private func tile(_ colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: theme.outlined ? 0 : 5, style: .continuous)
            .fill(fill(colors))
            .frame(height: 30)
            .overlay {
                if theme.outlined {
                    Rectangle().stroke(Color(hex: 0x111111), lineWidth: 1.5)
                }
            }
    }

    private func fill(_ colors: [Color]) -> AnyShapeStyle {
        colors.count == 1
            ? AnyShapeStyle(colors[0])
            : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// Chooses the app icon: the simple prints with landscapes (the default),
/// Ollie and his puppy self in the prints, or Ollie on green.
struct AppIconPicker: View {
    /// nil is the main icon.
    @State private var current = UIApplication.shared.alternateIconName

    private let options: [(name: String?, title: LocalizedStringKey, preview: String)] = [
        (nil, "Prints", "IconPreviewSimple"),
        ("AppIcon-Prints", "Ollie prints", "IconPreviewPrints"),
        ("AppIcon-Ollie", "Ollie", "IconPreviewOllie"),
    ]

    var body: some View {
        HStack(spacing: 24) {
            ForEach(options, id: \.preview) { option in
                Button {
                    let name = option.name
                    Task {
                        try? await UIApplication.shared.setAlternateIconName(name)
                        current = UIApplication.shared.alternateIconName
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(option.preview)
                            .resizable()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .stroke(current == option.name ? Palette.ink : .clear, lineWidth: 2.5)
                                    .padding(-4)
                            )
                        Text(option.title)
                            .font(.system(size: 12, weight: current == option.name ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(Palette.ink)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(current == option.name ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}
