import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PasteFormat: String, CaseIterable, Codable, Identifiable {
    case raw, dataURL
    var id: String { rawValue }
    var label: String {
        switch self {
        case .raw: return "Base64"
        case .dataURL: return "Data URL"
        }
    }
}

/// A detached pasteboard representation. Never retain live NSPasteboardItems.
struct Representation {
    let type: String
    let data: Data
}

struct ClipboardCodec {
    static let snapshotLimit = 64 * 1024 * 1024
    static let outputLimit = 32 * 1024 * 1024
    private static let png = UTType.png.identifier

    /// True for actual image representations, not file paths or web links.
    static func isImage(_ type: String) -> Bool {
        UTType(type)?.conforms(to: .image) ?? false
    }

    /// Pick a single image format per item, preferring widely supported encodings.
    static func preferredImage(in representations: [Representation]) -> Representation? {
        let images = representations.filter { isImage($0.type) && !$0.data.isEmpty }
        for type in [UTType.png.identifier, UTType.jpeg.identifier,
                     UTType.gif.identifier, "org.webmproject.webp", UTType.tiff.identifier] {
            if let match = images.first(where: { $0.type == type }) { return match }
        }
        return images.first
    }

    /// Return one encoded image per line. Existing image formats are preserved,
    /// except TIFF, which is converted to PNG when safely possible.
    static func encode(items: [[Representation]], format: PasteFormat) throws -> String {
        var strings: [String] = []
        var outputSize = 0
        for item in items {
            guard let image = preferredImage(in: item) else { continue }
            let (data, mime) = normalized(image)
            // Check estimated Base64 length before allocating the string.
            let prefix = format == .dataURL ? "data:\(mime);base64," : ""
            let length = 4 * ((data.count + 2) / 3) + prefix.utf8.count
            outputSize += length + (strings.isEmpty ? 0 : 1)
            guard outputSize <= outputLimit else { throw CodecError.tooLarge }
            strings.append(prefix + data.base64EncodedString())
        }
        guard !strings.isEmpty else { throw CodecError.noImage }
        return strings.joined(separator: "\n")
    }

    private static func normalized(_ image: Representation) -> (Data, String) {
        // macOS screenshots sometimes offer only TIFF. PNG is convenient for
        // consumers that expect common web image formats. Keep the original
        // representation if ImageIO cannot perform a bounded conversion.
        if image.type == UTType.tiff.identifier,
           let source = CGImageSourceCreateWithData(image.data as CFData, nil),
           CGImageSourceGetCount(source) == 1,
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
           let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
           let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
           width.doubleValue * height.doubleValue <= 40_000_000,
           let bitmap = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            let output = NSMutableData()
            if let destination = CGImageDestinationCreateWithData(output as CFMutableData, png as CFString, 1, nil) {
                CGImageDestinationAddImage(destination, bitmap, nil)
                if CGImageDestinationFinalize(destination) {
                    return (output as Data, "image/png")
                }
            }
        }
        return (image.data, UTType(image.type)?.preferredMIMEType ?? "application/octet-stream")
    }

    enum CodecError: LocalizedError {
        case tooLarge, noImage
        var errorDescription: String? {
            switch self {
            case .tooLarge: return "Encoded image exceeds the 32 MB safety limit."
            case .noImage: return "No readable image was found."
            }
        }
    }
}
