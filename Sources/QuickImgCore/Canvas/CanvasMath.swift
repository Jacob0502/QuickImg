import CoreGraphics
import Foundation

public struct ViewportTransform: Equatable {
    public var zoom: CGFloat
    public var offset: CGPoint

    public init(zoom: CGFloat = 1.0, offset: CGPoint = .zero) {
        self.zoom = zoom
        self.offset = offset
    }
}

public enum CanvasMath {
    public static let minZoom: CGFloat = 0.05
    public static let maxZoom: CGFloat = 32.0
    public static let shortcutZoomFactor: CGFloat = 1.25

    public static func clampZoom(_ zoom: CGFloat) -> CGFloat {
        min(max(zoom, minZoom), maxZoom)
    }

    public static func imageToView(_ imagePoint: CGPoint, transform: ViewportTransform) -> CGPoint {
        CGPoint(
            x: transform.offset.x + imagePoint.x * transform.zoom,
            y: transform.offset.y + imagePoint.y * transform.zoom
        )
    }

    public static func viewToImage(_ viewPoint: CGPoint, transform: ViewportTransform) -> CGPoint {
        guard transform.zoom > 0 else { return .zero }
        return CGPoint(
            x: (viewPoint.x - transform.offset.x) / transform.zoom,
            y: (viewPoint.y - transform.offset.y) / transform.zoom
        )
    }

    public static func imageRectInView(imageSize: CGSize, transform: ViewportTransform) -> CGRect {
        CGRect(
            x: transform.offset.x,
            y: transform.offset.y,
            width: imageSize.width * transform.zoom,
            height: imageSize.height * transform.zoom
        )
    }

    /// Zooms to `targetZoom` while keeping `anchorInView` pinned to the exact same image pixel.
    public static func zoomAnchored(
        current: ViewportTransform,
        targetZoom: CGFloat,
        anchorInView: CGPoint
    ) -> ViewportTransform {
        let clampedZoom = clampZoom(targetZoom)
        guard current.zoom > 0 else {
            return ViewportTransform(zoom: clampedZoom, offset: current.offset)
        }
        let imagePoint = viewToImage(anchorInView, transform: current)
        let newOffset = CGPoint(
            x: anchorInView.x - imagePoint.x * clampedZoom,
            y: anchorInView.y - imagePoint.y * clampedZoom
        )
        return ViewportTransform(zoom: clampedZoom, offset: newOffset)
    }

    /// Native macOS trackpad pinch magnification zoom (reversible exp scaling anchored at cursor).
    public static func zoomByMagnification(
        current: ViewportTransform,
        magnification: CGFloat,
        anchorInView: CGPoint
    ) -> ViewportTransform {
        let clampedMag = min(max(magnification, -2.0), 2.0)
        let targetZoom = current.zoom * exp(clampedMag)
        return zoomAnchored(current: current, targetZoom: targetZoom, anchorInView: anchorInView)
    }

    /// Step zoom used by shortcuts (cursor-anchored) or toolbar buttons (center-anchored).
    public static func zoomByStep(
        current: ViewportTransform,
        zoomIn: Bool,
        stepFactor: CGFloat = shortcutZoomFactor,
        anchorInView: CGPoint
    ) -> ViewportTransform {
        let targetZoom = zoomIn ? current.zoom * stepFactor : current.zoom / stepFactor
        return zoomAnchored(current: current, targetZoom: targetZoom, anchorInView: anchorInView)
    }

    /// Returns the exact zoom factor that makes `imageSize` fill `viewportSize` (aspect-fit).
    public static func fitZoom(
        imageSize: CGSize,
        viewportSize: CGSize,
        padding: CGFloat = 0,
        maxInitialZoom: CGFloat = maxZoom
    ) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return 1.0
        }
        let availW = max(viewportSize.width - padding * 2, 1)
        let availH = max(viewportSize.height - padding * 2, 1)
        let scaleX = availW / imageSize.width
        let scaleY = availH / imageSize.height
        return clampZoom(min(scaleX, scaleY, maxInitialZoom))
    }

    /// Fits an image edge-to-edge inside a viewport (scales both up and down to fill cleanly) and centers it.
    public static func fitToViewport(
        imageSize: CGSize,
        viewportSize: CGSize,
        padding: CGFloat = 0,
        maxInitialZoom: CGFloat = maxZoom
    ) -> ViewportTransform {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return ViewportTransform(zoom: 1.0, offset: .zero)
        }
        let zoom = fitZoom(
            imageSize: imageSize,
            viewportSize: viewportSize,
            padding: padding,
            maxInitialZoom: maxInitialZoom
        )
        let scaledW = imageSize.width * zoom
        let scaledH = imageSize.height * zoom
        let offset = CGPoint(
            x: (viewportSize.width - scaledW) / 2.0,
            y: (viewportSize.height - scaledH) / 2.0
        )
        return ViewportTransform(zoom: zoom, offset: offset)
    }

    /// Clamps pan offset strictly inside the viewing/editing viewport boundary:
    /// - When the scaled image fits within the viewport along an axis, keeps it centered.
    /// - When zoomed larger than the viewport, clamps edges flush with `[viewport - scaled, 0]`.
    public static func clampTransform(
        _ transform: ViewportTransform,
        imageSize: CGSize,
        viewportSize: CGSize
    ) -> ViewportTransform {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return transform
        }
        let scaledW = imageSize.width * transform.zoom
        let scaledH = imageSize.height * transform.zoom

        let clampedX: CGFloat
        if scaledW <= viewportSize.width {
            clampedX = (viewportSize.width - scaledW) * 0.5
        } else {
            clampedX = min(0, max(viewportSize.width - scaledW, transform.offset.x))
        }

        let clampedY: CGFloat
        if scaledH <= viewportSize.height {
            clampedY = (viewportSize.height - scaledH) * 0.5
        } else {
            clampedY = min(0, max(viewportSize.height - scaledH, transform.offset.y))
        }

        return ViewportTransform(zoom: transform.zoom, offset: CGPoint(x: clampedX, y: clampedY))
    }

    /// Clamps a crop rect inside `[0, imageSize]` respecting minimum crop dimensions.
    public static func clampedCropRect(
        _ rect: CGRect,
        imageSize: CGSize,
        minSize: CGFloat = 16
    ) -> CGRect {
        let maxW = max(imageSize.width, 1)
        let maxH = max(imageSize.height, 1)
        let effMinW = min(minSize, maxW)
        let effMinH = min(minSize, maxH)

        var r = rect.standardized
        r.size.width = min(max(r.size.width, effMinW), maxW)
        r.size.height = min(max(r.size.height, effMinH), maxH)
        r.origin.x = min(max(r.origin.x, 0), maxW - r.size.width)
        r.origin.y = min(max(r.origin.y, 0), maxH - r.size.height)
        return r
    }
}
