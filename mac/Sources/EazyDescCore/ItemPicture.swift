import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture ready to send.
public struct ItemPicture: Equatable, Sendable {
    public var data: Data
    public var mediaType: String

    /// Longer sides than this cost more without describing better.
    static let longestSide = 1568
    static let largestPNG = 3_500_000

    /// Converts any picture macOS can read, shrinking large ones. Returns nil if it is not a picture.
    public init?(imageData: Data) {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Self.longestSide,
              ] as CFDictionary) else { return nil }
        guard let png = Self.encode(image, as: .png) else { return nil }
        if png.count <= Self.largestPNG {
            data = png
            mediaType = "image/png"
        } else {
            guard let jpeg = Self.encode(image, as: .jpeg) else { return nil }
            data = jpeg
            mediaType = "image/jpeg"
        }
    }

    private static func encode(_ image: CGImage, as type: UTType) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
