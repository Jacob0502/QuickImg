import AppKit
import QuickImgCore
import SwiftUI

@MainActor
final class AppState {
    static let shared = AppState()
    let document = ImageDocument()
    let shortcutManager = ShortcutManager.shared
}

final class QuickImgAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Support launching with image or folder path arguments
        let urls = CommandLine.arguments
            .dropFirst()
            .filter { !$0.hasPrefix("-") }
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        if !urls.isEmpty {
            Task { @MainActor in
                AppState.shared.document.loadURLs(urls)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            AppState.shared.document.loadURLs(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct QuickImgApp: App {
    @NSApplicationDelegateAdaptor(QuickImgAppDelegate.self) private var appDelegate
    @ObservedObject private var document = AppState.shared.document
    @ObservedObject private var shortcutManager = AppState.shared.shortcutManager

    var body: some Scene {
        Window("简图", id: "main-editor") {
            MainEditorView(document: document, shortcutManager: shortcutManager)
                .frame(minWidth: 360, minHeight: 360)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 820, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开文件夹…") {
                    document.openFileOrFolderPanel(directoriesOnly: true)
                }
                .disabled(document.isEditing)

                Button("打开图片…") {
                    document.openFileOrFolderPanel(directoriesOnly: false)
                }
                .disabled(document.isEditing)

                Button("从剪贴板粘贴图片") {
                    document.pasteFromClipboard()
                }
                .disabled(document.isEditing)

                Divider()

                Button("导出 PNG 副本…") {
                    document.saveFilePanel()
                }
                .disabled(!document.hasImage)
            }

            CommandGroup(replacing: .appSettings) {
                Button("自定义快捷键…") {
                    document.isShowingShortcutSettings = true
                }
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤回") {
                    document.undo()
                }
                .disabled(!document.canUndo)
            }
        }
    }
}
