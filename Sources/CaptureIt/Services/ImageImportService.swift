import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct ImportedImage: Sendable {
    public let image: CGImage
    public let title: String

    public init(image: CGImage, title: String) {
        self.image = image
        self.title = title
    }
}

@MainActor
public enum ImageImportService {
    /// Extracts one or more images from a pasteboard.
    /// Checks file URLs first (e.g., copying an image file in Finder with ⌘C) so the actual
    /// image is loaded rather than Finder's file icon, then falls back to raw image data / NSImage.
    public static func extractImages(from pasteboard: NSPasteboard = .general) -> [ImportedImage] {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let imported = urls.compactMap { url -> ImportedImage? in
                guard let cgImage = loadImage(from: url) else { return nil }
                let name = url.deletingPathExtension().lastPathComponent
                return ImportedImage(image: cgImage, title: name.isEmpty ? "Pasted" : name)
            }
            if !imported.isEmpty {
                return imported
            }
        }

        if let nsImage = NSImage(pasteboard: pasteboard),
           let cgImage = cgImage(from: nsImage) {
            return [ImportedImage(image: cgImage, title: "Pasted")]
        }

        let fallbackTypes: [UTType] = [.png, .jpeg, .heic, .tiff, .gif, .webP, .bmp, .image]
        for utType in fallbackTypes {
            if let data = pasteboard.data(forType: NSPasteboard.PasteboardType(utType.identifier)),
               let cgImage = loadImage(from: data) {
                return [ImportedImage(image: cgImage, title: "Pasted")]
            }
        }

        return []
    }

    /// Loads a CGImage from a local file URL (PNG, JPEG, HEIC, TIFF, GIF, WebP, BMP, etc.).
    public static func loadImage(from url: URL) -> CGImage? {
        guard url.isFileURL else { return nil }
        if let nsImage = NSImage(contentsOf: url),
           let cgImage = cgImage(from: nsImage) {
            return cgImage
        }
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return cgImage
        }
        return nil
    }

    /// Decodes a CGImage from raw image data (PNG, JPEG, HEIC, TIFF, GIF, WebP, BMP, etc.).
    public static func loadImage(from data: Data) -> CGImage? {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return cgImage
        }
        if let nsImage = NSImage(data: data),
           let cgImage = cgImage(from: nsImage) {
            return cgImage
        }
        return nil
    }

    /// Converts an NSImage to a CGImage, preserving full pixel resolution.
    public static func cgImage(from nsImage: NSImage) -> CGImage? {
        if let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cgImage
        }
        guard let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }
        return bitmap.cgImage
    }
}
