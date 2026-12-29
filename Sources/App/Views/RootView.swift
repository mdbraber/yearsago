import Photos
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.library.status {
            case .authorized, .limited:
                NavigationStack(path: $model.path) {
                    TodayView()
                        .navigationDestination(for: Route.self) { route in
                            switch route {
                            case .years(let start):
                                YearsPagerView(startYearsAgo: start, startIndex: model.pendingItemIndex,
                                               memories: model.memories)
                                    .countsAsOpeningTheDay()
                            case .settings: SettingsView()
                            }
                        }
                }
                .sheet(item: regularSheet) { sheet in
                    switch sheet {
                    case .calendar: CalendarSheet()
                    case .places: PlacesSheet()
                    case .hideFromAlbum(let item): HideAlbumSheet(item: item)
                    case .photoMap(let item): PhotoMapSheet(item: item)
                    default: EmptyView()
                    }
                }
                .fullScreenCover(item: fullScreenSheet) { sheet in
                    switch sheet {
                    case .slideshow(let start): SlideshowView(startYearsAgo: start).countsAsOpeningTheDay()
                    case .thenNow(let item): ThenNowEditor(item: item)
                    case .walkthrough: Walkthrough()
                    default: EmptyView()
                    }
                }
                .onChange(of: model.library.changeCount) { model.reload() }
                // The first time: a short tour (not when a screen is opened
                // from the command line, as the tests do).
                .task {
                    guard !UserDefaults.standard.bool(forKey: Walkthrough.seenKey),
                          UserDefaults.standard.string(forKey: "YALink") == nil else { return }
                    try? await Task.sleep(for: .milliseconds(600))
                    model.sheet = .walkthrough
                }
                .onChange(of: model.settings.filterSignature) { model.reload() }
            case .notDetermined:
                WelcomeView()
            default:
                NoAccessView()
            }
        }
        .tint(Palette.color(yearsAgo: 1))
        // A new look rebuilds every screen with its colours.
        .id(model.settings.theme)
        .preferredColorScheme(Palette.theme.alwaysDark ? .dark : nil)
    }

    /// Calendar and album choice slide up as sheets.
    private var regularSheet: Binding<Sheet?> {
        Binding {
            switch model.sheet {
            case .calendar, .hideFromAlbum, .places, .photoMap: model.sheet
            default: nil
            }
        } set: { model.sheet = $0 }
    }

    /// Slideshow and Then & Now cover the whole screen.
    private var fullScreenSheet: Binding<Sheet?> {
        Binding {
            switch model.sheet {
            case .slideshow, .thenNow, .walkthrough: model.sheet
            default: nil
            }
        } set: { model.sheet = $0 }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var wiggle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image("Mascot")
                .resizable()
                .scaledToFit()
                .frame(width: 230)
                .rotationEffect(.degrees(wiggle ? 3 : -3), anchor: .bottom)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.4).repeatForever()) { wiggle = true }
                }
                .accessibilityLabel("Ollie, the YearsAgo dog")
            VStack(spacing: 10) {
                Text("YearsAgo")
                    .font(.system(size: 40, weight: .black, design: .rounded))
                Text("See what you photographed on this day in earlier years. Your photos stay on your iPhone: no account, nothing uploaded.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 32)
            }
            Spacer()
            BigButton(title: "Show my photos") {
                Task {
                    await model.library.requestAccess()
                    model.reload()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
    }
}

struct NoAccessView: View {
    var body: some View {
        ContentUnavailableView {
            Label("YearsAgo can't see your photos", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Allow access to your photos in Settings to look back at earlier years.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
        }
        .background(Palette.paper)
    }
}
