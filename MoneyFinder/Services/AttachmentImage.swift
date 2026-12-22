import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A rotation and crop chosen by the user. The rotation comes first; the crop is measured on the rotated image.
struct ImageEdit: Codable, Equatable, Hashable {
    /// Quarter turns to the left (counter-clockwise).
    var quarterTurns = 0
    /// The part to keep, as fractions of the rotated image, origin at the top left. Nil keeps all of it.
    var crop: CGRect?

    static let wholeImage = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// 0 to 3.
    var turns: Int { ((quarterTurns % 4) + 4) % 4 }
    var isIdentity: Bool { turns == 0 && validCrop == nil }

    /// The crop inside the image. Nil when it keeps (nearly) everything or isn't usable, as when a draft file was damaged.
    var validCrop: CGRect? {
        guard let crop, [crop.minX, crop.minY, crop.width, crop.height].allSatisfy(\.isFinite) else { return nil }
        let inside = crop.standardized.intersection(Self.wholeImage)
        guard !inside.isNull, inside.width >= 0.01, inside.height >= 0.01,
              inside.width < 0.999 || inside.height < 0.999 else { return nil }
        return inside
    }

    // CGRect is Hashable only from iOS 18.
    func hash(into hasher: inout Hasher) {
        hasher.combine(quarterTurns)
        if let crop { [crop.minX, crop.minY, crop.width, crop.height].forEach { hasher.combine($0) } }
    }

    /// Turns the image a quarter to the left. The crop turns with it, so it still frames the same part.
    mutating func rotateLeft() {
        if let crop {
            // A point (x, y) of the old image lands at (y, 1 - x).
            self.crop = CGRect(x: crop.minY, y: 1 - crop.maxX, width: crop.height, height: crop.width)
        }
        quarterTurns = (turns + 1) % 4
    }
}

enum AttachmentImage {
    static let maxPixelSize = 1600
    /// The largest image decoded for an edit. Screenshots fit whole; large photos are reduced first.
    private static let editDecodeLimit = 4096

    /// A smaller JPEG copy. Keeps backups manageable and drops metadata such as where a photo was taken.
    static func prepared(_ data: Data, edit: ImageEdit = ImageEdit()) throws -> Data {
        guard edit.isIdentity else {
            guard let image = rendered(data, edit: edit, maxPixelSize: maxPixelSize) else { throw AttachmentError.unreadable }
            return try jpeg(image)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AttachmentError.unreadable
        }
        return try jpeg(image)
    }

    /// The upright image with the edit applied, at most `maxPixelSize` on its longer side. Nil if it can't be read.
    static func rendered(_ data: Data, edit: ImageEdit = ImageEdit(), maxPixelSize: Int) -> CGImage? {
        let crop = edit.validCrop
        // Decode more of the image when only part of it is kept, so the crop stays sharp.
        let share = crop.map { max($0.width, $0.height) } ?? 1
        let decodeSize = min(Int((Double(maxPixelSize) / Double(share)).rounded(.up)), max(editDecodeLimit, maxPixelSize))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: decodeSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let turned = rotated(upright, quarterTurnsLeft: edit.turns) else { return nil }
        var result = turned
        if let crop {
            let width = CGFloat(turned.width), height = CGFloat(turned.height)
            let pixels = CGRect(x: crop.minX * width, y: crop.minY * height, width: crop.width * width, height: crop.height * height)
                .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard !pixels.isNull, pixels.width >= 1, pixels.height >= 1, let cropped = turned.cropping(to: pixels) else { return nil }
            result = cropped
        }
        return scaled(result, maxPixelSize: maxPixelSize)
    }

    /// The image turned by quarter turns to the left. The same image when there's nothing to turn.
    static func rotated(_ image: CGImage, quarterTurnsLeft turns: Int) -> CGImage? {
        let turns = ((turns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let size = turns == 2 ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
        guard let context = context(size, like: image) else { return nil }
        // Core Graphics has its origin at the bottom left, so a positive angle turns the picture to the left.
        switch turns {
        case 1: context.translateBy(x: height, y: 0)
        case 2: context.translateBy(x: width, y: height)
        default: context.translateBy(x: 0, y: width)
        }
        context.rotate(by: CGFloat(turns) * .pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func scaled(_ image: CGImage, maxPixelSize: Int) -> CGImage? {
        let longer = max(image.width, image.height)
        guard longer > maxPixelSize else { return image }
        let factor = CGFloat(maxPixelSize) / CGFloat(longer)
        let size = CGSize(width: max(1, (CGFloat(image.width) * factor).rounded()),
                          height: max(1, (CGFloat(image.height) * factor).rounded()))
        guard let context = context(size, like: image) else { return nil }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        return context.makeImage()
    }

    /// An opaque bitmap in the image's own colors (such as Display P3) where possible, on white.
    private static func context(_ size: CGSize, like image: CGImage) -> CGContext? {
        let width = Int(size.width), height = Int(size.height)
        func make(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        let own = image.colorSpace.flatMap { $0.model == .rgb ? make($0) : nil }
        guard let context = own ?? CGColorSpace(name: CGColorSpace.sRGB).flatMap(make) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        return context
    }

    private static func jpeg(_ image: CGImage) throws -> Data {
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
