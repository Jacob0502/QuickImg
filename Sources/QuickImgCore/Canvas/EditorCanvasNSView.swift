import AppKit
import CoreGraphics

private enum CropHandle {
    case topLeft, top, topRight
    case right, bottomRight, bottom
    case bottomLeft, left
    case moveInside
    case drawNew
}

private final class CanvasTextView: NSTextView {
    var onCommitShortcut: (() -> Void)?
    var onCancelShortcut: (() -> Void)?
    var onTextChanged: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // Let IME complete composition before handling Esc/Return if marked text exists
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        // Escape cancels text input
        if event.keyCode == 53 {
            onCancelShortcut?()
            return
        }
        // ⌘ + Return commits text input
        if (event.keyCode == 36 || event.keyCode == 76) && event.modifierFlags.contains(.command) {
            onCommitShortcut?()
            return
        }
        // Native text undo / redo inside inline text box
        let mods = event.modifierFlags.intersection(KeyCombo.relevantModifiers)
        if event.keyCode == 6 && mods == .command {
            undoManager?.undo()
            return
        }
        if event.keyCode == 6 && mods == [.command, .shift] {
            undoManager?.redo()
            return
        }
        super.keyDown(with: event)
    }

    override func didChangeText() {
        super.didChangeText()
        onTextChanged?()
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onTextChanged?()
    }

    override func unmarkText() {
        super.unmarkText()
        onTextChanged?()
    }
}

private final class TextOverlayContainer: NSView {
    let textView: CanvasTextView
    let dragBar: NSView
    let commitButton: NSButton
    let cancelButton: NSButton
    let borderLayer = CAShapeLayer()
    let fillLayer = CAShapeLayer()

    static let dragBarHeight: CGFloat = 19
    static let dragBarGap: CGFloat = 3
    static let dragBarWidth: CGFloat = 66
    static let topChromeHeight: CGFloat = dragBarHeight + dragBarGap

    var padX: CGFloat = 4
    var padY: CGFloat = 4
    var textBoxWidth: CGFloat = 24
    var textBoxHeight: CGFloat = 24
    var boxCornerRadius: CGFloat = 4
    var backgroundFillColor: NSColor? {
        didSet { needsLayout = true }
    }

