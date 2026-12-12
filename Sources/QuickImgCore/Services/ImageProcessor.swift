import AppKit
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

public enum ImageProcessor {
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Creates a standard 8-bit sRGB premultiplied RGBA CGContext of exact pixel dimensions.
    public static func makeContext(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0 else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: sRGBColorSpace,
            bitmapInfo: bitmapInfo
        )
    }

    /// Loads an image file at full pixel resolution with EXIF orientation properly baked in.
    public static func loadImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return loadImage(from: source)
    }

    /// Loads an image from raw data (PNG, JPEG, TIFF, HEIC, WebP, etc.) with EXIF orientation baked in.
    public static func loadImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return loadImage(from: source)
    }

    private static func loadImage(from source: CGImageSource) -> CGImage? {
        guard let rawImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? Int32) ?? 1

        if orientation != 1 {
            let ciImage = CIImage(cgImage: rawImage).oriented(forExifOrientation: orientation)
            let ciContext = CIContext(options: [.workingColorSpace: sRGBColorSpace])
            if let oriented = ciContext.createCGImage(ciImage, from: ciImage.extent) {
                return normalize(oriented)
            }
        }
        return normalize(rawImage)
    }

    /// Normalizes a CGImage into sRGB RGBA8 so all editing & clipboard exports are deterministic.
    public static func normalize(_ cgImage: CGImage) -> CGImage? {
        let w = cgImage.width
        let h = cgImage.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Builds a smooth quadratic Bézier path from top-left image-space stroke points.
    /// Shared by both live canvas preview and final bitmap compositing for 1:1 fidelity.
    public static func buildSmoothPath(points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }

        if points.count == 1 {
            path.move(to: first)
            path.addLine(to: first)
            return path
        }

        if points.count == 2 {
            path.move(to: first)
            path.addLine(to: points[1])
            return path
        }

        path.move(to: first)
        for i in 1..<(points.count - 1) {
            let current = points[i]
            let next = points[i + 1]
            let midpoint = CGPoint(
                x: (current.x + next.x) * 0.5,
                y: (current.y + next.y) * 0.5
            )
            path.addQuadCurve(to: midpoint, control: current)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    /// Composites a smooth brush stroke (points in top-left image pixel coordinates) onto `baseImage`.
    public static func drawBrushStroke(
        on baseImage: CGImage,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) -> CGImage? {
        guard !points.isEmpty else { return baseImage }
        let w = baseImage.width
        let h = baseImage.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }

        // Draw base image upright
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Switch to top-left origin so image coordinates match visual canvas coordinates 1:1
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let cgColor = (color.usingColorSpace(.sRGB) ?? color).cgColor
        let effectiveWidth = max(lineWidth, 1.0)

        if points.count == 1 {
            let p = points[0]
            let r = effectiveWidth * 0.5
            ctx.setFillColor(cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: effectiveWidth, height: effectiveWidth))
        } else {
            ctx.setStrokeColor(cgColor)
            ctx.setLineWidth(effectiveWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(buildSmoothPath(points: points))
            ctx.strokePath()
        }

        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Measures the exact pixel size of multi-line text in image coordinates.
    public static func textContentSize(
        text: String,
        fontSize: CGFloat,
        isBold: Bool,
        fontFamily: String? = nil
    ) -> CGSize {
        let font = makeTextFont(size: fontSize, isBold: isBold, fontFamily: fontFamily)
        let lineH = ceil(font.ascender - font.descender + font.leading)
        let sample = text.isEmpty ? " " : text
        let rect = (sample as NSString).boundingRect(
            with: NSSize(width: 8000, height: 8000),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return CGSize(
            width: max(ceil(rect.width), ceil(fontSize * 0.6)),
            height: max(ceil(rect.height), lineH)
        )
    }

    /// Returns the visual bounding rectangle (including filled pill padding if enabled) in top-left image coordinates.
    public static func boundingRect(for annotation: TextAnnotation) -> CGRect {
        let contentSize = textContentSize(
            text: annotation.text,
            fontSize: annotation.fontSize,
            isBold: annotation.isBold,
            fontFamily: annotation.fontFamily
        )
        let padX = annotation.bgPadX
        let padY = annotation.bgPadY
        return CGRect(
            x: annotation.origin.x - padX,
            y: annotation.origin.y - padY,
            width: contentSize.width + padX * 2,
            height: contentSize.height + padY * 2
        )
    }

    /// Draws a single `TextAnnotation` into a CGContext whose coordinate system is already
    /// in top-left image pixel space (shared 1:1 by live canvas display and final bitmap rendering).
    public static func drawTextAnnotation(_ annotation: TextAnnotation, inImageSpaceContext ctx: CGContext) {
        let trimmed = annotation.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let contentSize = textContentSize(
            text: annotation.text,
            fontSize: annotation.fontSize,
            isBold: annotation.isBold,
            fontFamily: annotation.fontFamily
        )

        ctx.saveGState()
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        // Optional filled rounded pill background
        if let bg = annotation.backgroundColor {
            let pillRect = CGRect(
                x: annotation.origin.x - annotation.bgPadX,
                y: annotation.origin.y - annotation.bgPadY,
                width: contentSize.width + annotation.bgPadX * 2,
                height: contentSize.height + annotation.bgPadY * 2
            )
            let pillPath = CGPath(
                roundedRect: pillRect,
                cornerWidth: annotation.cornerRadius,
                cornerHeight: annotation.cornerRadius,
                transform: nil
            )
            ctx.setFillColor((bg.usingColorSpace(.sRGB) ?? bg).cgColor)
            ctx.addPath(pillPath)
            ctx.fillPath()
        }

        // Draw crisp text glyphs right-side-up in flipped image space
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let font = makeTextFont(size: annotation.fontSize, isBold: annotation.isBold, fontFamily: annotation.fontFamily)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping

        let fg = annotation.foregroundColor.usingColorSpace(.sRGB) ?? annotation.foregroundColor
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fg,
            .paragraphStyle: paragraph
        ]
        let attrStr = NSAttributedString(string: annotation.text, attributes: attributes)
        let drawRect = CGRect(
            x: annotation.origin.x,
            y: annotation.origin.y,
            width: contentSize.width + 8,
            height: contentSize.height + 8
        )
        attrStr.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    /// Composites one or more `TextAnnotation` items onto `baseImage`.
    public static func renderTextAnnotations(_ annotations: [TextAnnotation], on baseImage: CGImage) -> CGImage? {
        guard !annotations.isEmpty else { return baseImage }
        let w = baseImage.width
        let h = baseImage.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }

        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        for annotation in annotations {
            drawTextAnnotation(annotation, inImageSpaceContext: ctx)
        }
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Composites multi-line text (origin in top-left image pixel coordinates) onto `baseImage`.
    public static func drawText(
        on baseImage: CGImage,
        text: String,
        at origin: CGPoint,
        fontSize: CGFloat,
        isBold: Bool,
        color: NSColor,
        hasBackgroundFill: Bool = false,
        fontFamily: String? = nil
    ) -> CGImage? {
        let annotation = TextAnnotation(
            text: text,
            origin: origin,
            fontSize: fontSize,
            isBold: isBold,
            color: color,
            hasBackgroundFill: hasBackgroundFill,
            fontFamily: fontFamily
        )
        return renderTextAnnotations([annotation], on: baseImage)
    }

    public static func makeTextFont(size: CGFloat, isBold: Bool, fontFamily: String? = nil) -> NSFont {
        let effectiveSize = max(size, 4)
        if let family = fontFamily, !family.isEmpty {
            let manager = NSFontManager.shared
            if isBold,
               let boldFont = manager.font(withFamily: family, traits: .boldFontMask, weight: 9, size: effectiveSize) {
                return boldFont
            }
            if let regularFont = manager.font(withFamily: family, traits: [], weight: 5, size: effectiveSize) {
                return regularFont
            }
            if let named = NSFont(name: family, size: effectiveSize) {
                return named
            }
        }
        return NSFont.systemFont(ofSize: effectiveSize, weight: isBold ? .semibold : .regular)
    }

    public static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"
    ]

    /// Scans a folder for supported non-hidden image files, sorted naturally (1, 2, 10...).
    public static func scanImages(inFolder folderURL: URL) -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else {
            return []
        }
        return items
            .filter { url in
                let ext = url.pathExtension.lowercased()
                return supportedExtensions.contains(ext)
            }
            .sorted { a, b in
                a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            }
    }

    /// Rotates the image 90 degrees clockwise.
    public static func rotate90Clockwise(_ baseImage: CGImage) -> CGImage? {
        let w = baseImage.width
        let h = baseImage.height
        guard let ctx = makeContext(width: h, height: w) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(w))
        ctx.rotate(by: -.pi / 2.0)
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Flips the image horizontally (left ↔ right).
    public static func flipHorizontal(_ baseImage: CGImage) -> CGImage? {
        let w = baseImage.width
        let h = baseImage.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }
        ctx.translateBy(x: CGFloat(w), y: 0)
        ctx.scaleBy(x: -1, y: 1)
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Flips the image vertically (top ↕ bottom).
    public static func flipVertical(_ baseImage: CGImage) -> CGImage? {
        let w = baseImage.width
        let h = baseImage.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Crops the image to `rect` (in top-left image pixel coordinates).
    public static func crop(_ baseImage: CGImage, to rect: CGRect) -> CGImage? {
        let imageBounds = CGRect(x: 0, y: 0, width: baseImage.width, height: baseImage.height)
        let rounded = CGRect(
            x: floor(rect.origin.x),
            y: floor(rect.origin.y),
            width: round(rect.size.width),
            height: round(rect.size.height)
        )
        let clamped = rounded.intersection(imageBounds)
        guard clamped.width >= 1, clamped.height >= 1 else { return nil }
        guard let cropped = baseImage.cropping(to: clamped) else { return nil }
        return normalize(cropped)
    }

    /// Encodes a CGImage to exact pixel-for-pixel PNG data.
    public static func pngData(from image: CGImage) -> Data? {
        encode(image: image, typeIdentifier: UTType.png.identifier as CFString)
    }

    /// Encodes a CGImage to exact pixel-for-pixel TIFF data.
    public static func tiffData(from image: CGImage) -> Data? {
        encode(image: image, typeIdentifier: UTType.tiff.identifier as CFString)
    }

    private static func encode(image: CGImage, typeIdentifier: CFString) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, typeIdentifier, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return data as Data
    }
}
