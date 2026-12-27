// Cuts the subject at a given point out of a photo, using Apple's on-device
// subject detection, and writes it as a PNG with a transparent background.
//   cutout in.jpg out.png <x> <y>     (x, y: a pixel on the subject)
import AppKit
import CoreImage
import Vision

let args = CommandLine.arguments
guard args.count == 5, let px = Double(args[3]), let py = Double(args[4]),
      let image = NSImage(contentsOfFile: args[1]),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("usage: cutout in.jpg out.png x y")
}
let handler = VNImageRequestHandler(cgImage: cg)
let request = VNGenerateForegroundInstanceMaskRequest()
try handler.perform([request])
guard let result = request.results?.first else { fatalError("no subject found") }

// Which instance is under the given point?
let mask = result.instanceMask
CVPixelBufferLockBaseAddress(mask, .readOnly)
let mw = CVPixelBufferGetWidth(mask), mh = CVPixelBufferGetHeight(mask)
let row = CVPixelBufferGetBytesPerRow(mask)
let base = CVPixelBufferGetBaseAddress(mask)!.assumingMemoryBound(to: UInt8.self)
let mx = Int(px / Double(cg.width) * Double(mw)), my = Int(py / Double(cg.height) * Double(mh))
let label = Int(base[my * row + mx])
CVPixelBufferUnlockBaseAddress(mask, .readOnly)
guard label != 0 else { fatalError("no subject at that point") }
print("instances:", result.allInstances.map { $0 }, "picked:", label)

let buffer = try result.generateMaskedImage(ofInstances: IndexSet(integer: label), from: handler, croppedToInstancesExtent: false)
let ci = CIImage(cvPixelBuffer: buffer)
let rep = NSBitmapImageRep(ciImage: ci)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
