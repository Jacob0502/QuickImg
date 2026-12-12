import AppKit
import Carbon.HIToolbox
import CoreGraphics
import XCTest
@testable import QuickImgCore

final class QuickImgTests: XCTestCase {

    // MARK: - Helpers

    /// Creates a 4-quadrant test image (top-left: Red, top-right: Green, bottom-left: Blue, bottom-right: Yellow).
    private func makeFourQuadrantImage(size: Int = 100) -> CGImage {
        let half = size / 2
        let ctx = ImageProcessor.makeContext(width: size, height: size)!
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: 1, y: -1)

        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: half, height: half))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: half, y: 0, width: half, height: half))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: half, width: half, height: half))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: half, y: half, width: half, height: half))

        ctx.restoreGState()
        return ctx.makeImage()!
    }

    private func makeSolidImage(width: Int, height: Int, color: NSColor) -> CGImage {
        let ctx = ImageProcessor.makeContext(width: width, height: height)!
        ctx.setFillColor((color.usingColorSpace(.sRGB) ?? color).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func pixelRGBA(in image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let normalized = ImageProcessor.normalize(image)!
        let data = normalized.dataProvider!.data!
        let ptr = CFDataGetBytePtr(data)!
        let bytesPerRow = normalized.bytesPerRow
        let offset = y * bytesPerRow + x * 4
        return (ptr[offset], ptr[offset + 1], ptr[offset + 2], ptr[offset + 3])
    }

    private final class InMemoryPNGClipboard: ClipboardStorage {
        private(set) var pngPayload: Data?
        private(set) var tiffPayload: Data?
        private(set) var writeCount: Int = 0

        @discardableResult
        func write(image: CGImage) -> Bool {
            guard let png = ImageProcessor.pngData(from: image),
                  let tiff = ImageProcessor.tiffData(from: image) else {
                return false
            }
            pngPayload = png
            tiffPayload = tiff
            writeCount += 1
            return true
        }

        func readImage() -> CGImage? {
            guard let data = pngPayload else { return nil }
            return ImageProcessor.loadImage(from: data)
        }

        func hasImage() -> Bool {
            pngPayload != nil
        }
    }

    // MARK: - Full Edge-to-Edge Auto-Fill & Zoom Math

    func testFitToViewportFillsEdgeToEdgeIncludingUpscaling() {
        // Large landscape image -> fills width edge-to-edge (padding = 0)
        let fitLarge = CanvasMath.fitToViewport(
            imageSize: CGSize(width: 2000, height: 1000),
            viewportSize: CGSize(width: 800, height: 600)
        )
        XCTAssertEqual(fitLarge.zoom, 0.4, accuracy: 1e-6)
        XCTAssertEqual(fitLarge.offset.x, 0, accuracy: 1e-6)
        XCTAssertEqual(fitLarge.offset.y, 100, accuracy: 1e-6)

        // Small portrait image -> scales UP to fill height edge-to-edge!
        let fitSmall = CanvasMath.fitToViewport(
            imageSize: CGSize(width: 300, height: 400),
            viewportSize: CGSize(width: 800, height: 600)
        )
        XCTAssertEqual(fitSmall.zoom, 1.5, accuracy: 1e-6)
        XCTAssertEqual(fitSmall.offset.y, 0, accuracy: 1e-6)
        XCTAssertEqual(fitSmall.offset.x, 175, accuracy: 1e-6)
    }

    func testClampTransformKeepsImageStrictlyInsideBoundary() {
        let viewport = CGSize(width: 800, height: 600)
        let imgSize = CGSize(width: 400, height: 400)

        // When scaled image fits inside viewport, dragging/scrolling cannot move it off center
        let fitZoomed = ViewportTransform(zoom: 1.0, offset: CGPoint(x: 320, y: -180))
        let clampedFit = CanvasMath.clampTransform(fitZoomed, imageSize: imgSize, viewportSize: viewport)
        XCTAssertEqual(clampedFit.offset.x, 200, accuracy: 1e-6)
        XCTAssertEqual(clampedFit.offset.y, 100, accuracy: 1e-6)

        // When zoomed larger (1200x1200 in 800x600), offset is strictly bounded to [-400, 0] x [-600, 0]
        let pastTopLeft = ViewportTransform(zoom: 3.0, offset: CGPoint(x: 90, y: 120))
        let clampedTL = CanvasMath.clampTransform(pastTopLeft, imageSize: imgSize, viewportSize: viewport)
        XCTAssertEqual(clampedTL.offset.x, 0, accuracy: 1e-6)
        XCTAssertEqual(clampedTL.offset.y, 0, accuracy: 1e-6)

        let pastBottomRight = ViewportTransform(zoom: 3.0, offset: CGPoint(x: -900, y: -850))
        let clampedBR = CanvasMath.clampTransform(pastBottomRight, imageSize: imgSize, viewportSize: viewport)
        XCTAssertEqual(clampedBR.offset.x, -400, accuracy: 1e-6)
        XCTAssertEqual(clampedBR.offset.y, -600, accuracy: 1e-6)

        let validInside = ViewportTransform(zoom: 3.0, offset: CGPoint(x: -150, y: -220))
        let clampedInside = CanvasMath.clampTransform(validInside, imageSize: imgSize, viewportSize: viewport)
        XCTAssertEqual(clampedInside.offset.x, -150, accuracy: 1e-6)
        XCTAssertEqual(clampedInside.offset.y, -220, accuracy: 1e-6)
    }

    func testCursorAnchoredStepZoomKeepsAnchorStationary() {
        let initial = ViewportTransform(zoom: 1.0, offset: CGPoint(x: 120, y: 80))
        let cursorAnchor = CGPoint(x: 317, y: 243)
        let imagePointBefore = CanvasMath.viewToImage(cursorAnchor, transform: initial)

        let zoomedIn = CanvasMath.zoomByStep(current: initial, zoomIn: true, anchorInView: cursorAnchor)
        let imagePointAfterIn = CanvasMath.viewToImage(cursorAnchor, transform: zoomedIn)

        XCTAssertEqual(zoomedIn.zoom, 1.25, accuracy: 1e-6)
        XCTAssertEqual(imagePointBefore.x, imagePointAfterIn.x, accuracy: 1e-6)
        XCTAssertEqual(imagePointBefore.y, imagePointAfterIn.y, accuracy: 1e-6)

        let zoomedBackOut = CanvasMath.zoomByStep(current: zoomedIn, zoomIn: false, anchorInView: cursorAnchor)
        let imagePointAfterOut = CanvasMath.viewToImage(cursorAnchor, transform: zoomedBackOut)

        XCTAssertEqual(zoomedBackOut.zoom, 1.0, accuracy: 1e-6)
        XCTAssertEqual(imagePointBefore.x, imagePointAfterOut.x, accuracy: 1e-6)
        XCTAssertEqual(imagePointBefore.y, imagePointAfterOut.y, accuracy: 1e-6)
    }

    func testTrackpadMagnificationReversibleAndAnchored() {
        let initial = ViewportTransform(zoom: 1.5, offset: CGPoint(x: -40, y: 65))
        let pinchAnchor = CGPoint(x: 180, y: 410)
        let imgPtBefore = CanvasMath.viewToImage(pinchAnchor, transform: initial)

        let afterPinchIn = CanvasMath.zoomByMagnification(current: initial, magnification: 0.35, anchorInView: pinchAnchor)
        let imgPtMid = CanvasMath.viewToImage(pinchAnchor, transform: afterPinchIn)
        XCTAssertGreaterThan(afterPinchIn.zoom, initial.zoom)
        XCTAssertEqual(imgPtBefore.x, imgPtMid.x, accuracy: 1e-6)
        XCTAssertEqual(imgPtBefore.y, imgPtMid.y, accuracy: 1e-6)

        let afterPinchOut = CanvasMath.zoomByMagnification(current: afterPinchIn, magnification: -0.35, anchorInView: pinchAnchor)
        XCTAssertEqual(afterPinchOut.zoom, initial.zoom, accuracy: 1e-6)
        XCTAssertEqual(afterPinchOut.offset.x, initial.offset.x, accuracy: 1e-5)
        XCTAssertEqual(afterPinchOut.offset.y, initial.offset.y, accuracy: 1e-5)
    }

    // MARK: - Image Editing & Transform Operations

    func testFlipAndRotate90Clockwise() {
        let base = makeFourQuadrantImage(size: 100)

        let flippedH = ImageProcessor.flipHorizontal(base)!
        let hTL = pixelRGBA(in: flippedH, x: 25, y: 25)
        let hTR = pixelRGBA(in: flippedH, x: 75, y: 25)
        XCTAssertEqual(hTL.g, 255)
        XCTAssertEqual(hTR.r, 255)

        let flippedV = ImageProcessor.flipVertical(base)!
        let vTL = pixelRGBA(in: flippedV, x: 25, y: 25)
        let vBL = pixelRGBA(in: flippedV, x: 25, y: 75)
        XCTAssertEqual(vTL.b, 255)
        XCTAssertEqual(vBL.r, 255)

        // Rotate 90° clockwise: Red (top-left) -> top-right; Blue (bottom-left) -> top-left
        let rotated = ImageProcessor.rotate90Clockwise(base)!
        let rTL = pixelRGBA(in: rotated, x: 25, y: 25)
        let rTR = pixelRGBA(in: rotated, x: 75, y: 25)
        XCTAssertEqual(rTL.b, 255)
        XCTAssertEqual(rTR.r, 255)
    }

    func testCropUsesTopLeftCoordinates() {
        let base = makeFourQuadrantImage(size: 100)

        let croppedTL = ImageProcessor.crop(base, to: CGRect(x: 0, y: 0, width: 50, height: 50))!
        XCTAssertEqual(croppedTL.width, 50)
        XCTAssertEqual(croppedTL.height, 50)
        let tlPx = pixelRGBA(in: croppedTL, x: 25, y: 25)
        XCTAssertEqual(tlPx.r, 255)
        XCTAssertEqual(tlPx.g, 0)

        let croppedBR = ImageProcessor.crop(base, to: CGRect(x: 50, y: 50, width: 50, height: 50))!
        let brPx = pixelRGBA(in: croppedBR, x: 25, y: 25)
        XCTAssertEqual(brPx.r, 255)
        XCTAssertEqual(brPx.g, 255)
        XCTAssertEqual(brPx.b, 0)
    }

    func testBrushStrokeRendersInTopLeftSpace() {
        let white = makeSolidImage(width: 100, height: 100, color: .white)
        let stroked = ImageProcessor.drawBrushStroke(
            on: white,
            points: [CGPoint(x: 10, y: 20), CGPoint(x: 50, y: 20), CGPoint(x: 90, y: 20)],
            color: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1),
            lineWidth: 10
        )!

        let onStroke = pixelRGBA(in: stroked, x: 50, y: 20)
        let offStroke = pixelRGBA(in: stroked, x: 50, y: 80)

        XCTAssertLessThan(onStroke.r, 20)
        XCTAssertGreaterThan(onStroke.b, 235)
        XCTAssertEqual(offStroke.r, 255)
        XCTAssertEqual(offStroke.g, 255)
        XCTAssertEqual(offStroke.b, 255)
    }

    func testTextRendersRightSideUpInTopRegion() {
        let white = makeSolidImage(width: 240, height: 140, color: .white)
        let rendered = ImageProcessor.drawText(
            on: white,
            text: "测试HELLO",
            at: CGPoint(x: 16, y: 12),
            fontSize: 32,
            isBold: true,
            color: .black
        )!

        var darkPixelsInTopHalf = 0
        var darkPixelsInBottomHalf = 0
        for y in 0..<140 {
            for x in 0..<240 {
                let px = pixelRGBA(in: rendered, x: x, y: y)
                if px.r < 128 && px.g < 128 && px.b < 128 {
                    if y < 70 {
                        darkPixelsInTopHalf += 1
                    } else {
                        darkPixelsInBottomHalf += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(darkPixelsInTopHalf, 100)
        XCTAssertEqual(darkPixelsInBottomHalf, 0)
    }

    func testFilledTextBackgroundAutoContrastAndRendering() {
        let red = NSColor(srgbRed: 250 / 255, green: 81 / 255, blue: 81 / 255, alpha: 1)
        let yellow = NSColor(srgbRed: 255 / 255, green: 195 / 255, blue: 0 / 255, alpha: 1)
        let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let black = NSColor(srgbRed: 25 / 255, green: 25 / 255, blue: 25 / 255, alpha: 1)

        // Red & Black backgrounds -> crisp white text
        let onRed = TextAnnotation.contrastingTextColor(for: red).usingColorSpace(.sRGB)!
        XCTAssertGreaterThan(onRed.redComponent, 0.95)
        XCTAssertGreaterThan(onRed.greenComponent, 0.95)
        XCTAssertGreaterThan(onRed.blueComponent, 0.95)

        let onBlack = TextAnnotation.contrastingTextColor(for: black).usingColorSpace(.sRGB)!
        XCTAssertGreaterThan(onBlack.redComponent, 0.95)

        // Yellow background -> warm chestnut brown text (#663C00), harmonized warm cream-gold fill
        let onYellow = TextAnnotation.contrastingTextColor(for: yellow).usingColorSpace(.sRGB)!
        XCTAssertGreaterThan(onYellow.redComponent, onYellow.blueComponent)
        XCTAssertLessThan(onYellow.redComponent, 0.5)
        XCTAssertLessThan(onYellow.blueComponent, 0.1)

        // White background -> crisp dark charcoal text
        let onWhite = TextAnnotation.contrastingTextColor(for: white).usingColorSpace(.sRGB)!
        XCTAssertLessThan(onWhite.redComponent, 0.2)

        // Chinese calligraphic font options resolve cleanly
        XCTAssertGreaterThan(TextFontOption.available.count, 1)
        if let firstCustom = TextFontOption.available.first(where: { $0.familyName != nil }),
           let family = firstCustom.familyName {
            let resolved = ImageProcessor.makeTextFont(size: 32, isBold: false, fontFamily: family)
            XCTAssertEqual(resolved.familyName, family)
        }

        // Render red-fill white-text pill onto a white canvas and verify red background pixels appear
        let canvas = makeSolidImage(width: 240, height: 140, color: .white)
        let rendered = ImageProcessor.drawText(
            on: canvas,
            text: "重点OK",
            at: CGPoint(x: 30, y: 24),
            fontSize: 28,
            isBold: true,
            color: red,
            hasBackgroundFill: true
        )!

        var redPixels = 0
        for y in 15..<80 {
            for x in 15..<180 {
                let px = pixelRGBA(in: rendered, x: x, y: y)
                if px.r > 220 && px.g < 110 && px.b < 110 {
                    redPixels += 1
                }
            }
        }
        XCTAssertGreaterThan(redPixels, 400, "Filled red pill background should render cleanly")
    }

    @MainActor
    func testTextAnnotationsSelectableEditableMovableRestyleableAndBakeOnFinish() {
        let storage = InMemoryPNGClipboard()
        let doc = ImageDocument(clipboard: storage)
        doc.loadImage(makeSolidImage(width: 240, height: 160, color: .white))
        doc.enterEditing()
        doc.toggleMode(.text)

        // 1. Add text annotation -> remains live & selectable, not yet baked
        let id = doc.upsertTextAnnotation(editingID: nil, text: "okok", origin: CGPoint(x: 20, y: 20), keepSelected: true)!
        XCTAssertEqual(doc.textAnnotations.count, 1)
        XCTAssertEqual(doc.selectedTextID, id)

        // 2. Move annotation
        doc.beginMovingTextAnnotation(id: id)
        doc.moveTextAnnotation(id: id, to: CGPoint(x: 60, y: 40))
        XCTAssertEqual(doc.textAnnotations[0].origin, CGPoint(x: 60, y: 40))

        // 3. Restyle selected annotation live -> turn on Red background fill (红底白字)
        doc.textSettings.color = NSColor(srgbRed: 250 / 255, green: 81 / 255, blue: 81 / 255, alpha: 1)
        doc.textSettings.hasBackgroundFill = true
        XCTAssertTrue(doc.textAnnotations[0].hasBackgroundFill)

        // 4. Re-edit text content in place
        doc.upsertTextAnnotation(editingID: id, text: "太棒了", origin: CGPoint(x: 60, y: 40), keepSelected: true)
        XCTAssertEqual(doc.textAnnotations.count, 1)
        XCTAssertEqual(doc.textAnnotations[0].text, "太棒了")

        // 5. Undo reverts text edit back to "okok"
        doc.undo()
        XCTAssertEqual(doc.textAnnotations[0].text, "okok")

        // 6. Finish editing composites the live text pill onto the final bitmap and puts into clipboard
        doc.finishEditing()
        XCTAssertEqual(doc.sessionMode, .viewing)
        XCTAssertTrue(doc.textAnnotations.isEmpty)
        XCTAssertEqual(storage.writeCount, 1)

        let copied = storage.readImage()!
        var redPixelsNearMovedOrigin = 0
        for y in 30..<95 {
            for x in 45..<170 {
                let px = pixelRGBA(in: copied, x: x, y: y)
                if px.r > 220 && px.g < 110 && px.b < 110 {
                    redPixelsNearMovedOrigin += 1
                }
            }
        }
        XCTAssertGreaterThan(redPixelsNearMovedOrigin, 300)
    }

    // MARK: - Folder Gallery, Strict Viewing vs Editing Mode Separation & Finish-to-Clipboard

    @MainActor
    func testFolderViewingEditingSeparationAndFinishClipboardSync() throws {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("QuickImgFolderTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Save 3 test images named 1.png, 2.png, 10.png to verify natural sorting
        let img1 = makeSolidImage(width: 60, height: 60, color: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        let img2 = makeSolidImage(width: 80, height: 80, color: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        let img10 = makeSolidImage(width: 90, height: 90, color: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))

        try ImageProcessor.pngData(from: img1)!.write(to: tempDir.appendingPathComponent("1.png"))
        try ImageProcessor.pngData(from: img2)!.write(to: tempDir.appendingPathComponent("2.png"))
        try ImageProcessor.pngData(from: img10)!.write(to: tempDir.appendingPathComponent("10.png"))

        let storage = InMemoryPNGClipboard()
        let doc = ImageDocument(clipboard: storage)
        XCTAssertTrue(doc.loadFolder(tempDir))

        // Natural sort order: 1.png, 2.png, 10.png
        XCTAssertEqual(doc.galleryItems.map(\.displayName), ["1.png", "2.png", "10.png"])
        XCTAssertEqual(doc.sessionMode, .viewing)
        XCTAssertEqual(doc.currentIndex, 0)
        XCTAssertEqual(doc.image?.width, 60)

        // Viewing mode: cannot draw or switch to brush tool
        doc.toggleMode(.brush)
        XCTAssertEqual(doc.mode, .pan)
        doc.applyBrushStroke(points: [CGPoint(x: 30, y: 30)])
        XCTAssertEqual(storage.writeCount, 0)

        // Viewing mode: CAN switch left/right and CAN flip
        doc.goToNextImage()
        XCTAssertEqual(doc.currentIndex, 1)
        XCTAssertEqual(doc.image?.width, 80)

        doc.goToPreviousImage()
        XCTAssertEqual(doc.currentIndex, 0)
        doc.flipHorizontal() // Allowed in viewing mode

        // Enter Editing mode: folder switching is strictly LOCKED
        doc.enterEditing()
        XCTAssertEqual(doc.sessionMode, .editing)
        XCTAssertEqual(doc.mode, .brush)
        XCTAssertFalse(doc.canGoNext)

        doc.goToNextImage()
        doc.performShortcutAction(.nextImage)
        XCTAssertEqual(doc.currentIndex, 0, "Must not switch photos while editing")

        // Intermediate edits do NOT write to clipboard until Finish is clicked
        doc.brushSettings.color = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        doc.brushSettings.lineWidth = 20
        doc.applyBrushStroke(points: [CGPoint(x: 10, y: 30), CGPoint(x: 50, y: 30)])
        XCTAssertEqual(storage.writeCount, 0, "Intermediate strokes must not push to clipboard yet")

        // Click Finish -> copies edited image to clipboard and unlocks Viewing mode
        doc.finishEditing()
        XCTAssertEqual(doc.sessionMode, .viewing)
        XCTAssertEqual(storage.writeCount, 1)
        let copied1 = storage.readImage()!
        XCTAssertEqual(copied1.width, 60)
        let strokedPx = pixelRGBA(in: copied1, x: 30, y: 30)
        XCTAssertGreaterThan(strokedPx.b, 230)

        // Now Viewing mode is unlocked -> switch to image #2, edit & finish -> replaces old clipboard image
        doc.goToNextImage()
        XCTAssertEqual(doc.currentIndex, 1)
        doc.enterEditing()
        doc.toggleMode(.crop)
        doc.cropRect = CGRect(x: 0, y: 0, width: 40, height: 40)
        doc.finishEditing()

        XCTAssertEqual(doc.sessionMode, .viewing)
        XCTAssertEqual(storage.writeCount, 2)
        let copied2 = storage.readImage()!
        XCTAssertEqual(copied2.width, 40)
        XCTAssertEqual(copied2.height, 40)

        // Cancel editing restores original without touching clipboard
        doc.goToNextImage()
        XCTAssertEqual(doc.currentIndex, 2)
        XCTAssertEqual(doc.image?.width, 90)
        doc.enterEditing()
        doc.toggleMode(.crop)
        doc.cropRect = CGRect(x: 0, y: 0, width: 30, height: 30)
        doc.applyCrop()
        XCTAssertEqual(doc.image?.width, 30)
        doc.cancelEditing()
        XCTAssertEqual(doc.sessionMode, .viewing)
        XCTAssertEqual(doc.image?.width, 90)
        XCTAssertEqual(storage.writeCount, 2)
    }

    @MainActor
    func testPasteFromClipboardLoadsImage() {
        let storage = InMemoryPNGClipboard()
        let sample = makeFourQuadrantImage(size: 80)
        XCTAssertTrue(storage.write(image: sample))

        let doc = ImageDocument(clipboard: storage)
        XCTAssertTrue(doc.pasteFromClipboard())
        XCTAssertEqual(doc.image?.width, 80)
        XCTAssertEqual(doc.image?.height, 80)
        XCTAssertEqual(doc.sessionMode, .viewing)
    }

    // MARK: - Edit Toolbar Sequential Layout & Brush Standalone Rule

    func testToolbarSequentialAndBrushStandaloneLayouts() {
        let widePlan = ToolbarLayoutCalculator.calculate(availableWidth: 440)
        XCTAssertEqual(widePlan, .sequential(ToolbarAction.allCases))

        let exactFitPlan = ToolbarLayoutCalculator.calculate(availableWidth: 350)
        XCTAssertEqual(exactFitPlan, .sequential(ToolbarAction.allCases))

        // Narrow: cannot fit sequentially -> Brush MUST be listed separately standalone!
        for narrowWidth in [CGFloat(320), CGFloat(220), CGFloat(150), CGFloat(90)] {
            let plan = ToolbarLayoutCalculator.calculate(availableWidth: narrowWidth)
            switch plan {
            case .brushStandalone(let visibleOthers, let overflowed):
                XCTAssertFalse(visibleOthers.contains(.brush))
                XCTAssertFalse(overflowed.contains(.brush))
                let combined = visibleOthers + overflowed
                let expectedOthers = ToolbarAction.allCases.filter { $0 != .brush }
                XCTAssertEqual(combined, expectedOthers)
            default:
                XCTFail("Expected brushStandalone layout at narrow width \(narrowWidth), got \(plan)")
            }
        }
    }

    // MARK: - Customizable Shortcuts & Persistence

    @MainActor
    func testShortcutCustomizationPersistenceAndEquivalence() {
        let suiteName = "QuickImgTests.Shortcuts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ShortcutManager(defaults: defaults)

        // Core 7 default shortcuts
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_Z), modifiers: .command), .undo)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_B), modifiers: []), .brush)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_Equal), modifiers: .command), .zoomIn)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_Equal), modifiers: [.command, .shift]), .zoomIn)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_KeypadPlus), modifiers: .command), .zoomIn)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_Minus), modifiers: .command), .zoomOut)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_LeftArrow), modifiers: []), .previousImage)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_RightArrow), modifiers: []), .nextImage)
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_R), modifiers: []), .rotate)

        // Reserved 5 actions must default to nil (unset)
        XCTAssertNil(manager.combo(for: .enterEdit))
        XCTAssertNil(manager.combo(for: .text))
        XCTAssertNil(manager.combo(for: .crop))
        XCTAssertNil(manager.combo(for: .flipHorizontal))
        XCTAssertNil(manager.combo(for: .flipVertical))
        XCTAssertNil(manager.action(forKeyCode: UInt16(kVK_ANSI_V), modifiers: .command))

        // Customize Brush -> ⌘K and bind a reserved action (Crop) -> ⌘K (replaces Brush)
        let cmdK = KeyCombo(keyCode: UInt16(kVK_ANSI_K), modifiers: .command)
        XCTAssertNil(manager.setShortcut(cmdK, for: .brush))
        XCTAssertEqual(manager.action(forKeyCode: UInt16(kVK_ANSI_K), modifiers: .command), .brush)

        let replaced = manager.setShortcut(cmdK, for: .crop)
        XCTAssertEqual(replaced, .brush)
        XCTAssertNil(manager.combo(for: .brush))
        XCTAssertEqual(manager.combo(for: .crop), cmdK)

        let reloaded = ShortcutManager(defaults: defaults)
        XCTAssertNil(reloaded.combo(for: .brush))
        XCTAssertEqual(reloaded.combo(for: .crop), cmdK)

        reloaded.resetToDefaults()
        XCTAssertEqual(reloaded.combo(for: .brush), ShortcutAction.brush.defaultCombo)
        XCTAssertNil(reloaded.combo(for: .crop))
    }
}
