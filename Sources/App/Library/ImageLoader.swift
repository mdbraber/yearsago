import CoreImage
import AVFoundation
import Photos
import UIKit

/// Loads pictures, videos and Live Photos from the library, downloading
/// them from iCloud when needed. Photos calls its handlers on background
/// queues, so everything here is nonisolated.
nonisolated enum ImageLoader {
    /// Decodes an image away from the main thread, so drawing it the first
    /// time doesn't hold up scrolling (noticeable on older iPhones).
    @concurrent static func prepared(_ image: Unchecked<UIImage>) async -> UIImage {
        await image.value.byPreparingForDisplay() ?? image.value
    }

    nonisolated(unsafe) private static let thumbnailCache = NSCache<NSString, UIImage>()

    private static func thumbnailKey(_ asset: PHAsset, _ size: CGSize) -> NSString {
        "\(asset.localIdentifier)@\(Int(size.width))x\(Int(size.height))" as NSString
    }

    /// A thumbnail loaded before, if it's still in memory.
    static func cachedThumbnail(for asset: PHAsset, size: CGSize) -> UIImage? {
        thumbnailCache.object(forKey: thumbnailKey(asset, size))
    }

    /// A thumbnail, decoded and kept in memory so it shows at once next time.
    static func thumbnail(for asset: PHAsset, size: CGSize) async -> UIImage? {
        let key = thumbnailKey(asset, size)
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let loaded = await image(for: asset, size: size) else { return nil }
        let ready = await prepared(Unchecked(loaded))
        thumbnailCache.setObject(ready, forKey: key)
        return ready
    }

    nonisolated(unsafe) private static let backdropCache = NSCache<NSString, UIImage>()
    nonisolated(unsafe) private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// A small, already blurred copy of the photo for behind it. Blurring once
    /// here is far cheaper than a live blur redrawn on every frame of a swipe.
    static func backdrop(for asset: PHAsset) async -> UIImage? {
        let key = asset.localIdentifier as NSString
        if let cached = backdropCache.object(forKey: key) { return cached }
        // Only what's on the phone: the backdrop never waits for iCloud.
        guard let small = await image(for: asset, size: CGSize(width: 120, height: 120), allowNetwork: false) else { return nil }
        guard let blurred = await blur(Unchecked(small)) else { return nil }
        backdropCache.setObject(blurred, forKey: key)
        return blurred
    }

    @concurrent private static func blur(_ image: Unchecked<UIImage>) async -> UIImage? {
        guard let cgImage = image.value.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: input.extent)
        guard let result = ciContext.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: result)
    }

    static let manager = PHCachingImageManager()

    /// One picture; nil if it can't be had.
    static func image(for asset: PHAsset, size: CGSize, allowNetwork: Bool = true) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = allowNetwork
        let box = Unchecked(asset)
        return await withCheckedContinuation { continuation in
            manager.requestImage(for: box.value, targetSize: size, contentMode: .aspectFill, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// A quick blurry version first, then the sharp one. `progress` reports
    /// an iCloud download from 0 to 1.
    static func images(for asset: PHAsset, size: CGSize,
                       progress: @escaping @Sendable (Double) -> Void) -> AsyncStream<UIImage> {
        let box = Unchecked(asset)
        return AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            options.progressHandler = { value, _, _, _ in progress(value) }
            // The photo's own shape; a quick version in another shape is a
            // square-cropped thumbnail, which must not stand in for the photo.
            let width = Double(box.value.pixelWidth), height = Double(box.value.pixelHeight)
            let aspect = height > 0 ? width / height : 0
            let id = manager.requestImage(for: box.value, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if let image {
                    let shape = image.size.height > 0 ? image.size.width / image.size.height : 0
                    let sameShape = aspect == 0 || abs(shape - aspect) / aspect < 0.05
                    if !degraded || sameShape { continuation.yield(image) }
                }
                if !degraded { continuation.finish() }
            }
            continuation.onTermination = { _ in manager.cancelImageRequest(id) }
        }
    }

    /// The original image data, for sharing and Then & Now.
    static func data(for asset: PHAsset) async -> (Data, String?)? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.version = .current
        let box = Unchecked(asset)
        return await withCheckedContinuation { continuation in
            manager.requestImageDataAndOrientation(for: box.value, options: options) { data, type, _, _ in
                continuation.resume(returning: data.map { ($0, type) })
            }
        }
    }

    static func video(for asset: PHAsset, progress: @escaping @Sendable (Double) -> Void) async -> AVAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        options.progressHandler = { value, _, _, _ in progress(value) }
        let box = Unchecked(asset)
        let result: Unchecked<AVAsset?> = await withCheckedContinuation { continuation in
            manager.requestAVAsset(forVideo: box.value, options: options) { avAsset, _, _ in
                continuation.resume(returning: Unchecked(avAsset))
            }
        }
        return result.value
    }

    static func livePhoto(for asset: PHAsset, size: CGSize) async -> PHLivePhoto? {
        let options = PHLivePhotoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        let box = Unchecked(asset)
        let result: Unchecked<PHLivePhoto?> = await withCheckedContinuation { continuation in
            manager.requestLivePhoto(for: box.value, targetSize: size, contentMode: .aspectFit, options: options) { photo, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !degraded { continuation.resume(returning: Unchecked(photo)) }
            }
        }
        return result.value
    }

    /// Writes the video's original file to a temporary folder, for sharing.
    static func exportVideo(_ asset: PHAsset) async throws -> URL {
        guard let resource = PHAssetResource.assetResources(for: asset)
            .first(where: { $0.type == .video || $0.type == .fullSizeVideo }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let url = FileManager.default.temporaryDirectory.appending(path: resource.originalFilename)
        try? FileManager.default.removeItem(at: url)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
        return url
    }
}
