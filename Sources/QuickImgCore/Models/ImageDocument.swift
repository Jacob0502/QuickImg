import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

public struct GalleryItem: Identifiable {
    public let id = UUID()
    public let url: URL?
    public var displayName: String
    public var cachedImage: CGImage?
    public var isEdited: Bool = false

    public init(url: URL?, displayName: String, cachedImage: CGImage? = nil, isEdited: Bool = false) {
        self.url = url
        self.displayName = displayName
        self.cachedImage = cachedImage
        self.isEdited = isEdited
    }
}

@MainActor
public protocol CanvasController: AnyObject {
    func fitImageToView()
    func zoomFromButton(zoomIn: Bool)
    func zoomFromShortcut(zoomIn: Bool)
    func commitActiveTextIfNeeded()
    func cancelActiveTextIfNeeded()
    var isEditingText: Bool { get }
}

@MainActor
public final class ImageDocument: ObservableObject {
    @Published public private(set) var sessionMode: AppSessionMode = .viewing
    @Published public private(set) var galleryItems: [GalleryItem] = []
    @Published public private(set) var currentIndex: Int = 0
    @Published public private(set) var image: CGImage?
    @Published public private(set) var undoCount: Int = 0

    @Published public var mode: EditorMode = .pan
    @Published public var brushSettings = BrushSettings()
    @Published public var textSettings = TextSettings() {
        didSet {
            guard !isSyncingTextSettings else { return }
            syncTextSettingsToSelectedAnnotation()
        }
    }
    @Published public private(set) var textAnnotations: [TextAnnotation] = []
    @Published public var selectedTextID: UUID?
    @Published public var cropRect: CGRect?

    @Published public var zoomDisplayPercent: Int = 100
    @Published public var showZoomHUD: Bool = false
    @Published public var isPinnedOnTop: Bool = false
    @Published public private(set) var clipboardSyncCount: Int = 0
    @Published public var statusNotice: String?
    @Published public var isShowingShortcutSettings: Bool = false
    @Published public var hasClipboardImage: Bool = false

    public weak var canvasController: CanvasController?

    private struct EditSnapshot {
        let image: CGImage
        let textAnnotations: [TextAnnotation]
    }

    private var undoStack: [EditSnapshot] = []
    private var editSessionOriginalImage: CGImage?
    private var isSyncingTextSettings = false
    private let maxUndoSteps = 40
    private let clipboard: ClipboardStorage
    private var noticeTask: Task<Void, Never>?
    private var zoomHUDTask: Task<Void, Never>?

    public var hasImage: Bool { image != nil }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var isViewing: Bool { sessionMode == .viewing }
    public var isEditing: Bool { sessionMode == .editing }

    public var canGoPrevious: Bool {
        sessionMode == .viewing && currentIndex > 0 && galleryItems.count > 1
    }

    public var canGoNext: Bool {
        sessionMode == .viewing && currentIndex + 1 < galleryItems.count
    }

    public var galleryCounterText: String? {
        guard galleryItems.count > 1 else { return nil }
        return "\(currentIndex + 1) / \(galleryItems.count)"
    }

    public var currentGalleryItem: GalleryItem? {
        galleryItems.indices.contains(currentIndex) ? galleryItems[currentIndex] : nil
    }

