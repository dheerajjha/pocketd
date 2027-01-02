import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures for a brain that sees them, at the size the iPhone app sends: 896 pixels on the long side, as JPEG. A brain
/// looks at a few hundred pixels whatever it is given, and a full photo would sit in the conversation's file for ever.
enum Pictures {
    static let longestSide = 896

    static func prepare(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                // Turned the way the camera was held, or a portrait photo arrives on its side.
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longestSide
              ] as CFDictionary)
        else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flattened(picture), [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }

    /// On white. JPEG has no transparency, and a screenshot with see-through corners would come out black there.
    private static func flattened(_ picture: CGImage) -> CGImage {
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
        guard hasAlpha, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return picture }
        let area = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(area)
        context.draw(picture, in: area)
        return context.makeImage() ?? picture
    }
}
