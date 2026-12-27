import CoreGraphics
import Foundation
import Photos
import UIKit
import Vision

/// On-device image analysis: spotting photos of documents and series of
/// near-identical shots. Nothing leaves the phone.
enum ImageAnalysis {
    /// Classification labels that mean "a picture of paper or text".
    nonisolated static let documentLabels: Set<String> = [
        "document", "receipt", "text", "paper", "handwriting", "screenshot",
        "menu", "printed_page", "envelope", "whiteboard", "blackboard", "poster",
    ]

    /// Feature-print distance below which two photos count as the same shot.
    /// Distances for the current Vision model run from 0 (identical) to
    /// about 1.5; burst-like series sit well under 0.4.
    nonisolated static let similarDistance: Float = 0.38
    /// Photos further apart in time than this are never folded together.
    nonisolated static let similarWindow: TimeInterval = 90

    private static var documentCache = DocumentCache()

    /// Removes photos of documents and folds near-identical photos into one.
    static func refine(_ items: [MemoryItem], settings: Settings) async -> [MemoryItem] {
        var items = items
        if settings.skipDocuments {
            var kept: [MemoryItem] = []
            for item in items {
                if item.kind == .video { kept.append(item); continue }
                if let known = documentCache[item.id] {
                    if !known { kept.append(item) }
                    continue
                }
                guard let image = await thumbnail(item.asset) else { kept.append(item); continue }
                let isDocument = await Self.isDocument(Unchecked(image))
                documentCache[item.id] = isDocument
                if !isDocument { kept.append(item) }
            }
            documentCache.save()
            items = kept
        }
        if settings.collapseSimilar {
            items = await collapse(items)
        }
        return items
    }

    private static func collapse(_ items: [MemoryItem]) async -> [MemoryItem] {
        var result: [MemoryItem] = []
        var lastPrint: Unchecked<FeaturePrintObservation>?
        for item in items {
            guard item.kind != .video else {
                result.append(item)
                lastPrint = nil
                continue
            }
            let print: Unchecked<FeaturePrintObservation>?
            if let image = await thumbnail(item.asset) {
                print = await featurePrint(Unchecked(image))
            } else {
                print = nil
            }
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
           segment.confidence > 0.9,
           segment.boundingBox.width * segment.boundingBox.height > 0.35 {
            return true
        }
        if let labels = try? await ClassifyImageRequest().perform(on: cgImage) {
            return labels.contains { documentLabels.contains($0.identifier) && $0.confidence > 0.6 }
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
        .appending(path: "documents.json")

    init() {
        values = (try? JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: url))) ?? [:]
    }

    subscript(id: String) -> Bool? {
        get { values[id] }
        set { values[id] = newValue }
    }

    func save() {
        if let data = try? JSONEncoder().encode(values) { try? data.write(to: url, options: .atomic) }
    }
}
