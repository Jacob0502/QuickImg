import AppKit
import CoreGraphics
import UniformTypeIdentifiers

public protocol ClipboardStorage: AnyObject {
    @discardableResult
    func write(image: CGImage) -> Bool
    func readImage() -> CGImage?
    func hasImage() -> Bool
}

public final class ClipboardService: ClipboardStorage {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Writes the edited image to the clipboard, clearing and replacing any previous content.
    /// Provides both PNG and TIFF representations for universal macOS app compatibility.
    @discardableResult
    public func write(image: CGImage) -> Bool {
        guard let pngData = ImageProcessor.pngData(from: image) else {
            return false
        }
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        if let tiffData = ImageProcessor.tiffData(from: image) {
            item.setData(tiffData, forType: .tiff)
        }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    /// Reads an image from the clipboard (supports PNG, TIFF, copied Finder image files, and generic NSImage).
    public func readImage() -> CGImage? {
        if let pngData = pasteboard.data(forType: .png),
           let image = ImageProcessor.loadImage(from: pngData) {
            return image
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let image = ImageProcessor.loadImage(from: tiffData) {
            return image
        }

        // Check if user copied an image file in Finder (⌘C on a file)
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] {
            for url in urls {
                if let image = ImageProcessor.loadImage(from: url) {
                    return image
                }
            }
        }

        // Fallback for other image pasteboard representations (JPEG, WebP, etc.)
        if let nsImage = NSImage(pasteboard: pasteboard),
           let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return ImageProcessor.normalize(cgImage)
        }

        return nil
    }

    /// Fast check whether the clipboard currently contains an image or image file.
    public func hasImage() -> Bool {
        let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]
        if pasteboard.availableType(from: imageTypes) != nil {
            return true
        }
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] {
            for url in urls {
                if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
                   type.conforms(to: .image) {
                    return true
                }
            }
        }
        return NSImage.canInit(with: pasteboard)
    }
}
