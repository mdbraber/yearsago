// Copies a JPEG and sets the date it was taken and, optionally, where.
// Used to make sample photos for the Simulator.
//   swift stamp-photo.swift in.jpg out.jpg "2025:12:27 14:56:00" [lat lon]
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 4,
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
else { fatalError("usage: stamp-photo in out 'YYYY:MM:DD HH:MM:SS' [lat lon]") }

var props: [CFString: Any] = [
    kCGImagePropertyExifDictionary: [
        kCGImagePropertyExifDateTimeOriginal: args[3],
        kCGImagePropertyExifDateTimeDigitized: args[3],
        kCGImagePropertyExifOffsetTimeOriginal: "+01:00",
    ],
    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: args[3]],
]
if args.count >= 6, let lat = Double(args[4]), let lon = Double(args[5]) {
    props[kCGImagePropertyGPSDictionary] = [
        kCGImagePropertyGPSLatitude: abs(lat), kCGImagePropertyGPSLatitudeRef: lat >= 0 ? "N" : "S",
        kCGImagePropertyGPSLongitude: abs(lon), kCGImagePropertyGPSLongitudeRef: lon >= 0 ? "E" : "W",
    ]
}
CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(args[2])") }
