// Writes a mask of the people in a photo (white = person), same size as the photo.
//   person-mask in.jpg out.png
import AppKit
import CoreImage
import Vision

let args = CommandLine.arguments
guard args.count == 3, let image = NSImage(contentsOfFile: args[1]),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("usage: person-mask in out") }
let request = VNGeneratePersonSegmentationRequest()
request.qualityLevel = .accurate
try VNImageRequestHandler(cgImage: cg).perform([request])
guard let mask = request.results?.first?.pixelBuffer else { fatalError("no person") }
var ci = CIImage(cvPixelBuffer: mask)
ci = ci.transformed(by: CGAffineTransform(scaleX: CGFloat(cg.width) / ci.extent.width, y: CGFloat(cg.height) / ci.extent.height))
let rep = NSBitmapImageRep(ciImage: ci)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
