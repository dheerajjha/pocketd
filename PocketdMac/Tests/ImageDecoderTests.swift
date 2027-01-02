import Foundation
import CoreGraphics
import ImageIO
import Testing
import UniformTypeIdentifiers

@Suite("Optimized image callbacks") struct ImageDecoderTests {
    @Test("the mtmd callback returns packed RGB, including transparent pixels on white")
    func pixels() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        // Supply actual P3 primaries. CGContext.setFillColor(red:…) interprets
        // the components in DeviceRGB, even for a Display P3 destination.
        let input = Data([255, 0, 0, 255, 0, 0, 255, 255, 0, 0, 0, 0])
        let provider = try #require(CGDataProvider(data: input as CFData))
        let image = try #require(CGImage(width: 3, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 12, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        let encoded = try #require(CGImageSourceCreateWithData(data, nil))
        let original = try #require(CGImageSourceCreateImageAtIndex(encoded, 0, nil))
        #expect(original.colorSpace?.name as String? == CGColorSpace.displayP3 as String)
        var w: Int32 = 0, h: Int32 = 0, n: Int32 = 0
        let decoded = try #require(stbi_load_from_memory(data.bytes, data.length, &w, &h, &n, 3))
        defer { stbi_image_free(decoded) }
        #expect(w == 3 && h == 1 && n == 3)
        #expect(Array(UnsafeBufferPointer(start: decoded, count: 9)) == [255, 0, 0, 0, 0, 255, 255, 255, 255])
    }

    @Test("incomplete images and unsupported output formats fail without allocating pixels")
    func incomplete() {
        var w: Int32 = 0, h: Int32 = 0, n: Int32 = 0
        let data = Data([0x89, 0x50, 0x4e, 0x47])
        data.withUnsafeBytes { buffer in
            let invalid = stbi_load_from_memory(buffer.baseAddress, buffer.count, &w, &h, &n, 3)
            let unsupported = stbi_load_from_memory(buffer.baseAddress, buffer.count, &w, &h, &n, 4)
            #expect(invalid == nil && unsupported == nil)
        }
    }
}
