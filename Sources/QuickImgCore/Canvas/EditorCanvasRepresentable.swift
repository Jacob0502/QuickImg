import AppKit
import Carbon.HIToolbox
import SwiftUI

public struct EditorCanvasRepresentable: NSViewRepresentable {
    @ObservedObject public var document: ImageDocument
    @ObservedObject public var shortcutManager: ShortcutManager

    public init(document: ImageDocument, shortcutManager: ShortcutManager) {
        self.document = document
        self.shortcutManager = shortcutManager
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(document: document, shortcutManager: shortcutManager)
    }

    public func makeNSView(context: Context) -> EditorCanvasNSView {
        let canvas = EditorCanvasNSView(document: document)
        context.coordinator.attach(canvas: canvas)
        return canvas
    }

    public func updateNSView(_ nsView: EditorCanvasNSView, context: Context) {
        nsView.syncFromDocument()
    }

    public static func dismantleNSView(_ nsView: EditorCanvasNSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    public final class Coordinator {
        private let document: ImageDocument
        private let shortcutManager: ShortcutManager
        private weak var canvasView: EditorCanvasNSView?
        private var keyDownMonitor: Any?
        private var keyUpMonitor: Any?
        private var appActiveObserver: NSObjectProtocol?

        init(document: ImageDocument, shortcutManager: ShortcutManager) {
            self.document = document
            self.shortcutManager = shortcutManager
        }

        func attach(canvas: EditorCanvasNSView) {
            self.canvasView = canvas
            installMonitors()
        }

        func detach() {
            if let monitor = keyDownMonitor {
                NSEvent.removeMonitor(monitor)
                keyDownMonitor = nil
            }
            if let monitor = keyUpMonitor {
                NSEvent.removeMonitor(monitor)
                keyUpMonitor = nil
            }
            if let obs = appActiveObserver {
                NotificationCenter.default.removeObserver(obs)
                appActiveObserver = nil
            }
        }

        private func installMonitors() {
            detach()

            keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self else { return event }
                return self.handleKeyDown(event)
            }

            keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
                guard let self = self else { return event }
                if event.keyCode == UInt16(kVK_Space) {
                    self.canvasView?.isSpacePressed = false
                }
                return event
            }

            appActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.document.refreshClipboardAvailability()
                }
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard let canvas = canvasView,
                  let canvasWindow = canvas.window,
                  event.window === canvasWindow else {
                return event
            }

            // Pause editor shortcuts while user is configuring custom shortcuts
            if document.isShowingShortcutSettings {
                return event
            }

            // While editing text in NSTextView (including Chinese IME), let the text view handle all keys
            if canvasWindow.firstResponder is NSTextView {
                return event
            }

            let mods = event.modifierFlags.intersection(KeyCombo.relevantModifiers)

            // Spacebar temporary hand/pan mode
            if event.keyCode == UInt16(kVK_Space) && mods.isEmpty {
                if !event.isARepeat {
                    canvas.isSpacePressed = true
                }
                return nil
            }

            // Crop confirmation & cancel (Editing mode)
            if document.isEditing && document.mode == .crop {
                if (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)) && mods.isEmpty {
                    document.applyCrop()
                    return nil
                }
                if event.keyCode == UInt16(kVK_Escape) {
                    document.cancelCrop()
                    return nil
                }
            }

            // Selected text annotation delete / deselect (Editing mode)
            if document.isEditing && document.selectedTextID != nil && mods.isEmpty {
                if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
                    document.deleteSelectedTextAnnotation()
                    return nil
                }
                if event.keyCode == UInt16(kVK_Escape) {
                    document.selectTextAnnotation(id: nil)
                    return nil
                }
            }

            // ⌘ + Return in Editing mode finishes editing & copies to clipboard
            if document.isEditing
                && (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter))
                && mods == .command {
                document.finishEditing()
                return nil
            }

            // 1. Check user-customizable shortcuts first
            if let action = shortcutManager.action(for: event) {
                if document.hasImage {
                    let allowRepeat = (
                        action == .zoomIn
                        || action == .zoomOut
                        || action == .undo
                        || action == .previousImage
                        || action == .nextImage
                    )
                    if !event.isARepeat || allowRepeat {
                        document.performShortcutAction(action)
                    }
                    return nil
                }
            }

            // 2. Built-in standard app shortcuts
            if mods == .command {
                switch Int(event.keyCode) {
                case kVK_ANSI_C:
                    if document.isViewing && document.hasImage {
                        document.copyCurrentImageToClipboard()
                        return nil
                    }
                case kVK_ANSI_V:
                    if document.isViewing {
                        document.pasteFromClipboard()
                        return nil
                    }
                case kVK_ANSI_O:
                    if document.isViewing {
                        document.openFileOrFolderPanel()
                        return nil
                    }
                case kVK_ANSI_S:
                    if document.hasImage {
                        document.saveFilePanel()
                        return nil
                    }
                case kVK_ANSI_Comma:
                    document.isShowingShortcutSettings = true
                    return nil
                default:
                    break
                }
            }

            return event
        }
    }
}