    var onDragDelta: ((CGPoint) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    private var dragStartInSuperview: CGPoint?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        self.textView = CanvasTextView(frame: .zero)
        self.dragBar = NSView(frame: .zero)
        self.commitButton = NSButton(title: "完成", target: nil, action: nil)
        self.cancelButton = NSButton(title: "取消", target: nil, action: nil)
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.masksToBounds = false

        // Optional filled pill background behind text
        fillLayer.fillColor = NSColor.clear.cgColor
        layer?.addSublayer(fillLayer)

        // Subtle dashed border tightly hugging the text area
        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.strokeColor = AppTheme.accentNSColor.cgColor
        borderLayer.lineWidth = 1.15
        borderLayer.lineDashPattern = [4, 3]
        layer?.addSublayer(borderLayer)

        // Compact floating mini bar above the text box (independent of text width!)
        dragBar.wantsLayer = true
        dragBar.layer?.backgroundColor = AppTheme.accentNSColor.withAlphaComponent(0.95).cgColor
        dragBar.layer?.cornerRadius = 4.5

        let dragGrip = NSTextField(labelWithString: "⠿")
        dragGrip.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        dragGrip.textColor = .white
        dragGrip.frame = NSRect(x: 6, y: 2, width: 14, height: 15)
        dragBar.addSubview(dragGrip)

        configureMiniButton(commitButton, title: "✓", action: #selector(handleCommit))
        configureMiniButton(cancelButton, title: "✕", action: #selector(handleCancel))
        commitButton.toolTip = "完成 (⌘↩)"
        cancelButton.toolTip = "取消 (Esc)"
        dragBar.addSubview(commitButton)
        dragBar.addSubview(cancelButton)
        addSubview(dragBar)

        // Native NSTextView with full IME support
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.insertionPointColor = AppTheme.accentNSColor
        addSubview(textView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureMiniButton(_ button: NSButton, title: String, action: Selector) {
        button.title = title
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        button.contentTintColor = .white
        button.target = self
        button.action = action
    }

    @objc private func handleCommit() { onCommit?() }
    @objc private func handleCancel() { onCancel?() }

    private var textBoxRect: NSRect {
        NSRect(
            x: 0,
            y: Self.topChromeHeight,
            width: textBoxWidth,
            height: textBoxHeight
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard dragBar.frame.contains(local) || textBoxRect.contains(local) else {
            return nil
        }
        return super.hitTest(point)
    }

    override func layout() {
        super.layout()
        dragBar.frame = NSRect(x: 0, y: 0, width: Self.dragBarWidth, height: Self.dragBarHeight)
        commitButton.frame = NSRect(x: 24, y: 0.5, width: 19, height: 18)
        cancelButton.frame = NSRect(x: 44, y: 0.5, width: 19, height: 18)

        let textRect = NSRect(
            x: padX,
            y: Self.topChromeHeight + padY,
            width: max(textBoxWidth - padX * 2 + 4, 12),
            height: max(textBoxHeight - padY * 2 + 2, 14)
        )
        textView.frame = textRect

        let boxRect = textBoxRect
        let cr = min(boxCornerRadius, min(boxRect.width, boxRect.height) * 0.5)
        let boxPath = CGPath(roundedRect: boxRect, cornerWidth: cr, cornerHeight: cr, transform: nil)
        fillLayer.path = boxPath
        if let bg = backgroundFillColor {
            fillLayer.fillColor = (bg.usingColorSpace(.sRGB) ?? bg).cgColor
        } else {
            fillLayer.fillColor = NSColor.clear.cgColor
        }
        borderLayer.path = boxPath
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if dragBar.frame.contains(local) {
            dragStartInSuperview = superview?.convert(event.locationInWindow, from: nil)
            NSCursor.closedHand.push()
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartInSuperview,
              let current = superview?.convert(event.locationInWindow, from: nil) else {
            super.mouseDragged(with: event)
            return
        }
        let delta = CGPoint(x: current.x - start.x, y: current.y - start.y)
        dragStartInSuperview = current
        onDragDelta?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        if dragStartInSuperview != nil {
            dragStartInSuperview = nil
            NSCursor.pop()
            return
        }
        super.mouseUp(with: event)
    }
}

@MainActor
public final class EditorCanvasNSView: NSView, CanvasController {
    public unowned let document: ImageDocument

    private var transform = ViewportTransform()
    private var isAutoFit = true
    private var lastBoundsSize: CGSize = .zero
    private var pendingFitToView = false
    private var lastRenderedImageID: ObjectIdentifier?

    // Hover & space-pan state
    private var hoverPointInView: CGPoint?
    private var isMouseInside = false
    public var isSpacePressed = false {
        didSet {
            if isSpacePressed != oldValue {
                updateCursor()
                needsDisplay = true
            }
        }
    }

    // Active drag states
    private var isPanning = false
    private var panLastPoint: CGPoint = .zero

    private var activeStrokePoints: [CGPoint] = []

    private var activeCropHandle: CropHandle?
    private var cropDragStartImagePoint: CGPoint = .zero
    private var cropStartRect: CGRect = .zero

    // Active text overlay & live text annotation dragging
    private var textOverlay: TextOverlayContainer?
    private var textImageOrigin: CGPoint = .zero
    private var editingTextID: UUID?
    private var draggingTextID: UUID?
    private var draggingTextOriginStart: CGPoint = .zero
    private var draggingTextMouseStart: CGPoint = .zero
    private var hasPushedTextMoveUndo = false

    // Cached subtle checkerboard color for transparent PNGs
    private lazy var checkerboardColor: NSColor = Self.makeCheckerboardColor()

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    public var isEditingText: Bool { textOverlay != nil }

    public init(document: ImageDocument) {
        self.document = document
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        registerForDraggedTypes([.fileURL, .png, .tiff])
        document.canvasController = self
        if document.image != nil {
            pendingFitToView = true
        }
    }

    @objc public func paste(_ sender: Any?) {
        document.pasteFromClipboard()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func syncFromDocument() {
        let currentID = document.image.map { ObjectIdentifier($0) }
        if currentID != lastRenderedImageID {
            lastRenderedImageID = currentID
            if document.image == nil {
                cancelActiveTextIfNeeded()
                activeStrokePoints.removeAll()
            } else if bounds.width > 10 && bounds.height > 10 && pendingFitToView {
                pendingFitToView = false
                fitImageToView()
            }
        }

        if document.mode != .text && textOverlay != nil {
            commitActiveTextIfNeeded()
        }

        updateTextOverlayAppearance()
        updateCursor()
        needsDisplay = true
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let options: NSTrackingArea.Options = [
            .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect
        ]
        addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil))
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let oldSize = lastBoundsSize
        super.setFrameSize(newSize)

        if newSize.width > 1 && newSize.height > 1 && document.image != nil {
            if pendingFitToView || isAutoFit || oldSize.width <= 1 || oldSize.height <= 1 {
                pendingFitToView = false
                isAutoFit = true
                transform = CanvasMath.fitToViewport(
                    imageSize: document.imagePixelSize,
                    viewportSize: newSize,
                    padding: 0,
                    maxInitialZoom: CanvasMath.maxZoom
                )
                publishZoom(showHUD: false)
                updateTextOverlayFrame()
            } else {
                // Even when manually zoomed in, scale proportionally as the user resizes the window
                let imgSize = document.imagePixelSize
                let oldFit = CanvasMath.fitZoom(imageSize: imgSize, viewportSize: oldSize, padding: 0)
                let newFit = CanvasMath.fitZoom(imageSize: imgSize, viewportSize: newSize, padding: 0)
                let ratio = oldFit > 0 ? (newFit / oldFit) : 1.0
                let oldCenter = CGPoint(x: oldSize.width * 0.5, y: oldSize.height * 0.5)
                let centerImgPt = CanvasMath.viewToImage(oldCenter, transform: transform)
                let newZoom = CanvasMath.clampZoom(transform.zoom * ratio)
                let newCenter = CGPoint(x: newSize.width * 0.5, y: newSize.height * 0.5)
                transform = ViewportTransform(
                    zoom: newZoom,
                    offset: CGPoint(
                        x: newCenter.x - centerImgPt.x * newZoom,
                        y: newCenter.y - centerImgPt.y * newZoom
                    )
                )
                clampTransformToBounds(viewportSize: newSize)
                publishZoom(showHUD: false)
                updateTextOverlayFrame()
            }
        }

        lastBoundsSize = newSize
        needsDisplay = true
    }

    // MARK: - CanvasController (Zoom & Fit)

    public func fitImageToView() {
        guard document.image != nil else { return }
        guard bounds.width > 10, bounds.height > 10 else {
            pendingFitToView = true
            isAutoFit = true
            return
        }
        pendingFitToView = false
        isAutoFit = true
        transform = CanvasMath.fitToViewport(
            imageSize: document.imagePixelSize,
            viewportSize: bounds.size,
            padding: 0,
            maxInitialZoom: CanvasMath.maxZoom
        )
        publishZoom(showHUD: false)
        updateTextOverlayFrame()
        needsDisplay = true
    }

    public func zoomFromButton(zoomIn: Bool) {
        guard document.image != nil else { return }
        isAutoFit = false
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        transform = CanvasMath.zoomByStep(current: transform, zoomIn: zoomIn, anchorInView: center)
        clampTransformToBounds()
        publishZoom(showHUD: true)
        updateTextOverlayFrame()
        needsDisplay = true
    }

    /// Requirement #4: Shortcut-triggered zoom uses the live mouse pointer as the exact anchor point!
    public func zoomFromShortcut(zoomIn: Bool) {
        guard document.image != nil else { return }
        isAutoFit = false
        let anchor = currentMouseAnchorInView()
        transform = CanvasMath.zoomByStep(current: transform, zoomIn: zoomIn, anchorInView: anchor)
        clampTransformToBounds()
        publishZoom(showHUD: true)
        updateTextOverlayFrame()
        needsDisplay = true
    }

    private var canPanImage: Bool {
        guard document.image != nil else { return false }
        let img = document.imagePixelSize
        return img.width * transform.zoom > bounds.width + 0.5
            || img.height * transform.zoom > bounds.height + 0.5
    }

    private func clampTransformToBounds(viewportSize: CGSize? = nil) {
        let size = viewportSize ?? bounds.size
        guard document.image != nil, size.width > 1, size.height > 1 else { return }
        transform = CanvasMath.clampTransform(
            transform,
            imageSize: document.imagePixelSize,
            viewportSize: size
        )
    }

    private func currentMouseAnchorInView() -> CGPoint {
        if let window = self.window {
            let mouseInWindow = window.mouseLocationOutsideOfEventStream
            let mouseInView = convert(mouseInWindow, from: nil)
            if bounds.contains(mouseInView) {
                return mouseInView
            }
        }
        if let hover = hoverPointInView, bounds.contains(hover) {
            return hover
        }
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private func publishZoom(showHUD: Bool) {
        let pct = max(Int(round(transform.zoom * 100.0)), 1)
        document.notifyZoomChanged(pct, showHUD: showHUD)
    }

    // MARK: - Native Mac Trackpad Pinch & Scroll Gestures

    public override func magnify(with event: NSEvent) {
        guard document.image != nil else { return }
        isAutoFit = false
        let anchor = convert(event.locationInWindow, from: nil)
        transform = CanvasMath.zoomByMagnification(
            current: transform,
            magnification: event.magnification,
            anchorInView: anchor
        )
        clampTransformToBounds()
        publishZoom(showHUD: true)
        updateTextOverlayFrame()
        needsDisplay = true
    }

    public override func scrollWheel(with event: NSEvent) {
        guard document.image != nil else { return }
        if event.modifierFlags.contains(.command) {
            isAutoFit = false
            let anchor = convert(event.locationInWindow, from: nil)
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.008 : 0.06)
            transform = CanvasMath.zoomByMagnification(
                current: transform,
                magnification: delta,
                anchorInView: anchor
            )
            clampTransformToBounds()
            publishZoom(showHUD: true)
        } else {
            guard canPanImage else { return }
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 12.0
            transform.offset.x += event.scrollingDeltaX * scale
            transform.offset.y += event.scrollingDeltaY * scale
            clampTransformToBounds()
        }
        updateTextOverlayFrame()
        needsDisplay = true
    }

    // MARK: - Mouse Handling

    /// Returns true only when the pointer is directly over the canvas (or its own subviews),
    /// NOT over a floating SwiftUI overlay pill like `ToolOptionsBar`.
    private func isPointDirectlyOverCanvas(_ windowPoint: NSPoint) -> Bool {
        guard let contentView = window?.contentView else { return false }
        let ptInContent = contentView.convert(windowPoint, from: nil)
        guard let hit = contentView.hitTest(ptInContent) else { return false }
        return hit === self || hit.isDescendant(of: self)
    }

    private func handlePointerHover(with event: NSEvent) {
        guard isPointDirectlyOverCanvas(event.locationInWindow) else {
            if isMouseInside {
                isMouseInside = false
                hoverPointInView = nil
                NSCursor.arrow.set()
                if document.isEditing && document.mode == .brush { needsDisplay = true }
            }
            return
        }
        isMouseInside = true
        hoverPointInView = convert(event.locationInWindow, from: nil)
        updateCursor()
        if document.isEditing && document.mode == .brush { needsDisplay = true }
    }

    public override func mouseEntered(with event: NSEvent) {
        handlePointerHover(with: event)
    }

    public override func mouseExited(with event: NSEvent) {
        isMouseInside = false
        hoverPointInView = nil
        NSCursor.arrow.set()
        if document.isEditing && document.mode == .brush { needsDisplay = true }
    }

    public override func mouseMoved(with event: NSEvent) {
        handlePointerHover(with: event)
    }

    public override func mouseDown(with event: NSEvent) {
        guard document.image != nil else { return }
        window?.makeFirstResponder(self)

        let viewPoint = convert(event.locationInWindow, from: nil)
        hoverPointInView = viewPoint

        // Viewing mode: drag pans only when zoomed beyond viewport; editing is disabled
        if document.sessionMode == .viewing {
            if canPanImage {
                isPanning = true
                panLastPoint = viewPoint
                NSCursor.closedHand.set()
            }
            return
        }

        // Editing mode: Space + drag always pans within image bounds
        if isSpacePressed {
            if canPanImage {
                isPanning = true
                panLastPoint = viewPoint
                NSCursor.closedHand.set()
            }
            return
        }

        // In Text or Pan mode during editing, allow selecting, dragging, double-clicking, and deleting live text annotations!
        if document.mode == .text || document.mode == .pan {
            // 1. If inline typing box is currently open, clicking outside its visual bounds commits it first
            if let existing = textOverlay {
                if existing.hitTest(viewPoint) == nil {
                    commitActiveText(keepSelected: false)
                    if let hitAnn = hitTestTextAnnotation(atViewPoint: viewPoint) {
                        document.selectTextAnnotation(id: hitAnn.id)
                        needsDisplay = true
                    }
                }
                return
            }

            // 2. Clicking the top-right ✕ badge on the selected text annotation deletes it
            if let deleteID = hitTestSelectedTextDeleteButton(atViewPoint: viewPoint) {
                document.deleteTextAnnotation(id: deleteID)
                needsDisplay = true
                return
            }

            // 3. Clicking any existing text annotation selects / drags / double-click re-edits it
            if let hitAnn = hitTestTextAnnotation(atViewPoint: viewPoint) {
                if event.clickCount == 2 {
                    document.mode = .text
                    document.selectTextAnnotation(id: hitAnn.id)
                    beginTextInput(at: hitAnn.origin, editing: hitAnn)
                    return
                }
                document.selectTextAnnotation(id: hitAnn.id)
                draggingTextID = hitAnn.id
                draggingTextOriginStart = hitAnn.origin
                draggingTextMouseStart = viewPoint
                hasPushedTextMoveUndo = false
                NSCursor.closedHand.set()
                needsDisplay = true
                return
            }

            // 4. Clicked empty canvas
            if document.selectedTextID != nil {
                document.selectTextAnnotation(id: nil)
                needsDisplay = true
                return
            }

            if document.mode == .text {
                let imgPoint = CanvasMath.viewToImage(viewPoint, transform: transform)
                beginTextInput(at: imgPoint, editing: nil)
                return
            }

            // Pan mode on empty canvas
            if canPanImage {
                isPanning = true
                panLastPoint = viewPoint
                NSCursor.closedHand.set()
            }
            return
        }

        switch document.mode {
        case .pan, .text:
            break

        case .brush:
            let imgPoint = CanvasMath.viewToImage(viewPoint, transform: transform)
            activeStrokePoints = [imgPoint]
            needsDisplay = true

        case .crop:
            let imgPoint = CanvasMath.viewToImage(viewPoint, transform: transform)
            if event.clickCount == 2,
               let rect = document.cropRect,
               rect.contains(imgPoint) {
                document.applyCrop()
                return
            }
            let handle = hitTestCropHandle(atViewPoint: viewPoint)
            activeCropHandle = handle
            cropDragStartImagePoint = imgPoint
            cropStartRect = document.cropRect ?? CGRect(origin: .zero, size: document.imagePixelSize)
            if handle == .drawNew {
                let clampedStart = CGPoint(
                    x: min(max(imgPoint.x, 0), document.imagePixelSize.width),
                    y: min(max(imgPoint.y, 0), document.imagePixelSize.height)
                )
                cropDragStartImagePoint = clampedStart
                document.cropRect = CGRect(origin: clampedStart, size: CGSize(width: 1, height: 1))
                needsDisplay = true
            }
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        guard document.image != nil else { return }
        let viewPoint = convert(event.locationInWindow, from: nil)
        hoverPointInView = viewPoint

        if isPanning {
            transform.offset.x += viewPoint.x - panLastPoint.x
            transform.offset.y += viewPoint.y - panLastPoint.y
            panLastPoint = viewPoint
            clampTransformToBounds()
            updateTextOverlayFrame()
            needsDisplay = true
            return
        }

        if let dragID = draggingTextID, transform.zoom > 0 {
            let dxView = viewPoint.x - draggingTextMouseStart.x
            let dyView = viewPoint.y - draggingTextMouseStart.y
            if !hasPushedTextMoveUndo && hypot(dxView, dyView) >= 2 {
                document.beginMovingTextAnnotation(id: dragID)
                hasPushedTextMoveUndo = true
            }
            if hasPushedTextMoveUndo {
                let newOrigin = CGPoint(
                    x: draggingTextOriginStart.x + dxView / transform.zoom,
                    y: draggingTextOriginStart.y + dyView / transform.zoom
                )
                document.moveTextAnnotation(id: dragID, to: newOrigin)
                needsDisplay = true
            }
            return
        }

        switch document.mode {
        case .brush:
            guard !activeStrokePoints.isEmpty else { return }
            let imgPoint = CanvasMath.viewToImage(viewPoint, transform: transform)
            if let last = activeStrokePoints.last {
                let dist = hypot(imgPoint.x - last.x, imgPoint.y - last.y)
                if dist >= max(0.5 / transform.zoom, 0.4) {
                    activeStrokePoints.append(imgPoint)
                    needsDisplay = true
                }
            }

        case .crop:
            guard let handle = activeCropHandle else { return }
            updateCropRect(handle: handle, currentViewPoint: viewPoint)
            needsDisplay = true

        case .pan, .text:
            break
        }
    }

    public override func mouseUp(with event: NSEvent) {
        if isPanning {
            isPanning = false
            updateCursor()
            return
        }

        if draggingTextID != nil {
            draggingTextID = nil
            hasPushedTextMoveUndo = false
            updateCursor()
            return
        }

        switch document.mode {
        case .brush:
            if !activeStrokePoints.isEmpty {
                let points = activeStrokePoints
                activeStrokePoints.removeAll()
                document.applyBrushStroke(points: points)
                needsDisplay = true
            }

        case .crop:
            if let rect = document.cropRect {
                document.cropRect = CanvasMath.clampedCropRect(
                    rect,
                    imageSize: document.imagePixelSize,
                    minSize: 16
                )
            }
            activeCropHandle = nil
            needsDisplay = true

        case .pan, .text:
            break
        }
    }

    // MARK: - Text Overlay & Selectable Text Annotation Helpers

    private func annotationViewRect(_ annotation: TextAnnotation) -> CGRect {
        let imgRect = ImageProcessor.boundingRect(for: annotation)
        let tl = CanvasMath.imageToView(CGPoint(x: imgRect.minX, y: imgRect.minY), transform: transform)
        let br = CanvasMath.imageToView(CGPoint(x: imgRect.maxX, y: imgRect.maxY), transform: transform)
        return CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
    }

    private func selectedDeleteBadgeCenter(for annotation: TextAnnotation) -> CGPoint {
        let selRect = annotationViewRect(annotation).insetBy(dx: -4, dy: -4)
        return CGPoint(x: selRect.maxX, y: selRect.minY)
    }

    private func hitTestSelectedTextDeleteButton(atViewPoint pt: CGPoint) -> UUID? {
        guard let selID = document.selectedTextID,
              selID != editingTextID,
              let sel = document.textAnnotations.first(where: { $0.id == selID }) else {
            return nil
        }
        let center = selectedDeleteBadgeCenter(for: sel)
        return hypot(pt.x - center.x, pt.y - center.y) <= 11 ? selID : nil
    }

    private func hitTestTextAnnotation(atViewPoint pt: CGPoint) -> TextAnnotation? {
        for ann in document.textAnnotations.reversed() where ann.id != editingTextID {
            let rect = annotationViewRect(ann).insetBy(dx: -6, dy: -6)
            if rect.contains(pt) {
                return ann
            }
        }
        return nil
    }

    private func beginTextInput(at imageOrigin: CGPoint, editing existing: TextAnnotation?) {
        cancelActiveTextIfNeeded()
        textImageOrigin = imageOrigin
        editingTextID = existing?.id

        let container = TextOverlayContainer(frame: .zero)
        if let existing = existing {
            container.textView.string = existing.text
        }
        container.onDragDelta = { [weak self] viewDelta in
            guard let self = self, self.transform.zoom > 0 else { return }
            self.textImageOrigin.x += viewDelta.x / self.transform.zoom
            self.textImageOrigin.y += viewDelta.y / self.transform.zoom
            self.updateTextOverlayFrame()
        }
        container.onCommit = { [weak self] in
            self?.commitActiveText(keepSelected: true)
        }
        container.onCancel = { [weak self] in
            self?.cancelActiveTextIfNeeded()
        }
        container.textView.onCommitShortcut = { [weak self] in
            self?.commitActiveText(keepSelected: true)
        }
        container.textView.onCancelShortcut = { [weak self] in
            self?.cancelActiveTextIfNeeded()
        }
        container.textView.onTextChanged = { [weak self] in
            self?.updateTextOverlayFrame()
        }

        addSubview(container)
        textOverlay = container
        updateTextOverlayAppearance()
        updateTextOverlayFrame()
        window?.makeFirstResponder(container.textView)
        if existing != nil {
            container.textView.setSelectedRange(NSRange(location: container.textView.string.utf16.count, length: 0))
        }
        needsDisplay = true
    }

    public func commitActiveTextIfNeeded() {
        commitActiveText(keepSelected: true)
    }

    private func commitActiveText(keepSelected: Bool) {
        guard let overlay = textOverlay else { return }
        let text = overlay.textView.string
        let origin = textImageOrigin
        let targetID = editingTextID

        overlay.removeFromSuperview()
        textOverlay = nil
        editingTextID = nil
        window?.makeFirstResponder(self)

        document.upsertTextAnnotation(
            editingID: targetID,
            text: text,
            origin: origin,
            keepSelected: keepSelected
        )
        needsDisplay = true
    }

    public func cancelActiveTextIfNeeded() {
        guard let overlay = textOverlay else { return }
        overlay.removeFromSuperview()
        textOverlay = nil
        editingTextID = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    private func updateTextOverlayAppearance() {
        guard let overlay = textOverlay else { return }
        let settings = document.textSettings
        let scaledFontSize = max(settings.fontSize * transform.zoom, 6)
        let font = ImageProcessor.makeTextFont(
            size: scaledFontSize,
            isBold: settings.isBold,
            fontFamily: settings.fontFamily
        )
        let fgColor = settings.effectiveForegroundColor
        overlay.textView.font = font
        overlay.textView.textColor = fgColor
        overlay.textView.insertionPointColor = fgColor
        overlay.textView.typingAttributes = [
            .font: font,
            .foregroundColor: fgColor
        ]
        overlay.backgroundFillColor = settings.effectiveBackgroundColor
        updateTextOverlayFrame()
    }

    private func updateTextOverlayFrame() {
        guard let overlay = textOverlay else { return }
        let settings = document.textSettings
        let scaledFontSize = max(settings.fontSize * transform.zoom, 6)
        let font = ImageProcessor.makeTextFont(
            size: scaledFontSize,
            isBold: settings.isBold,
            fontFamily: settings.fontFamily
        )
        let fgColor = settings.effectiveForegroundColor
        overlay.textView.font = font
        overlay.textView.textColor = fgColor
        overlay.textView.insertionPointColor = fgColor
        overlay.backgroundFillColor = settings.effectiveBackgroundColor

        let text = overlay.textView.string
        let lineH = ceil(font.ascender - font.descender + font.leading)

        // Hug the exact text width tightly (no artificial min-width tail on the right!)
        let contentW: CGFloat
        let contentH: CGFloat
        if text.isEmpty {
            contentW = max(ceil(scaledFontSize * 0.45), 14)
            contentH = lineH
        } else {
            let measured = (text as NSString).boundingRect(
                with: NSSize(width: 4000, height: 4000),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            )
            // Keep trailing empty newline visible if user pressed Return
            let extraLine: CGFloat = text.hasSuffix("\n") ? lineH : 0
            contentW = max(ceil(measured.width), max(ceil(scaledFontSize * 0.45), 14))
            contentH = max(ceil(measured.height) + extraLine, lineH)
        }

        let padX: CGFloat = settings.hasBackgroundFill
            ? max(round(settings.fontSize * 0.26) * transform.zoom, 5)
            : 4
        let padY: CGFloat = settings.hasBackgroundFill
            ? max(round(settings.fontSize * 0.14) * transform.zoom, 3)
            : 3
        let boxW = contentW + padX * 2
        let boxH = contentH + padY * 2

        overlay.padX = padX
        overlay.padY = padY
        overlay.textBoxWidth = boxW
        overlay.textBoxHeight = boxH
        overlay.boxCornerRadius = settings.hasBackgroundFill
            ? max(round(settings.fontSize * 0.22) * transform.zoom, 4)
            : 4

        let topChromeH = TextOverlayContainer.topChromeHeight
        let containerW = max(boxW, TextOverlayContainer.dragBarWidth)
        let viewOrigin = CanvasMath.imageToView(textImageOrigin, transform: transform)

        // Align textView's (0,0) EXACTLY with viewOrigin so live & committed pills match 1:1
        overlay.frame = NSRect(
            x: viewOrigin.x - padX,
            y: viewOrigin.y - topChromeH - padY,
            width: containerW,
            height: boxH + topChromeH
        )
        overlay.needsLayout = true
    }

    // MARK: - Crop Interaction Math

    private func hitTestCropHandle(atViewPoint point: CGPoint) -> CropHandle {
        guard let rect = document.cropRect else { return .drawNew }
        let tl = CanvasMath.imageToView(CGPoint(x: rect.minX, y: rect.minY), transform: transform)
        let br = CanvasMath.imageToView(CGPoint(x: rect.maxX, y: rect.maxY), transform: transform)
        let viewRect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)

        let r: CGFloat = 11
        let handles: [(CropHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: viewRect.minX, y: viewRect.minY)),
            (.topRight, CGPoint(x: viewRect.maxX, y: viewRect.minY)),
            (.bottomLeft, CGPoint(x: viewRect.minX, y: viewRect.maxY)),
            (.bottomRight, CGPoint(x: viewRect.maxX, y: viewRect.maxY)),
            (.top, CGPoint(x: viewRect.midX, y: viewRect.minY)),
            (.bottom, CGPoint(x: viewRect.midX, y: viewRect.maxY)),
            (.left, CGPoint(x: viewRect.minX, y: viewRect.midY)),
            (.right, CGPoint(x: viewRect.maxX, y: viewRect.midY))
        ]
        for (handle, pt) in handles {
            if hypot(point.x - pt.x, point.y - pt.y) <= r {
                return handle
            }
        }
        // Edge strip hit-testing for effortless dragging
        if abs(point.x - viewRect.minX) <= 7 && point.y >= viewRect.minY && point.y <= viewRect.maxY {
            return .left
        }
        if abs(point.x - viewRect.maxX) <= 7 && point.y >= viewRect.minY && point.y <= viewRect.maxY {
            return .right
        }
        if abs(point.y - viewRect.minY) <= 7 && point.x >= viewRect.minX && point.x <= viewRect.maxX {
            return .top
        }
        if abs(point.y - viewRect.maxY) <= 7 && point.x >= viewRect.minX && point.x <= viewRect.maxX {
            return .bottom
        }
        if viewRect.contains(point) {
            return .moveInside
        }
        return .drawNew
    }

    private func updateCropRect(handle: CropHandle, currentViewPoint: CGPoint) {
        let imgSize = document.imagePixelSize
        let currentImg = CanvasMath.viewToImage(currentViewPoint, transform: transform)
        let clampedX = min(max(currentImg.x, 0), imgSize.width)
        let clampedY = min(max(currentImg.y, 0), imgSize.height)
        let minDim = min(CGFloat(16), min(imgSize.width, imgSize.height))

        var minX = cropStartRect.minX
        var maxX = cropStartRect.maxX
        var minY = cropStartRect.minY
        var maxY = cropStartRect.maxY

        switch handle {
        case .moveInside:
            let dx = currentImg.x - cropDragStartImagePoint.x
            let dy = currentImg.y - cropDragStartImagePoint.y
            let moved = CGRect(
                x: cropStartRect.origin.x + dx,
                y: cropStartRect.origin.y + dy,
                width: cropStartRect.width,
                height: cropStartRect.height
            )
            document.cropRect = CanvasMath.clampedCropRect(moved, imageSize: imgSize, minSize: minDim)
            return

        case .drawNew:
            let r = CGRect(
                x: min(cropDragStartImagePoint.x, clampedX),
                y: min(cropDragStartImagePoint.y, clampedY),
                width: max(abs(clampedX - cropDragStartImagePoint.x), 1),
                height: max(abs(clampedY - cropDragStartImagePoint.y), 1)
            )
            document.cropRect = r
            return

        case .topLeft:
            minX = min(clampedX, maxX - minDim)
            minY = min(clampedY, maxY - minDim)
        case .top:
            minY = min(clampedY, maxY - minDim)
        case .topRight:
            maxX = max(clampedX, minX + minDim)
            minY = min(clampedY, maxY - minDim)
        case .right:
            maxX = max(clampedX, minX + minDim)
        case .bottomRight:
            maxX = max(clampedX, minX + minDim)
            maxY = max(clampedY, minY + minDim)
        case .bottom:
            maxY = max(clampedY, minY + minDim)
        case .bottomLeft:
            minX = min(clampedX, maxX - minDim)
            maxY = max(clampedY, minY + minDim)
        case .left:
            minX = min(clampedX, maxX - minDim)
        }

        document.cropRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - Cursors

    private func updateCursor() {
        guard isMouseInside, document.image != nil else { return }
        if isPanning || draggingTextID != nil {
            NSCursor.closedHand.set()
            return
        }
        if document.sessionMode == .viewing {
            if canPanImage {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
            return
        }
        if isSpacePressed {
            if canPanImage {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
            return
        }

        // Hovering live text annotations (or delete badge) in Text or Pan mode
        if (document.mode == .text || document.mode == .pan), let pt = hoverPointInView {
            if hitTestSelectedTextDeleteButton(atViewPoint: pt) != nil {
                NSCursor.pointingHand.set()
                return
            }
            if hitTestTextAnnotation(atViewPoint: pt) != nil {
                NSCursor.openHand.set()
                return
            }
        }

        switch document.mode {
        case .pan:
            if canPanImage {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        case .brush:
            NSCursor.crosshair.set()
        case .text:
            NSCursor.iBeam.set()
        case .crop:
            guard let pt = hoverPointInView else {
                NSCursor.crosshair.set()
                return
            }
            switch hitTestCropHandle(atViewPoint: pt) {
            case .left, .right:
                NSCursor.resizeLeftRight.set()
            case .top, .bottom:
                NSCursor.resizeUpDown.set()
            case .moveInside:
                NSCursor.openHand.set()
            default:
                NSCursor.crosshair.set()
            }
        }
    }

    // MARK: - Drawing

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Strictly clip all drawing to the canvas viewport (never bleed over toolbar)
        ctx.saveGState()
        ctx.clip(to: bounds)
        defer { ctx.restoreGState() }

        // Clean flat WeChat-style adaptive viewer backdrop (#F3F3F3 / #1F1F1F)
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bgColor = isDark
            ? NSColor(calibratedWhite: 0.125, alpha: 1)
            : NSColor(calibratedWhite: 0.945, alpha: 1)
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(bounds)

        guard let cgImage = document.image else { return }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let destRect = CanvasMath.imageRectInView(imageSize: imageSize, transform: transform)

        // Draw image flat and edge-to-edge (no Photoshop-style drop shadow frame)
        ctx.saveGState()
        ctx.clip(to: destRect)

        // Draw CGImage upright inside flipped NSView
        ctx.saveGState()
        ctx.translateBy(x: destRect.minX, y: destRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = transform.zoom > 4.0 ? .none : .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: destRect.width, height: destRect.height))
        ctx.restoreGState()

        // Live in-progress brush stroke (clipped to image bounds to match final bitmap 1:1)
        if document.isEditing && !activeStrokePoints.isEmpty {
            ctx.saveGState()
            ctx.translateBy(x: transform.offset.x, y: transform.offset.y)
            ctx.scaleBy(x: transform.zoom, y: transform.zoom)
            ctx.setShouldAntialias(true)
            let cgColor = (document.brushSettings.color.usingColorSpace(.sRGB) ?? document.brushSettings.color).cgColor
            let lineWidth = max(document.brushSettings.lineWidth, 1.0)
            if activeStrokePoints.count == 1 {
                let p = activeStrokePoints[0]
                let r = lineWidth * 0.5
                ctx.setFillColor(cgColor)
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: lineWidth, height: lineWidth))
            } else {
                ctx.setStrokeColor(cgColor)
                ctx.setLineWidth(lineWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.addPath(ImageProcessor.buildSmoothPath(points: activeStrokePoints))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        // Live selectable text annotations (rendered using exact shared ImageProcessor pipeline)
        if document.isEditing && !document.textAnnotations.isEmpty {
            ctx.saveGState()
            ctx.translateBy(x: transform.offset.x, y: transform.offset.y)
            ctx.scaleBy(x: transform.zoom, y: transform.zoom)
            for annotation in document.textAnnotations where annotation.id != editingTextID {
                ImageProcessor.drawTextAnnotation(annotation, inImageSpaceContext: ctx)
            }
            ctx.restoreGState()
        }

        ctx.restoreGState() // end image clip

        // Selection box & top-right delete badge for currently selected TextAnnotation
        if document.isEditing,
           let selID = document.selectedTextID,
           selID != editingTextID,
           let sel = document.textAnnotations.first(where: { $0.id == selID }) {
            drawSelectedTextOverlay(ctx: ctx, annotation: sel)
        }

        // Crop overlay (Editing mode only)
        if document.isEditing && document.mode == .crop, let cropRect = document.cropRect {
            drawCropOverlay(ctx: ctx, imageDestRect: destRect, cropRectInImage: cropRect)
        }

        // Crisp live Brush size preview ring on hover (Editing mode only)
        if document.isEditing && document.mode == .brush && !isSpacePressed && !isPanning,
           let pt = hoverPointInView, isMouseInside {
            let diameter = max(document.brushSettings.lineWidth * transform.zoom, 6)
            let ringRect = CGRect(
                x: pt.x - diameter * 0.5,
                y: pt.y - diameter * 0.5,
                width: diameter,
                height: diameter
            )
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(2.0)
            ctx.strokeEllipse(in: ringRect)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokeEllipse(in: ringRect)
            ctx.restoreGState()
        }
    }

    private func drawSelectedTextOverlay(ctx: CGContext, annotation: TextAnnotation) {
        let selRect = annotationViewRect(annotation).insetBy(dx: -4, dy: -4)

        ctx.saveGState()
        ctx.setShouldAntialias(true)

        // Subtle dashed green selection box
        let borderPath = CGPath(roundedRect: selRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.setStrokeColor(AppTheme.accentNSColor.cgColor)
        ctx.setLineWidth(1.25)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.addPath(borderPath)
        ctx.strokePath()

        // Top-right crisp circular ✕ delete badge
        let badgeCenter = selectedDeleteBadgeCenter(for: annotation)
        let r: CGFloat = 8
        let circleRect = CGRect(x: badgeCenter.x - r, y: badgeCenter.y - r, width: r * 2, height: r * 2)
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setFillColor(NSColor(srgbRed: 240 / 255, green: 72 / 255, blue: 72 / 255, alpha: 0.96).cgColor)
        ctx.fillEllipse(in: circleRect)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: circleRect)

        // Crisp white × glyph
        let d: CGFloat = 3.2
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.4)
        ctx.move(to: CGPoint(x: badgeCenter.x - d, y: badgeCenter.y - d))
        ctx.addLine(to: CGPoint(x: badgeCenter.x + d, y: badgeCenter.y + d))
        ctx.move(to: CGPoint(x: badgeCenter.x + d, y: badgeCenter.y - d))
        ctx.addLine(to: CGPoint(x: badgeCenter.x - d, y: badgeCenter.y + d))
        ctx.strokePath()

        ctx.restoreGState()
    }

    private func drawCropOverlay(ctx: CGContext, imageDestRect: CGRect, cropRectInImage: CGRect) {
        let tl = CanvasMath.imageToView(CGPoint(x: cropRectInImage.minX, y: cropRectInImage.minY), transform: transform)
        let br = CanvasMath.imageToView(CGPoint(x: cropRectInImage.maxX, y: cropRectInImage.maxY), transform: transform)
        let cropViewRect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)

        // Dim outside crop area
        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(imageDestRect)
        maskPath.addRect(cropViewRect)
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Rule of thirds subtle grid
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(0.75)
        for i in 1...2 {
            let x = cropViewRect.minX + cropViewRect.width * CGFloat(i) / 3.0
            let y = cropViewRect.minY + cropViewRect.height * CGFloat(i) / 3.0
            ctx.move(to: CGPoint(x: x, y: cropViewRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: cropViewRect.maxY))
            ctx.move(to: CGPoint(x: cropViewRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: cropViewRect.maxX, y: y))
        }
        ctx.strokePath()

        // Crisp white crop border
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(cropViewRect)

        // 8 crisp grab handles
        let handlePoints: [CGPoint] = [
            CGPoint(x: cropViewRect.minX, y: cropViewRect.minY),
            CGPoint(x: cropViewRect.midX, y: cropViewRect.minY),
            CGPoint(x: cropViewRect.maxX, y: cropViewRect.minY),
            CGPoint(x: cropViewRect.maxX, y: cropViewRect.midY),
            CGPoint(x: cropViewRect.maxX, y: cropViewRect.maxY),
            CGPoint(x: cropViewRect.midX, y: cropViewRect.maxY),
            CGPoint(x: cropViewRect.minX, y: cropViewRect.maxY),
            CGPoint(x: cropViewRect.minX, y: cropViewRect.midY)
        ]
        for pt in handlePoints {
            let dotRect = CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: dotRect)
            ctx.setStrokeColor(AppTheme.accentNSColor.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: dotRect)
        }

        // Compact dimension pill
        let wPx = max(Int(round(cropRectInImage.width)), 1)
        let hPx = max(Int(round(cropRectInImage.height)), 1)
        let badgeText = "\(wPx) × \(hPx) px" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let textSize = badgeText.size(withAttributes: attrs)
        let pillW = textSize.width + 14
        let pillH = textSize.height + 6
        let pillY = cropViewRect.minY - pillH - 8 >= 8 ? cropViewRect.minY - pillH - 8 : cropViewRect.minY + 8
        let pillX = min(max(cropViewRect.minX, 8), max(bounds.width - pillW - 8, 8))
        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)

        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.72).cgColor)
        ctx.addPath(pillPath)
        ctx.fillPath()

        badgeText.draw(
            at: CGPoint(x: pillRect.minX + 7, y: pillRect.minY + 3),
            withAttributes: attrs
        )

        ctx.restoreGState()
    }

    // MARK: - Drag & Drop Support

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let pb = sender.draggingPasteboard
        if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || pb.availableType(from: [.png, .tiff]) != nil {
            return .copy
        }
        return []
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            return document.loadURLs(urls)
        }
        if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
           let img = ImageProcessor.loadImage(from: data) {
            document.loadImage(img, displayName: "拖入的图片", notice: "已载入图片")
            return true
        }
        return false
    }

    private static func makeCheckerboardColor() -> NSColor {
        let tileSize: CGFloat = 16
        let image = NSImage(size: NSSize(width: tileSize, height: tileSize))
        image.lockFocus()
        NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: tileSize, height: tileSize).fill()
        NSColor(calibratedWhite: 0.87, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: tileSize / 2, height: tileSize / 2).fill()
        NSRect(x: tileSize / 2, y: tileSize / 2, width: tileSize / 2, height: tileSize / 2).fill()
        image.unlockFocus()
        return NSColor(patternImage: image)
    }
}
