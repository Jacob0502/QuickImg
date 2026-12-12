import AppKit
import SwiftUI

/// Configures the hosting macOS window for a unified, WeChat-style single-row top bar:
/// - Hidden title text & transparent titlebar merged with full-size content view
/// - Traffic light buttons vertically centered inside the 40pt unified top bar
/// - Optional floating pin-on-top window level
public struct WindowChromeConfigurator: NSViewRepresentable {
    public var isPinnedOnTop: Bool
    public var topBarHeight: CGFloat

    public init(isPinnedOnTop: Bool, topBarHeight: CGFloat = 40) {
        self.isPinnedOnTop = isPinnedOnTop
        self.topBarHeight = topBarHeight
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(topBarHeight: topBarHeight)
    }

    public func makeNSView(context: Context) -> NSView {
        let view = ChromeObserverView()
        view.onAttachToWindow = { [weak coordinator = context.coordinator] window in
            coordinator?.configure(window: window, isPinnedOnTop: isPinnedOnTop)
        }
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.topBarHeight = topBarHeight
        if let window = nsView.window {
            context.coordinator.configure(window: window, isPinnedOnTop: isPinnedOnTop)
        }
    }

    @MainActor
    public final class Coordinator {
        var topBarHeight: CGFloat
        private weak var configuredWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(topBarHeight: CGFloat) {
            self.topBarHeight = topBarHeight
        }

        deinit {
            for obs in observers {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func configure(window: NSWindow, isPinnedOnTop: Bool) {
            window.level = isPinnedOnTop ? .floating : .normal

            if configuredWindow !== window {
                configuredWindow = window
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
                window.isMovableByWindowBackground = false
                window.toolbar = nil

                installObservers(for: window)
            }

            positionTrafficLights(in: window)
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self = self, let window = window else { return }
                self.positionTrafficLights(in: window)
            }
        }

        private func installObservers(for window: NSWindow) {
            for obs in observers {
                NotificationCenter.default.removeObserver(obs)
            }
            observers.removeAll()

            let names: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didEndLiveResizeNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didBecomeKeyNotification
            ]
            for name in names {
                let obs = NotificationCenter.default.addObserver(
                    forName: name,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    Task { @MainActor [weak self, weak window] in
                        guard let self = self, let window = window else { return }
                        self.positionTrafficLights(in: window)
                    }
                }
                observers.append(obs)
            }
        }

        private func positionTrafficLights(in window: NSWindow) {
            guard !window.styleMask.contains(.fullScreen) else { return }
            let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            guard let closeBtn = window.standardWindowButton(.closeButton),
                  let titlebarView = closeBtn.superview else { return }

            let titlebarHeight = titlebarView.bounds.height
            let btnHeight = closeBtn.frame.height
            // Center inside topBarHeight while keeping buttons safely inside titlebarView bounds
            let desiredTopOffset = (topBarHeight - btnHeight) * 0.5
            let clampedTopOffset = min(desiredTopOffset, max(titlebarHeight - btnHeight, 0))
            let targetY = titlebarView.isFlipped
                ? clampedTopOffset
                : (titlebarHeight - clampedTopOffset - btnHeight)
            let xs: [CGFloat] = [14, 34, 54]

            for (idx, type) in buttons.enumerated() {
                if let btn = window.standardWindowButton(type) {
                    btn.setFrameOrigin(NSPoint(x: xs[idx], y: targetY))
                }
            }
        }
    }

    private final class ChromeObserverView: NSView {
        var onAttachToWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window = window {
                onAttachToWindow?(window)
            }
        }
    }
}

/// Transparent draggable region for empty space in the custom unified top bar.
/// Dragging moves the window; double-clicking zooms/maximizes the window (native macOS behavior).
public struct WindowDragArea: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        DragHostView()
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragHostView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}
