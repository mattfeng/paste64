import Foundation
import UniformTypeIdentifiers

@main
struct CodecTests {
    static func main() throws {
        // A 1×1 PNG fixture. The codec preserves the supplied PNG bytes.
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jF9sAAAAASUVORK5CYII=")!
        let image = Representation(type: UTType.png.identifier, data: png)
        let text = Representation(type: UTType.plainText.identifier, data: Data("hello".utf8))
        let jpeg = Representation(type: UTType.jpeg.identifier, data: Data([0xff, 0xd8, 0xff, 0xd9]))
        let raw = try ClipboardCodec.encode(items: [[image]], format: .raw)
        try check(Data(base64Encoded: raw) == png, "Raw round-trip")
        let url = try ClipboardCodec.encode(items: [[image]], format: .dataURL)
        try check(url == "data:image/png;base64," + png.base64EncodedString(), "Data URL")
        let preferred = try ClipboardCodec.encode(items: [[jpeg, text, image]], format: .raw)
        try check(preferred == raw, "Prefer PNG, ignore text representations")
        let multi = try ClipboardCodec.encode(items: [[image], [image]], format: .raw)
        try check(multi == raw + "\n" + raw, "Multiple image items")
        try check(!ClipboardCodec.isImage(UTType.fileURL.identifier), "File URL is not an image")
        do {
            _ = try ClipboardCodec.encode(items: [[text]], format: .raw)
            throw Failure(message: "Text-only clipboard should not encode")
        } catch ClipboardCodec.CodecError.noImage {}
        let oversized = Representation(type: UTType.png.identifier, data: Data(count: ClipboardCodec.outputLimit))
        do {
            _ = try ClipboardCodec.encode(items: [[oversized]], format: .raw)
            throw Failure(message: "Over-limit clipboard should not encode")
        } catch ClipboardCodec.CodecError.tooLarge {}
        print("All 7 codec checks passed.")
    }

    /// Throw an informative error when a deterministic check fails.
    private static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(message: message) }
    }

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
