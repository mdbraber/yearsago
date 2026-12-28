import AVFoundation
import SwiftUI
import UIKit

/// The camera for Then & Now. AVFoundation works on its own queue, so this
/// class is not tied to the main actor.
nonisolated final class CameraController: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "org.yearsago.camera")
    private var input: AVCaptureDeviceInput?
    private var pending: CheckedContinuation<Data?, Never>?
    private(set) var position: AVCaptureDevice.Position = .back

    static var isAvailable: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    func start() {
        queue.async { [self] in
            if input == nil { configure(position: position) }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in session.stopRunning() }
    }

    func flip() {
        queue.async { [self] in
            position = position == .back ? .front : .back
            configure(position: position)
        }
    }

    /// Whether the camera on the current side has a flash.
    var hasFlash: Bool { input?.device.hasFlash ?? false }

    func capture(flash: AVCaptureDevice.FlashMode = .off) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                pending = continuation
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                if output.supportedFlashModes.contains(flash) { settings.flashMode = flash }
                if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = position == .front
                }
                output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    private func configure(position: AVCaptureDevice.Position) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        if let input { session.removeInput(input) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
                ?? AVCaptureDevice.default(for: .video),
              let newInput = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(newInput) else { return }
        session.addInput(newInput)
        input = newInput
        if !session.outputs.contains(output), session.canAddOutput(output) {
            session.addOutput(output)
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        pending?.resume(returning: photo.fileDataRepresentation())
        pending = nil
    }
}

/// What the camera sees, filling its frame.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    // Changing the layout rebuilds this view; the camera shows in only one
    // preview at a time, so the old one lets go and the new one takes it.
    func updateUIView(_ view: PreviewView, context: Context) {
        if view.previewLayer.session !== session { view.previewLayer.session = session }
    }

    static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
        view.previewLayer.session = nil
    }

    final class PreviewView: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
