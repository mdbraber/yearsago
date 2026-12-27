import CoreGraphics
import Foundation
import Photos
import UIKit
import Vision

/// On-device image analysis: spotting photos of documents and series of
/// near-identical shots. Nothing leaves the phone.
enum ImageAnalysis {
    /// Classification labels that mean "a picture of paper or text". Only
    /// the unmistakable ones: broad labels such as "text", "paper" or
    /// "poster" also fire on street scenes, shop fronts and holiday photos.
    nonisolated static let documentLabels: Set<String> = [
        "document", "receipt", "screenshot", "printed_page", "handwriting", "whiteboard",
    ]
    /// How sure the classifier must be before a photo counts as a document.
    nonisolated static let documentConfidence: Float = 0.85

    /// Feature-print distance below which two photos count as the same shot.
    /// Distances for the current Vision model run from 0 (identical) to
    /// about 1.5; burst-like series sit well under 0.4.
    nonisolated static let similarDistance: Float = 0.38
    /// Photos further apart in time than this are never folded together.
    nonisolated static let similarWindow: TimeInterval = 90

    private static var documentCache = DocumentCache()

    /// True for a photo already found to be a document.
    static func isKnownDocument(_ id: String) -> Bool { documentCache[id] == true }

    /// How many photos are looked at at the same time.
    private static let parallel = 4

    /// Removes photos of documents and folds near-identical photos into one.
    static func refine(_ items: [MemoryItem], settings: Settings) async -> [MemoryItem] {
        var items = items
        if settings.skipDocuments {
            let unknown = items.filter { $0.kind != .video && documentCache[$0.id] == nil }
            #if DEBUG
            let clock = ContinuousClock(); let t0 = clock.now
            defer { print("YA   documents: \(unknown.count) new of \(items.count) in \(clock.now - t0)") }
            #endif
            let found = await forEach(unknown) { item -> Bool? in
                guard let image = await thumbnail(item.asset) else { return nil }
                return await isDocument(Unchecked(image))
            }
            for (id, isDocument) in found { if let isDocument { documentCache[id] = isDocument } }
            if !found.isEmpty { documentCache.save() }
            items = items.filter { $0.kind == .video || documentCache[$0.id] != true }
        }
        #if DEBUG
        let clock = ContinuousClock(); let t0 = clock.now
        #endif
        if settings.collapseSimilar {
            items = await collapse(items)
        }
        #if DEBUG
        print("YA   similar photos: \(clock.now - t0)")
        #endif
        return items
    }

    /// Runs `work` for every item, a few at a time; results by item id.
    private static func forEach<T: Sendable>(_ items: [MemoryItem],
                                             _ work: @escaping (MemoryItem) async -> T) async -> [String: T] {
        guard !items.isEmpty else { return [:] }
        let boxed = items.map { Unchecked($0) }
        let job = Unchecked(work)
        return await withTaskGroup(of: (String, T).self) { group in
            var results: [String: T] = [:]
            var index = 0
            while index < boxed.count && index < parallel {
                let item = boxed[index]
                index += 1
                group.addTask { [item, job] in await Self.run(job, item) }
            }
            while let (id, value) = await group.next() {
                results[id] = value
                if index < boxed.count {
                    let item = boxed[index]
                    index += 1
                    group.addTask { [item, job] in await Self.run(job, item) }
                }
            }
            return results
        }
    }

    private static func run<T: Sendable>(_ job: Unchecked<(MemoryItem) async -> T>,
                                         _ item: Unchecked<MemoryItem>) async -> (String, T) {
        (item.value.id, await job.value(item.value))
    }

    private static func collapse(_ items: [MemoryItem]) async -> [MemoryItem] {
        // Only photos taken close in time to another photo can be part of a
        // series, so only those need a feature print (most photos don't).
        let candidates = items.indices.filter { index in
            guard items[index].kind != .video else { return false }
            let near = { (other: Int) in
                items.indices.contains(other) && items[other].kind != .video
                    && abs(items[other].date.timeIntervalSince(items[index].date)) < similarWindow
            }
            return near(index - 1) || near(index + 1)
        }.map { items[$0] }
        let prints = await forEach(candidates) { item -> Unchecked<FeaturePrintObservation>? in
            guard let image = await thumbnail(item.asset) else { return nil }
            return await featurePrint(Unchecked(image))
        }

        var result: [MemoryItem] = []
        var lastPrint: Unchecked<FeaturePrintObservation>?
        for item in items {
            guard item.kind != .video else {
                result.append(item)
                lastPrint = nil
                continue
            }
            let print = prints[item.id] ?? nil
            if let previous = result.last, previous.kind != .video,
               item.date.timeIntervalSince(previous.date) < similarWindow,
               let a = lastPrint, let b = print,
               let distance = try? a.value.distance(to: b.value),
               Float(distance) < similarDistance {
                // Keep the favourite of the two, or the first one.
                var kept = item.asset.isFavorite && !previous.asset.isFavorite ? item : previous
                kept.similarCount = previous.similarCount + 1
                result[result.count - 1] = kept
                continue
            }
            result.append(item)
            lastPrint = print
        }
        return result
    }

    @concurrent nonisolated private static func isDocument(_ image: Unchecked<CGImage>) async -> Bool {
        let cgImage = image.value
        if let segment = try? await DetectDocumentSegmentationRequest().perform(on: cgImage),
           segment.confidence > 0.97,
           segment.boundingBox.width * segment.boundingBox.height > 0.6 {
            return true
        }
        if let labels = try? await ClassifyImageRequest().perform(on: cgImage) {
            return labels.contains { documentLabels.contains($0.identifier) && $0.confidence > documentConfidence }
        }
        return false
    }

    @concurrent nonisolated private static func featurePrint(_ image: Unchecked<CGImage>) async -> Unchecked<FeaturePrintObservation>? {
        do {
            return Unchecked(try await GenerateImageFeaturePrintRequest().perform(on: image.value))
        } catch {
            #if DEBUG
            Swift.print("YA feature print failed", error)
            #endif
            return nil
        }
    }

    /// A small local thumbnail; nil if none is on the phone.
    private static func thumbnail(_ asset: PHAsset) async -> CGImage? {
        let image = await ImageLoader.image(for: asset, size: CGSize(width: 300, height: 300), allowNetwork: false)
        return image?.cgImage
    }
}

/// Remembers which photos are documents, so they are analysed only once.
private struct DocumentCache {
    private var values: [String: Bool]
    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "documents-v2.json")

    init() {
        values = (try? JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: url))) ?? [:]
        // Verdicts of the earlier, looser check.
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent().appending(path: "documents.json"))
    }

    subscript(id: String) -> Bool? {
        get { values[id] }
        set { values[id] = newValue }
    }

    func save() {
        if let data = try? JSONEncoder().encode(values) { try? data.write(to: url, options: .atomic) }
    }
}
