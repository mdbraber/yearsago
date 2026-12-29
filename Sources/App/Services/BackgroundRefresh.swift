import BackgroundTasks
import Photos
import UIKit
import UserNotifications
import WidgetKit

/// Keeps the widget and the daily notifications up to date, when the app
/// runs and once a day in the background.
enum BackgroundRefresh {
    static var taskID: String { (Bundle.main.bundleIdentifier ?? "org.yearsago.app") + ".refresh" }
    /// How many days ahead the widget and notifications are prepared.
    static let widgetDays = 7
    static let notificationDays = 30

    /// The model the background task uses; set when the app starts.
    private static weak var model: AppModel?

    static func register(model: AppModel) {
        self.model = model
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            schedule()
            let work = Task { @MainActor in
                if let model = BackgroundRefresh.model {
                    await refresh(library: model.library, settings: model.settings)
                }
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Asks iOS to wake the app early tomorrow.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        let tomorrow = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        request.earliestBeginDate = tomorrow.addingTimeInterval(3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// After loading today: at most once a day (settings changes and the
    /// background task refresh too).
    static func updateWidgetAndNotifications(model: AppModel, force: Bool = false) {
        let today = Date.now.dayKey
        // A new key when the widget's data changes shape, so it is written
        // again right after an update instead of tomorrow.
        let key = "lastWidgetRefresh4"
        guard force || UserDefaults.standard.string(forKey: key) != today else { return }
        UserDefaults.standard.set(today, forKey: key)
        Task { await refresh(library: model.library, settings: model.settings) }
    }

    static func refresh(library: PhotoLibrary, settings: Settings) async {
        guard library.hasAccess else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = (0..<max(widgetDays, notificationDays)).compactMap {
            calendar.date(byAdding: .day, value: $0, to: today)
        }
        #if DEBUG
        let clock = ContinuousClock(); let t0 = clock.now
        #endif
        // In the background: looking up a month of days takes seconds and
        // used to freeze the screen right after the photos appeared.
        let counts = await PhotoQuery(settings: settings).counts(for: days).value
        #if DEBUG
        print("YA widget/reminder counts for \(days.count) days: \(clock.now - t0) (in the background)")
        #endif
        // Days in the coming week without memories show the same week in
        // earlier years, as the app itself does.
        let emptyDays = days.prefix(widgetDays).filter { (counts[$0] ?? [:]).isEmpty }
        let week = emptyDays.isEmpty ? [:] : await PhotoQuery(settings: settings).counts(for: Array(emptyDays), spreadDays: 3).value
        await writeWidget(days: days, counts: counts, week: week)
        await scheduleNotifications(days: Array(days.prefix(notificationDays)), counts: counts, settings: settings)
    }

    // MARK: Widget

    /// Photos per day the widget rotates through.
    private static let widgetPhotos = 6

    /// Counts for every day (the widget says when the next memories are);
    /// photos for the coming week.
    private static func writeWidget(days: [Date], counts: [Date: [Int: [PHAsset]]],
                                    week: [Date: [Int: [PHAsset]]]) async {
        guard let folder = SharedStore.folder else { return }
        let calendar = Calendar.current
        var entries: [WidgetDay] = []
        var keep: Set<String> = []
        for (index, day) in days.enumerated() {
            let byYear = counts[day] ?? [:]
            let thisYear = calendar.component(.year, from: day)
            var entry = WidgetDay(date: day, count: byYear.values.reduce(0) { $0 + $1.count },
                                  yearsAgo: byYear.keys.sorted(by: >).map { thisYear - $0 })
            if index < widgetDays {
                var source = byYear
                if source.isEmpty, let sameWeek = week[day], !sameWeek.isEmpty {
                    source = sameWeek
                    entry.isWeek = true
                }
                var photos: [WidgetPhoto] = []
                for (n, asset) in pickPhotos(source).enumerated() {
                    guard let image = await ImageLoader.image(for: asset, size: CGSize(width: 420, height: 420)),
                          let jpeg = image.jpegData(compressionQuality: 0.8) else { continue }
                    let name = "day-\(day.dayKey)-\(n).jpg"
                    try? jpeg.write(to: folder.appending(path: name), options: .atomic)
                    keep.insert(name)
                    let year = calendar.component(.year, from: asset.creationDate ?? day)
                    var place: String?
                    if let location = asset.location { place = await PlaceNames.cityName(at: location) }
                    photos.append(WidgetPhoto(file: name, id: asset.localIdentifier, yearsAgo: thisYear - year, place: place))
                }
                if !photos.isEmpty { entry.photos = photos }
            }
            entries.append(entry)
        }
        // Remove pictures for days that have passed.
        if let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path()) {
            for file in files where file.hasPrefix("day-") && !keep.contains(file) {
                try? FileManager.default.removeItem(at: folder.appending(path: file))
            }
        }
        SharedStore.save(WidgetSnapshot(days: entries, updated: .now))
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Up to `widgetPhotos` photos, one year after another (newest first),
    /// favourites first within a year; no videos and no known documents.
    private static func pickPhotos(_ byYear: [Int: [PHAsset]]) -> [PHAsset] {
        var queues = byYear.keys.sorted(by: >).map { year in
            (byYear[year] ?? [])
                .filter { $0.mediaType == .image && !ImageAnalysis.isKnownDocument($0.localIdentifier) }
                .sorted { $0.isFavorite && !$1.isFavorite }
        }
        var picks: [PHAsset] = []
        while picks.count < widgetPhotos, queues.contains(where: { !$0.isEmpty }) {
            for i in queues.indices where !queues[i].isEmpty && picks.count < widgetPhotos {
                picks.append(queues[i].removeFirst())
            }
        }
        return picks
    }

    // MARK: Notifications

    /// "You have 12 memories from 3 different years.", or without the
    /// number when it isn't known yet.
    static func reminderText(count: Int?, yearsAgo: [Int]) -> String {
        if yearsAgo.count == 1 {
            let when = yearsAgoText(yearsAgo[0])
            switch count {
            case 1?: return String(localized: "You have 1 memory from \(when).")
            case let count?: return String(localized: "You have \(count) memories from \(when).")
            case nil: return String(localized: "You have memories from \(when).")
            }
        }
        if let count { return String(localized: "You have \(count) memories from \(yearsAgo.count) different years.") }
        return String(localized: "You have memories from \(yearsAgo.count) different years.")
    }

    static func requestNotificationPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// One notification at the chosen time on each coming day that has
    /// memories; none on days without.
    private static func scheduleNotifications(days: [Date], counts: [Date: [Int: [PHAsset]]], settings: Settings) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("day-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard settings.notificationsOn else { return }

        let calendar = Calendar.current
        let cache = DayCache()
        for (index, day) in days.enumerated() {
            let byYear = counts[day] ?? [:]
            guard byYear.values.contains(where: { !$0.isEmpty }) else { continue }
            var when = calendar.dateComponents([.year, .month, .day], from: day)
            when.hour = settings.notificationMinute / 60
            when.minute = settings.notificationMinute % 60
            guard let fire = calendar.date(from: when), fire > .now else { continue }

            // Today and tomorrow: counted as the start screen counts them
            // (documents left out, similar shots as one). Later days get
            // that count when they're rescheduled; until then no number,
            // so the reminder never says something the app doesn't show.
            var count: Int?
            var yearsAgo = byYear.keys.sorted(by: >).map { calendar.component(.year, from: day) - $0 }
            if index < 2, let groups = await DayRefiner.groups(day: day, byYear: byYear, settings: settings, cache: cache) {
                guard !groups.isEmpty else { continue }
                count = groups.reduce(0) { $0 + $1.items.count }
                yearsAgo = groups.map(\.yearsAgo)
            }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "On this day")
            content.body = Self.reminderText(count: count, yearsAgo: yearsAgo)
            content.sound = .default
            content.userInfo = ["url": "yearsago://today"]
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "day-\(day.dayKey)", content: content, trigger: trigger))
        }
    }
}
