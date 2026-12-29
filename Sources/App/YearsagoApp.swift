import SwiftUI
import UserNotifications

@main
struct YearsagoApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    private let notificationDelegate = NotificationDelegate()

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        BackgroundRefresh.register(model: model)
        UNUserNotificationCenter.current().delegate = notificationDelegate
        notificationDelegate.open = { url in model.handle(url: url) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.settings)
                .onOpenURL { model.handle(url: $0) }
                .task { openLaunchLink() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background:
                model.frontPhotoID = nil
                BackgroundRefresh.schedule()
            default: break
            }
        }
    }

    /// `-YALink yearsago://…` on the command line opens a screen directly
    /// (used to take screenshots).
    private func openLaunchLink() {
        guard let link = UserDefaults.standard.string(forKey: "YALink"), let url = URL(string: link) else { return }
        Task {
            while model.isLoading || model.memories == nil {
                try? await Task.sleep(for: .milliseconds(200))
            }
            model.handle(url: url)
        }
    }
}

/// Opens the app's link when a notification is tapped.
private final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    var open: (@MainActor (URL) -> Void)?

    // The completion handlers are called on the main thread: UIKit updates
    // the app's snapshot in them, and the async versions of these methods
    // finished on a background thread, which crashed the app when a
    // reminder was tapped.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let link = response.notification.request.content.userInfo["url"] as? String
        let done = Unchecked(completionHandler)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let link, let url = URL(string: link) { self.open?(url) }
                done.value()
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let done = Unchecked(completionHandler)
        DispatchQueue.main.async { done.value([.banner, .sound]) }
    }
}