    public var currentFolderDisplayPath: String? {
        guard let url = currentGalleryItem?.url else { return nil }
        return (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    public func jumpToGalleryIndex(_ index: Int) {
        guard sessionMode == .viewing else { return }
        selectGalleryIndex(index)
    }

    public func revealCurrentInFinder() {
        guard let url = currentGalleryItem?.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public var imagePixelSize: CGSize {
        guard let image = image else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    public init(clipboard: ClipboardStorage = ClipboardService()) {
        self.clipboard = clipboard
        refreshClipboardAvailability()
    }

    public func refreshClipboardAvailability() {
        hasClipboardImage = clipboard.hasImage()
    }

    // MARK: - Loading Images & Folders

    public func loadImage(_ newImage: CGImage, displayName: String = "剪贴板图片", notice: String? = nil) {
        if sessionMode == .editing {
            showNotice("请先点击「完成」或「取消」退出编辑")
            return
        }
        canvasController?.cancelActiveTextIfNeeded()
        cropRect = nil
        mode = .pan
        undoStack.removeAll()
        undoCount = 0

        let item = GalleryItem(url: nil, displayName: displayName, cachedImage: newImage)
        galleryItems = [item]
        currentIndex = 0
        image = newImage
        canvasController?.fitImageToView()
        if let notice = notice {
            showNotice(notice)
        }
    }

    @discardableResult
    public func loadFolder(_ folderURL: URL) -> Bool {
        if sessionMode == .editing {
            showNotice("请先完成当前编辑再切换文件夹")
            return false
        }
        let imageURLs = ImageProcessor.scanImages(inFolder: folderURL)
        guard !imageURLs.isEmpty else {
            showNotice("该文件夹内没有可支持的图片")
            return false
        }
        let items = imageURLs.map { GalleryItem(url: $0, displayName: $0.lastPathComponent) }
        return openGallery(items: items, startIndex: 0, notice: "已载入 \(items.count) 张图片")
    }

    @discardableResult
    public func loadURLs(_ urls: [URL]) -> Bool {
        if sessionMode == .editing {
            showNotice("请先完成当前编辑再打开其他图片")
            return false
        }
        guard !urls.isEmpty else { return false }

        // Single directory -> scan entire folder
        if urls.count == 1 {
            let url = urls[0]
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return loadFolder(url)
            }
            return loadFromURL(url)
        }

        // Multiple dropped items -> collect all images (expanding folders)
        var collected: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                collected.append(contentsOf: ImageProcessor.scanImages(inFolder: url))
            } else if ImageProcessor.supportedExtensions.contains(url.pathExtension.lowercased()) {
                collected.append(url)
            }
        }
        guard !collected.isEmpty else {
            showNotice("未找到支持的图片文件")
            return false
        }
        let items = collected.map { GalleryItem(url: $0, displayName: $0.lastPathComponent) }
        return openGallery(items: items, startIndex: 0, notice: items.count > 1 ? "已载入 \(items.count) 张图片" : nil)
    }

    /// Opens a single image file and automatically discovers sibling images in the same folder
    /// so left/right browsing immediately works.
    @discardableResult
    public func loadFromURL(_ url: URL) -> Bool {
        if sessionMode == .editing {
            showNotice("请先完成当前编辑再打开其他图片")
            return false
        }
        guard let loaded = ImageProcessor.loadImage(from: url) else {
            showNotice("无法打开该图片文件")
            return false
        }

        let parentFolder = url.deletingLastPathComponent()
        let siblingURLs = ImageProcessor.scanImages(inFolder: parentFolder)
        let standardizedTarget = url.standardizedFileURL

        if let foundIndex = siblingURLs.firstIndex(where: { $0.standardizedFileURL == standardizedTarget }) {
            var items = siblingURLs.map { GalleryItem(url: $0, displayName: $0.lastPathComponent) }
            items[foundIndex].cachedImage = loaded
            return openGallery(items: items, startIndex: foundIndex, notice: nil)
        } else {
            let item = GalleryItem(url: url, displayName: url.lastPathComponent, cachedImage: loaded)
            return openGallery(items: [item], startIndex: 0, notice: nil)
        }
    }

    @discardableResult
    public func pasteFromClipboard() -> Bool {
        if sessionMode == .editing {
            showNotice("编辑模式下无法替换图片，请先完成编辑")
            return false
        }
        guard let pasted = clipboard.readImage() else {
            showNotice("剪贴板中没有可用图片")
            return false
        }
        loadImage(pasted, displayName: "剪贴板图片", notice: "已从剪贴板载入图片")
        return true
    }

    public func openFileOrFolderPanel(directoriesOnly: Bool = false) {
        if sessionMode == .editing {
            showNotice("请先完成当前编辑")
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = !directoriesOnly
        panel.allowsMultipleSelection = !directoriesOnly
        if !directoriesOnly {
            panel.allowedContentTypes = [.image, .folder]
        }
        panel.title = directoriesOnly ? "选择图片文件夹" : "选择图片或文件夹"
        panel.prompt = "打开"

        if panel.runModal() == .OK, !panel.urls.isEmpty {
            loadURLs(panel.urls)
        }
    }

    public func saveFilePanel() {
        if sessionMode == .editing {
            canvasController?.commitActiveTextIfNeeded()
        }
        guard let base = image else { return }
        let current = textAnnotations.isEmpty
            ? base
            : (ImageProcessor.renderTextAnnotations(textAnnotations, on: base) ?? base)

        let defaultName: String
        if galleryItems.indices.contains(currentIndex) {
            let base = (galleryItems[currentIndex].displayName as NSString).deletingPathExtension
            defaultName = "\(base)-edited.png"
        } else {
            defaultName = "edited-image.png"
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = defaultName
        panel.title = "导出图片副本"
        panel.prompt = "保存"

        if panel.runModal() == .OK, let url = panel.url,
           let data = ImageProcessor.pngData(from: current) {
            do {
                try data.write(to: url, options: .atomic)
                showNotice("已导出 PNG 文件")
            } catch {
                showNotice("保存失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Folder Navigation (Viewing Mode Only)

    public func goToPreviousImage() {
        guard canGoPrevious else { return }
        selectGalleryIndex(currentIndex - 1)
    }

    public func goToNextImage() {
        guard canGoNext else { return }
        selectGalleryIndex(currentIndex + 1)
    }

    private func openGallery(items: [GalleryItem], startIndex: Int, notice: String?) -> Bool {
        guard items.indices.contains(startIndex) else { return false }
        canvasController?.cancelActiveTextIfNeeded()
        cropRect = nil
        mode = .pan
        sessionMode = .viewing
        undoStack.removeAll()
        undoCount = 0

        galleryItems = items
        let ok = selectGalleryIndex(startIndex)
        if ok, let notice = notice {
            showNotice(notice)
        }
        return ok
    }

    @discardableResult
    private func selectGalleryIndex(_ index: Int) -> Bool {
        guard sessionMode == .viewing, galleryItems.indices.contains(index) else { return false }

        let targetImage: CGImage?
        if let cached = galleryItems[index].cachedImage {
            targetImage = cached
        } else if let url = galleryItems[index].url,
                  let loaded = ImageProcessor.loadImage(from: url) {
            galleryItems[index].cachedImage = loaded
            targetImage = loaded
        } else {
            targetImage = nil
        }

        guard let loadedImage = targetImage else {
            showNotice("无法读取图片：\(galleryItems[index].displayName)")
            return false
        }

        currentIndex = index
        undoStack.removeAll()
        undoCount = 0
        image = loadedImage
        canvasController?.fitImageToView()
        return true
    }

    // MARK: - Viewing <-> Editing Mode Transitions

    public func enterEditing() {
        guard sessionMode == .viewing, let current = image else { return }
        editSessionOriginalImage = current
        textAnnotations.removeAll()
        selectedTextID = nil
        undoStack.removeAll()
        undoCount = 0
        cropRect = nil
        sessionMode = .editing
        mode = .brush
    }

    /// Finalizes editing: commits any open text/crop, composites live text annotations onto the bitmap,
    /// writes the final edited image to clipboard (replacing previous content), and returns to Viewing mode.
    public func finishEditing() {
        guard sessionMode == .editing, image != nil else { return }

        if mode == .text {
            canvasController?.commitActiveTextIfNeeded()
        }
        if mode == .crop, cropRect != nil {
            applyCrop()
        }

        // Composite all live selectable text annotations onto the final bitmap
        if !textAnnotations.isEmpty, let base = image,
           let composited = ImageProcessor.renderTextAnnotations(textAnnotations, on: base) {
            image = composited
        }
        textAnnotations.removeAll()
        selectedTextID = nil

        guard let finalImage = image else { return }

        // Save finished image into current gallery slot so folder browsing keeps edits
        if galleryItems.indices.contains(currentIndex) {
            galleryItems[currentIndex].cachedImage = finalImage
            galleryItems[currentIndex].isEdited = true
        }

        // Write finished image to system clipboard (replaces old edited image)
        syncToClipboard(finalImage)

        editSessionOriginalImage = nil
        cropRect = nil
        undoStack.removeAll()
        undoCount = 0
        mode = .pan
        sessionMode = .viewing
        showNotice("已完成编辑，图片已复制到剪贴板")
    }

    /// Discards uncommitted edits from the current edit session and returns to Viewing mode.
    public func cancelEditing() {
        guard sessionMode == .editing else { return }
        canvasController?.cancelActiveTextIfNeeded()
        cropRect = nil
        textAnnotations.removeAll()
        selectedTextID = nil

        if let original = editSessionOriginalImage {
            let sizeChanged = image.map { $0.width != original.width || $0.height != original.height } ?? true
            image = original
            if sizeChanged {
                canvasController?.fitImageToView()
            }
        }

        editSessionOriginalImage = nil
        undoStack.removeAll()
        undoCount = 0
        mode = .pan
        sessionMode = .viewing
    }

    public func copyCurrentImageToClipboard() {
        guard let current = image else { return }
        syncToClipboard(current)
        showNotice("已复制到剪贴板")
    }

    // MARK: - Tool Selection (Editing Mode Only)

    public func toggleMode(_ target: EditorMode) {
        guard sessionMode == .editing, image != nil else { return }

        if mode == .text && target != .text {
            canvasController?.commitActiveTextIfNeeded()
        }
        if mode == .crop && target != .crop {
            cropRect = nil
        }

        if target != .text {
            selectedTextID = nil
        }

        if mode == target {
            mode = .pan
            cropRect = nil
        } else {
            mode = target
            if target == .crop, let img = image {
                cropRect = CGRect(x: 0, y: 0, width: img.width, height: img.height)
            }
        }
    }

    public func cancelCrop() {
        cropRect = nil
        if mode == .crop {
            mode = .pan
        }
    }

    public func resetCropRect() {
        guard let img = image else { return }
        cropRect = CGRect(x: 0, y: 0, width: img.width, height: img.height)
    }

    // MARK: - Live Selectable Text Annotations

    public func selectTextAnnotation(id: UUID?) {
        selectedTextID = id
        guard let id = id,
              let annotation = textAnnotations.first(where: { $0.id == id }) else {
            return
        }
        isSyncingTextSettings = true
        textSettings = TextSettings(
            color: annotation.color,
            fontSize: annotation.fontSize,
            isBold: annotation.isBold,
            hasBackgroundFill: annotation.hasBackgroundFill,
            fontFamily: annotation.fontFamily
        )
        isSyncingTextSettings = false
    }

    @discardableResult
    public func upsertTextAnnotation(
        editingID: UUID?,
        text: String,
        origin: CGPoint,
        keepSelected: Bool
    ) -> UUID? {
        guard sessionMode == .editing, image != nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            if let existingID = editingID {
                deleteTextAnnotation(id: existingID)
            }
            return nil
        }

        pushCurrentSnapshot()

        if let existingID = editingID,
           let idx = textAnnotations.firstIndex(where: { $0.id == existingID }) {
            textAnnotations[idx].text = text
            textAnnotations[idx].origin = origin
            textAnnotations[idx].fontSize = textSettings.fontSize
            textAnnotations[idx].isBold = textSettings.isBold
            textAnnotations[idx].color = textSettings.color
            textAnnotations[idx].hasBackgroundFill = textSettings.hasBackgroundFill
            textAnnotations[idx].fontFamily = textSettings.fontFamily
            selectedTextID = keepSelected ? existingID : nil
            return existingID
        } else {
            let created = TextAnnotation(
                text: text,
                origin: origin,
                fontSize: textSettings.fontSize,
                isBold: textSettings.isBold,
                color: textSettings.color,
                hasBackgroundFill: textSettings.hasBackgroundFill,
                fontFamily: textSettings.fontFamily
            )
            textAnnotations.append(created)
            selectedTextID = keepSelected ? created.id : nil
            return created.id
        }
    }

    public func beginMovingTextAnnotation(id: UUID) {
        guard sessionMode == .editing,
              textAnnotations.contains(where: { $0.id == id }) else { return }
        pushCurrentSnapshot()
    }

    public func moveTextAnnotation(id: UUID, to newOrigin: CGPoint) {
        guard let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        textAnnotations[idx].origin = newOrigin
    }

    public func deleteTextAnnotation(id: UUID) {
        guard sessionMode == .editing,
              let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        pushCurrentSnapshot()
        textAnnotations.remove(at: idx)
        if selectedTextID == id {
            selectedTextID = nil
        }
    }

    public func deleteSelectedTextAnnotation() {
        if let id = selectedTextID {
            deleteTextAnnotation(id: id)
        }
    }

    private func syncTextSettingsToSelectedAnnotation() {
        guard sessionMode == .editing,
              let id = selectedTextID,
              let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        let current = textAnnotations[idx]
        if current.color == textSettings.color
            && current.fontSize == textSettings.fontSize
            && current.isBold == textSettings.isBold
            && current.hasBackgroundFill == textSettings.hasBackgroundFill
            && current.fontFamily == textSettings.fontFamily {
            return
        }
        pushCurrentSnapshot()
        textAnnotations[idx].color = textSettings.color
        textAnnotations[idx].fontSize = textSettings.fontSize
        textAnnotations[idx].isBold = textSettings.isBold
        textAnnotations[idx].hasBackgroundFill = textSettings.hasBackgroundFill
        textAnnotations[idx].fontFamily = textSettings.fontFamily
    }

    // MARK: - Image Editing & Transform Operations

    public func applyBrushStroke(points: [CGPoint]) {
        guard sessionMode == .editing, let base = image, !points.isEmpty else { return }
        guard let updated = ImageProcessor.drawBrushStroke(
            on: base,
            points: points,
            color: brushSettings.color,
            lineWidth: brushSettings.lineWidth
        ) else { return }
        recordEdit(newImage: updated)
    }

    public func applyText(_ text: String, at origin: CGPoint) {
        upsertTextAnnotation(editingID: nil, text: text, origin: origin, keepSelected: true)
    }

    /// Allowed in BOTH Viewing mode and Editing mode.
    public func rotateClockwise() {
        guard image != nil else { return }
        if sessionMode == .editing {
            canvasController?.commitActiveTextIfNeeded()
            if mode == .crop { cancelCrop() }
        }
        guard let base = image else { return }
        pushCurrentSnapshot()
        let flattened = textAnnotations.isEmpty
            ? base
            : (ImageProcessor.renderTextAnnotations(textAnnotations, on: base) ?? base)
        guard let rotated = ImageProcessor.rotate90Clockwise(flattened) else {
            _ = undoStack.popLast()
            undoCount = undoStack.count
            return
        }
        textAnnotations.removeAll()
        selectedTextID = nil
        applyTransformedImage(rotated, refitCanvas: true)
    }

    /// Allowed in BOTH Viewing mode and Editing mode.
    public func flipHorizontal() {
        guard image != nil else { return }
        if sessionMode == .editing {
            canvasController?.commitActiveTextIfNeeded()
            if mode == .crop { cancelCrop() }
        }
        guard let base = image else { return }
        pushCurrentSnapshot()
        let flattened = textAnnotations.isEmpty
            ? base
            : (ImageProcessor.renderTextAnnotations(textAnnotations, on: base) ?? base)
        guard let flipped = ImageProcessor.flipHorizontal(flattened) else {
            _ = undoStack.popLast()
            undoCount = undoStack.count
            return
        }
        textAnnotations.removeAll()
        selectedTextID = nil
        applyTransformedImage(flipped, refitCanvas: false)
    }

    /// Allowed in BOTH Viewing mode and Editing mode.
    public func flipVertical() {
        guard image != nil else { return }
        if sessionMode == .editing {
            canvasController?.commitActiveTextIfNeeded()
            if mode == .crop { cancelCrop() }
        }
        guard let base = image else { return }
        pushCurrentSnapshot()
        let flattened = textAnnotations.isEmpty
            ? base
            : (ImageProcessor.renderTextAnnotations(textAnnotations, on: base) ?? base)
        guard let flipped = ImageProcessor.flipVertical(flattened) else {
            _ = undoStack.popLast()
            undoCount = undoStack.count
            return
        }
        textAnnotations.removeAll()
        selectedTextID = nil
        applyTransformedImage(flipped, refitCanvas: false)
    }

    public func applyCrop() {
        guard sessionMode == .editing, let base = image, let rect = cropRect else { return }
        canvasController?.commitActiveTextIfNeeded()
        pushCurrentSnapshot()

        let flattened = textAnnotations.isEmpty
            ? base
            : (ImageProcessor.renderTextAnnotations(textAnnotations, on: base) ?? base)
        let clamped = CanvasMath.clampedCropRect(
            rect,
            imageSize: CGSize(width: flattened.width, height: flattened.height),
            minSize: 8
        )
        guard let cropped = ImageProcessor.crop(flattened, to: clamped) else {
            _ = undoStack.popLast()
            undoCount = undoStack.count
            return
        }
        textAnnotations.removeAll()
        selectedTextID = nil
        cropRect = nil
        mode = .pan
        image = cropped
        canvasController?.fitImageToView()
    }

    public func undo() {
        if sessionMode == .editing {
            if canvasController?.isEditingText == true {
                canvasController?.cancelActiveTextIfNeeded()
                return
            }
            if mode == .crop {
                cancelCrop()
                return
            }
        }
        guard let previous = undoStack.popLast() else { return }
        let sizeChanged = image.map { $0.width != previous.image.width || $0.height != previous.image.height } ?? true
        undoCount = undoStack.count
        image = previous.image
        textAnnotations = previous.textAnnotations
        if let sel = selectedTextID, !textAnnotations.contains(where: { $0.id == sel }) {
            selectedTextID = nil
        }
        if sessionMode == .viewing && galleryItems.indices.contains(currentIndex) {
            galleryItems[currentIndex].cachedImage = previous.image
        }
        if sizeChanged {
            canvasController?.fitImageToView()
        }
    }

    // MARK: - Action Dispatchers

    public func performViewAction(_ action: ViewToolbarAction) {
        switch action {
        case .previousImage:
            goToPreviousImage()
        case .nextImage:
            goToNextImage()
        case .zoomOut:
            canvasController?.zoomFromButton(zoomIn: false)
        case .zoomIn:
            canvasController?.zoomFromButton(zoomIn: true)
        case .rotate:
            rotateClockwise()
        case .flipHorizontal:
            flipHorizontal()
        case .flipVertical:
            flipVertical()
        case .enterEdit:
            enterEditing()
        }
    }

    public func performToolbarAction(_ action: ToolbarAction) {
        guard sessionMode == .editing else { return }
        switch action {
        case .brush:
            toggleMode(.brush)
        case .text:
            toggleMode(.text)
        case .crop:
            toggleMode(.crop)
        case .zoomIn:
            canvasController?.zoomFromButton(zoomIn: true)
        case .zoomOut:
            canvasController?.zoomFromButton(zoomIn: false)
        case .rotate:
            rotateClockwise()
        case .flipHorizontal:
            flipHorizontal()
        case .flipVertical:
            flipVertical()
        case .undo:
            undo()
        }
    }

    public func performShortcutAction(_ action: ShortcutAction) {
        switch action {
        case .previousImage:
            // Strictly locked in Editing mode
            if sessionMode == .viewing {
                goToPreviousImage()
            }
        case .nextImage:
            // Strictly locked in Editing mode
            if sessionMode == .viewing {
                goToNextImage()
            }
        case .zoomIn:
            // Requirement #4: shortcut zoom uses live mouse pointer as anchor!
            canvasController?.zoomFromShortcut(zoomIn: true)
        case .zoomOut:
            // Requirement #4: shortcut zoom uses live mouse pointer as anchor!
            canvasController?.zoomFromShortcut(zoomIn: false)
        case .enterEdit:
            if sessionMode == .viewing {
                enterEditing()
            }
        case .brush:
            if sessionMode == .editing {
                toggleMode(.brush)
            }
        case .text:
            if sessionMode == .editing {
                toggleMode(.text)
            }
        case .crop:
            if sessionMode == .editing {
                toggleMode(.crop)
            }
        case .rotate:
            rotateClockwise()
        case .flipHorizontal:
            flipHorizontal()
        case .flipVertical:
            flipVertical()
        case .undo:
            undo()
        }
    }

    public func notifyZoomChanged(_ percent: Int, showHUD: Bool) {
        let clamped = max(percent, 1)
        if zoomDisplayPercent != clamped {
            zoomDisplayPercent = clamped
        }
        guard showHUD else { return }
        zoomHUDTask?.cancel()
        showZoomHUD = true
        zoomHUDTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            self?.showZoomHUD = false
        }
    }

    // MARK: - Private Helpers

    private func recordEdit(newImage: CGImage) {
        pushCurrentSnapshot()
        image = newImage
    }

    private func applyTransformedImage(_ newImage: CGImage, refitCanvas: Bool) {
        image = newImage
        if sessionMode == .viewing && galleryItems.indices.contains(currentIndex) {
            galleryItems[currentIndex].cachedImage = newImage
        }
        if refitCanvas {
            canvasController?.fitImageToView()
        }
    }

    private func pushCurrentSnapshot() {
        guard let current = image else { return }
        undoStack.append(EditSnapshot(image: current, textAnnotations: textAnnotations))
        if undoStack.count > maxUndoSteps {
            undoStack.removeFirst(undoStack.count - maxUndoSteps)
        }
        undoCount = undoStack.count
    }

    private func syncToClipboard(_ img: CGImage) {
        if clipboard.write(image: img) {
            clipboardSyncCount += 1
            hasClipboardImage = true
        }
    }

    public func showNotice(_ message: String) {
        noticeTask?.cancel()
        statusNotice = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.statusNotice = nil
        }
    }
}
