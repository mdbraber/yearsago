import Photos
import UIKit

/// Changes the Photos library: favourites and the app's albums. Photos runs
/// change blocks on a background queue, so the blocks only capture strings
/// and data and look assets up again inside.
enum LibraryWriter {
    static let favouritesAlbumTitle = String(localized: "YearsAgo favourites")
    static let thenNowAlbumTitle = String(localized: "YearsAgo")

    /// Sets Photos' own Favourite flag, which syncs to all devices through
    /// iCloud, and optionally keeps the favourites album in step.
    static func setFavourite(_ favourite: Bool, assetID: String, alsoAlbum: Bool) async throws {
        let albumID = alsoAlbum ? try await albumID(titled: favouritesAlbumTitle) : nil
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
            PHAssetChangeRequest(for: asset).isFavorite = favourite
            if let albumID,
               let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject,
               let request = PHAssetCollectionChangeRequest(for: album) {
                if favourite {
                    request.addAssets([asset] as NSArray)
                } else {
                    request.removeAssets([asset] as NSArray)
                }
            }
        }
    }

    /// Saves files and pictures as new items in the Then & Now album.
    static func saveToThenNowAlbum(photos: [Data], videos: [URL]) async throws {
        let albumID = try await albumID(titled: thenNowAlbumTitle)
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            var placeholders: [PHObjectPlaceholder] = []
            for data in photos {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
                if let placeholder = request.placeholderForCreatedAsset { placeholders.append(placeholder) }
            }
            for url in videos {
                if let placeholder = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)?.placeholderForCreatedAsset {
                    placeholders.append(placeholder)
                }
            }
            if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject {
                PHAssetCollectionChangeRequest(for: album)?.addAssets(placeholders as NSArray)
            }
        }
    }

    /// The local identifier of the album with this title, made if needed.
    static func albumID(titled title: String) async throws -> String {
        let key = "album." + title
        if let saved = UserDefaults.standard.string(forKey: key),
           PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [saved], options: nil).firstObject != nil {
            return saved
        }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", title)
        if let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject {
            UserDefaults.standard.set(existing.localIdentifier, forKey: key)
            return existing.localIdentifier
        }
        let made = Unchecked(IDBox())
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            made.value.id = PHAssetCollectionChangeRequest
                .creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = made.value.id else { throw CocoaError(.fileWriteUnknown) }
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

private final class IDBox: @unchecked Sendable {
    var id: String?
}
