import CryptoKit
import Foundation
import ImageIO

/// Serializes durable intake from Shortcuts and the app. Images never leave this device.
actor ImportStore {
#if DEBUG
    static let shared = ImportStore(directory: SimulatorTestSupport.directory?.appending(path: "imports"))
#else
    static let shared = ImportStore()
#endif
    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "ScreenshotImports")
    }

    func drafts() throws -> [ImportDraft] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        // Intake publishes a complete bundle with one rename. Reconcile interrupted staging writes.
        for child in children where child.lastPathComponent.hasPrefix(".pending-") {
            try FileManager.default.removeItem(at: child)
        }
        return try children.filter { UUID(uuidString: $0.lastPathComponent) != nil }
            .map { try JSONDecoder().decode(ImportDraft.self, from: Data(contentsOf: $0.appending(path: "draft.json"))) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    func receive(_ data: Data) throws -> UUID {
        guard data.count <= 20 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 16000, height <= 16000,
              Double(width) * Double(height) <= 40_000_000 else { throw ImportError.invalidImage }
        let fingerprint = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let existing = try drafts().first(where: { $0.fingerprint == fingerprint }) { return existing.id }
        let draft = ImportDraft(fingerprint: fingerprint, imageData: data)
        try save(draft)
        return draft.id
    }

    func save(_ draft: ImportDraft) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var metadata = draft
        metadata.imageData = nil
        let encoded = try JSONEncoder().encode(metadata)
        let destination = folder(draft.id)
        if FileManager.default.fileExists(atPath: destination.path) {
            // The existing image is immutable. Editing a draft updates only its small metadata file.
            try encoded.write(to: destination.appending(path: "draft.json"), options: [.atomic, .completeFileProtection])
            return
        }
        guard let image = draft.imageData else { throw ImportError.missingImage }
        let staging = directory.appending(path: ".pending-\(draft.id.uuidString)")
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try image.write(to: staging.appending(path: "image"), options: [.atomic, .completeFileProtection])
            try encoded.write(to: staging.appending(path: "draft.json"), options: [.atomic, .completeFileProtection])
            try FileManager.default.moveItem(at: staging, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    func markCapture(_ id: UUID) throws {
        guard var draft = try drafts().first(where: { $0.id == id }) else { return }
        draft.source = .capture
        try save(draft)
    }

    func image(_ id: UUID) throws -> Data { try Data(contentsOf: folder(id).appending(path: "image")) }

    func remove(_ id: UUID) throws {
        // Delete image first; on failure leave the draft discoverable so Close can retry.
        let image = folder(id).appending(path: "image")
        if FileManager.default.fileExists(atPath: image.path) { try FileManager.default.removeItem(at: image) }
        let directory = folder(id)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.removeItem(at: directory)
    }
    private func folder(_ id: UUID) -> URL { directory.appending(path: id.uuidString) }
}

enum ImportError: LocalizedError {
    case invalidImage, missingImage
    var errorDescription: String? {
        switch self {
        case .invalidImage: "Choose a readable image under 20 MB and 40 megapixels."
        case .missingImage: "The screenshot is no longer available. Import it again."
        }
    }
}
