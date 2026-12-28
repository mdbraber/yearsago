import Foundation
import Observation

/// The user's choices, kept in UserDefaults.
@Observable
final class Settings {
    private let defaults: UserDefaults

    /// The app's look.
    var theme: ThemeKind {
        didSet {
            ThemeKind.stored = theme
            Palette.theme = .of(theme)
        }
    }

    /// Videos and Live Photos play with sound.
    var soundOn: Bool { didSet { defaults.set(soundOn, forKey: "soundOn") } }
    /// Live Photos play their clip; off shows them as still photos.
    var livePhotosOn: Bool { didSet { defaults.set(livePhotosOn, forKey: "livePhotosOn") } }
    /// Favourites are also added to a "YearsAgo favourites" album.
    var favouritesAlbum: Bool { didSet { defaults.set(favouritesAlbum, forKey: "favouritesAlbum") } }
    /// Include photos from iCloud shared albums.
    var includeSharedAlbums: Bool { didSet { defaults.set(includeSharedAlbums, forKey: "includeSharedAlbums") } }
    /// Leave out screenshots and screen recordings.
    var skipScreenshots: Bool { didSet { defaults.set(skipScreenshots, forKey: "skipScreenshots") } }
    /// Leave out photos of documents, receipts and the like.
    var skipDocuments: Bool { didSet { defaults.set(skipDocuments, forKey: "skipDocuments") } }
    /// Show one photo of a series of near-identical shots.
    var collapseSimilar: Bool { didSet { defaults.set(collapseSimilar, forKey: "collapseSimilar") } }

    /// "Open Photos" runs the user's "Open in Photos" shortcut, which opens
    /// the exact photo (iOS gives apps no way to do that themselves).
    var openWithShortcut: Bool { didSet { defaults.set(openWithShortcut, forKey: "openWithShortcut") } }

    /// A daily notification on days that have memories.
    var notificationsOn: Bool { didSet { defaults.set(notificationsOn, forKey: "notificationsOn") } }
    /// Minutes after midnight the notification is sent.
    var notificationMinute: Int { didSet { defaults.set(notificationMinute, forKey: "notificationMinute") } }

    /// Photos and videos the user hid, by local identifier.
    var hiddenAssets: Set<String> { didSet { defaults.set(Array(hiddenAssets), forKey: "hiddenAssets") } }
    /// Whole days the user hid, as "2019-12-27".
    var hiddenDays: Set<String> { didSet { defaults.set(Array(hiddenDays), forKey: "hiddenDays") } }
    /// Albums whose photos never show, by local identifier.
    var hiddenAlbums: Set<String> { didSet { defaults.set(Array(hiddenAlbums), forKey: "hiddenAlbums") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "soundOn": false,
            "livePhotosOn": true,
            "favouritesAlbum": false,
            "includeSharedAlbums": false,
            "skipScreenshots": true,
            "skipDocuments": true,
            "collapseSimilar": true,
            "notificationsOn": false,
            "openWithShortcut": false,
            "notificationMinute": 9 * 60,
        ])
        theme = ThemeKind.stored
        soundOn = defaults.bool(forKey: "soundOn")
        livePhotosOn = defaults.bool(forKey: "livePhotosOn")
        openWithShortcut = defaults.bool(forKey: "openWithShortcut")
        favouritesAlbum = defaults.bool(forKey: "favouritesAlbum")
        includeSharedAlbums = defaults.bool(forKey: "includeSharedAlbums")
        skipScreenshots = defaults.bool(forKey: "skipScreenshots")
        skipDocuments = defaults.bool(forKey: "skipDocuments")
        collapseSimilar = defaults.bool(forKey: "collapseSimilar")
        notificationsOn = defaults.bool(forKey: "notificationsOn")
        notificationMinute = defaults.integer(forKey: "notificationMinute")
        hiddenAssets = Set(defaults.stringArray(forKey: "hiddenAssets") ?? [])
        hiddenDays = Set(defaults.stringArray(forKey: "hiddenDays") ?? [])
        hiddenAlbums = Set(defaults.stringArray(forKey: "hiddenAlbums") ?? [])
    }

    /// The settings that change which photos are shown.
    var filterSignature: [AnyHashable] {
        [includeSharedAlbums, skipScreenshots, skipDocuments, collapseSimilar,
         hiddenAssets, hiddenDays, hiddenAlbums]
    }
}
