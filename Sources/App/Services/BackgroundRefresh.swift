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
        let key = "lastWidgetRefresh"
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
        await writeWidget(days: Array(days.prefix(widgetDays)), counts: counts)
        await scheduleNotifications(days: Array(days.prefix(notificationDays)), counts: counts, settings: settings)
    }

    // MARK: Widget

    private static func writeWidget(days: [Date], counts: [Date: [Int: [PHAsset]]]) async {
        guard let folder = SharedStore.folder else { return }
        let calendar = Calendar.current
        var entries: [WidgetDay] = []
        var keep: Set<String> = []
        for day in days {
            let byYear = counts[day] ?? [:]
            let thisYear = calendar.component(.year, from: day)
            let years = byYear.keys.sorted(by: >)
            var entry = WidgetDay(date: day, count: byYear.values.reduce(0) { $0 + $1.count },
                                  yearsAgo: years.map { thisYear - $0 })
            // A favourite if there is one, else a photo from the most recent year.
            let photos = years.flatMap { byYear[$0] ?? [] }.filter { $0.mediaType == .image }
            if let pick = photos.first(where: \.isFavorite) ?? photos.first,
               let image = await ImageLoader.image(for: pick, size: CGSize(width: 500, height: 500)),
               let jpeg = image.jpegData(compressionQuality: 0.8) {
                let name = "day-\(day.dayKey).jpg"
                try? jpeg.write(to: folder.appending(path: name), options: .atomic)
                entry.thumbnail = name
                entry.thumbnailYearsAgo = thisYear - calendar.component(.year, from: pick.creationDate ?? day)
                keep.insert(name)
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

    // MARK: Notifications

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
        for day in days {
            let byYear = counts[day] ?? [:]
            let count = byYear.values.reduce(0) { $0 + $1.count }
            guard count > 0 else { continue }
            var when = calendar.dateComponents([.year, .month, .day], from: day)
            when.hour = settings.notificationMinute / 60
            when.minute = settings.notificationMinute % 60
            guard let fire = calendar.date(from: when), fire > .now else { continue }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "On this day")
            content.body = byYear.count == 1
                ? String(localized: "You have \(count) memories from \(yearsAgoText(calendar.component(.year, from: day) - byYear.keys.first!)).")
                : String(localized: "You have \(count) memories from \(byYear.count) different years.")
            content.sound = .default
            content.userInfo = ["url": "yearsago://today"]
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "day-\(day.dayKey)", content: content, trigger: trigger))
        }
    }
}
