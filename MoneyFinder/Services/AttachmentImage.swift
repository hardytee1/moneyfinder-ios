import Foundation
import ImageIO
import UniformTypeIdentifiers

enum AttachmentImage {
    static let maxPixelSize = 1600

    /// A smaller JPEG copy. Keeps backups manageable and drops metadata such as where a photo was taken.
    static func prepared(_ data: Data) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AttachmentError.unreadable
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw AttachmentError.unreadable
        }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw AttachmentError.unreadable }
        return output as Data
    }

    enum AttachmentError: LocalizedError {
        case unreadable
        var errorDescription: String? { "That image couldn’t be read. Choose another one." }
    }
}
