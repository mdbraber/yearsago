import AVFoundation
import CoreGraphics
import CoreVideo

/// When the wipe moves: the old photo for a moment, a smooth wipe to the
/// new one, then the new one for a moment.
nonisolated enum WipeTiming {
    static let holdThen = 1.0
    static let wipe = 2.0
    static let holdNow = 1.5
    static var total: Double { holdThen + wipe + holdNow }

    /// 0 shows the old photo, 1 the new one.
    static func progress(at t: Double) -> Double {
        if t <= holdThen { return 0 }
        if t >= holdThen + wipe { return 1 }
        let x = (t - holdThen) / wipe
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
}

/// Makes the short Then & Now video: a white line sweeps across, revealing
/// the new photo over the old one.
nonisolated enum WipeVideoMaker {
    static let fps: Int32 = 30

    static func make(then: Unchecked<CGImage>, now: Unchecked<CGImage>, size: CGSize, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let width = Int(size.width), height = Int(size.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let frames = Int(WipeTiming.total * Double(fps))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }

            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) {
                let p = WipeTiming.progress(at: Double(frame) / Double(fps))
                let x = CGFloat(p) * size.width
                context.draw(then.value, in: rect)
                context.saveGState()
                context.clip(to: CGRect(x: 0, y: 0, width: x, height: size.height))
                context.draw(now.value, in: rect)
                context.restoreGState()
                if p > 0 && p < 1 {
                    context.setFillColor(CGColor(gray: 1, alpha: 1))
                    context.fill(CGRect(x: x - 3, y: 0, width: 6, height: size.height))
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
}
