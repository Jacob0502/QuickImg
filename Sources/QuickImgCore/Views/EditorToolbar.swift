import SwiftUI

public struct EditorToolbar: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var shortcutManager: ShortcutManager
    @Environment(\.colorScheme) private var colorScheme

    public static let barHeight: CGFloat = 40

    public init(document: ImageDocument, shortcutManager: ShortcutManager) {
        self.document = document
        self.shortcutManager = shortcutManager
    }

    public var body: some View {
        ZStack {
            barBackground
            WindowDragArea()

            HStack(spacing: 0) {
                // Reserved space for vertically centered macOS traffic lights
                Spacer()
                    .frame(width: 82)
                    .allowsHitTesting(false)

                if document.isViewing {
                    viewingToolbarContent
                } else {
                    editingToolbarContent
                }
            }
        }
        .frame(height: Self.barHeight)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                .frame(height: 0.5)
        }
    }

    // MARK: - Viewing Mode Bar (Screenshot 1)

    private var viewingToolbarContent: some View {
        HStack(spacing: 0) {
            GeometryReader { geo in
                let actions = ViewToolbarAction.allCases
                let canFitAll = geo.size.width >= 305

                HStack(spacing: 5) {
                    if canFitAll {
                        ForEach(actions) { action in
                            if action == .zoomOut || action == .rotate || action == .enterEdit {
                                hairlineDivider
                            }
                            viewIconButton(action)
                        }
                        hairlineDivider
                        openMenuButton
                    } else {
                        // Compact fallback for very narrow viewing windows: keep ←/→ and Edit always visible
                        viewIconButton(.previousImage)
                        viewIconButton(.nextImage)
                        hairlineDivider
                        viewIconButton(.enterEdit)
                        hairlineDivider
                        Menu {
                            ForEach(actions.filter { $0 != .previousImage && $0 != .nextImage && $0 != .enterEdit }) { action in
                                Button {
                                    document.performViewAction(action)
                                } label: {
                                    Label(menuTitle(title: action.title, shortcut: action.shortcutAction), systemImage: action.symbolName)
                                }
                                .disabled(isViewDisabled(action))
                            }
                            Divider()
                            Button("打开文件夹…") { document.openFileOrFolderPanel(directoriesOnly: true) }
                            Button("打开图片… (⌘O)") { document.openFileOrFolderPanel(directoriesOnly: false) }
                            Button("从剪贴板粘贴 (⌘V)") { document.pasteFromClipboard() }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(iconColor)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("更多查看功能")
                    }

                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: Self.barHeight)

            // Right side: gallery counter (click to inspect file list & folder location) + shortcuts + pin
            HStack(spacing: 6) {
                if let counter = document.galleryCounterText {
                    Menu {
                        if let folderPath = document.currentFolderDisplayPath {
                            Text("来源文件夹：\(folderPath)")
                            Divider()
                        }
                        ForEach(Array(document.galleryItems.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                document.jumpToGalleryIndex(idx)
                            } label: {
                                let prefix = "\(idx + 1). \(item.displayName)"
                                let title = item.isEdited ? "\(prefix)（已编辑）" : prefix
                                if idx == document.currentIndex {
                                    Label(title, systemImage: "checkmark")
                                } else {
                                    Text(title)
                                }
                            }
                        }
                        if document.currentGalleryItem?.url != nil {
                            Divider()
                            Button {
                                document.revealCurrentInFinder()
                            } label: {
                                Label("在访达中显示当前图片", systemImage: "folder")
                            }
                        }
                    } label: {
                        Text(counter)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .frame(height: 24)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(galleryCounterTooltip)
                }

                Button {
                    document.isShowingShortcutSettings = true
                } label: {
                    Image(systemName: "keyboard")
                        .font(.system(size: 14.5, weight: .light))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(WeChatIconButtonStyle(isActive: document.isShowingShortcutSettings))
                .help("自定义快捷键 (⌘,)")

                hairlineDivider

                pinButton
            }
            .padding(.trailing, 12)
        }
    }

    // MARK: - Editing Mode Bar (Screenshot 2)

    private var editingToolbarContent: some View {
        HStack(spacing: 0) {
            GeometryReader { geo in
                let plan = ToolbarLayoutCalculator.calculate(availableWidth: geo.size.width)
                HStack(spacing: ToolbarLayoutCalculator.spacing) {
                    switch plan {
                    case .sequential(let actions):
                        ForEach(actions) { action in
                            if action == .zoomIn || action == .undo {
                                hairlineDivider
                            }
                            editIconButton(action, isStandalonePinned: false)
                        }

                    case .brushStandalone(let visibleOthers, let overflowed):
                        // Requirement #3: When unable to arrange sequentially, Brush MUST be listed separately
                        editIconButton(.brush, isStandalonePinned: true)

                        hairlineDivider

                        ForEach(visibleOthers) { action in
                            editIconButton(action, isStandalonePinned: false)
                        }

                        if !overflowed.isEmpty {
                            Menu {
                                ForEach(overflowed) { action in
                                    Button {
                                        document.performToolbarAction(action)
                                    } label: {
                                        Label(menuTitle(title: action.title, shortcut: action.shortcutAction), systemImage: action.symbolName)
                                    }
                                    .disabled(isEditDisabled(action))
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .regular))
                                    .foregroundStyle(iconColor)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("更多编辑工具")
                        }
                    }

                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: Self.barHeight)

            // Right side: quiet Cancel + WeChat green "完成" + Pin
            HStack(spacing: 6) {
                Button {
                    document.cancelEditing()
                } label: {
                    Text("取消")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 25)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("放弃本次编辑并返回查看模式")

                Button {
                    document.finishEditing()
                } label: {
                    Text("完成")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 25)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(AppTheme.accentGreen)
                        )
                }
                .buttonStyle(.plain)
                .help("完成编辑并放入剪贴板 (⌘↩)")

                hairlineDivider

                pinButton
            }
            .padding(.trailing, 12)
        }
    }

    // MARK: - Shared Controls

    private var openMenuButton: some View {
        Menu {
            Button {
                document.openFileOrFolderPanel(directoriesOnly: true)
            } label: {
                Label("打开图片文件夹…", systemImage: "folder")
            }
            Button {
                document.openFileOrFolderPanel(directoriesOnly: false)
            } label: {
                Label("打开图片文件… (⌘O)", systemImage: "photo")
            }
            Button {
                document.pasteFromClipboard()
            } label: {
                Label("从剪贴板粘贴图片 (⌘V)", systemImage: "doc.on.clipboard")
            }
            Divider()
            Button {
                document.saveFilePanel()
            } label: {
                Label("导出 PNG 副本… (⌘S)", systemImage: "square.and.arrow.down")
            }
            .disabled(!document.hasImage)
        } label: {
            Image(systemName: "folder")
                .font(.system(size: 14.5, weight: .light))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("打开文件夹 / 图片 / 粘贴 / 导出")
    }

    private var pinButton: some View {
        Button {
            document.isPinnedOnTop.toggle()
        } label: {
            Image(systemName: document.isPinnedOnTop ? "pin.fill" : "pin")
                .font(.system(size: 14, weight: .light))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(WeChatIconButtonStyle(isActive: document.isPinnedOnTop))
        .help(document.isPinnedOnTop ? "取消窗口置顶" : "窗口置顶")
    }

    @ViewBuilder
    private func viewIconButton(_ action: ViewToolbarAction) -> some View {
        let disabled = isViewDisabled(action)

        Button {
            document.performViewAction(action)
        } label: {
            Group {
                if action == .rotate {
                    RotateClockwiseIcon()
                } else {
                    Image(systemName: action.symbolName)
                        .font(.system(size: 14.5, weight: .light))
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(WeChatIconButtonStyle(isActive: false))
        .disabled(disabled)
        .help(tooltip(title: action.title, shortcut: action.shortcutAction))
    }

    @ViewBuilder
    private func editIconButton(_ action: ToolbarAction, isStandalonePinned: Bool) -> some View {
        let active = isEditActive(action)
        let disabled = isEditDisabled(action)

        Button {
            document.performToolbarAction(action)
        } label: {
            Group {
                if action == .rotate {
                    RotateClockwiseIcon()
                } else {
                    Image(systemName: action.symbolName)
                        .font(.system(size: 15, weight: active ? .regular : .light))
                }
            }
            .frame(width: isStandalonePinned ? 34 : 30, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(
            WeChatIconButtonStyle(
                isActive: active,
                isStandalonePinned: isStandalonePinned
            )
        )
        .disabled(disabled)
        .help(tooltip(title: action.title, shortcut: action.shortcutAction))
    }

    private var barBackground: Color {
        colorScheme == .dark
            ? Color(nsColor: NSColor(calibratedWhite: 0.168, alpha: 1))
            : Color(nsColor: NSColor(calibratedWhite: 0.965, alpha: 1))
    }

    private var iconColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.84)
            : Color(nsColor: NSColor(calibratedWhite: 0.22, alpha: 1))
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12))
            .frame(width: 0.75, height: 15)
            .padding(.horizontal, 4)
    }

    private func isViewDisabled(_ action: ViewToolbarAction) -> Bool {
        switch action {
        case .previousImage: return !document.canGoPrevious
        case .nextImage: return !document.canGoNext
        default: return !document.hasImage
        }
    }

    private func isEditActive(_ action: ToolbarAction) -> Bool {
        switch action {
        case .brush: return document.mode == .brush
        case .text: return document.mode == .text
        case .crop: return document.mode == .crop
        default: return false
        }
    }

    private func isEditDisabled(_ action: ToolbarAction) -> Bool {
        if action == .undo {
            return !document.canUndo && document.mode != .crop && document.canvasController?.isEditingText != true
        }
        return !document.hasImage
    }

    private var galleryCounterTooltip: String {
        let name = document.currentGalleryItem?.displayName ?? "当前图片"
        if let folder = document.currentFolderDisplayPath {
            return "\(name)\n来源：\(folder)（点击查看全部图片列表）"
        }
        return "\(name)（点击查看全部图片列表）"
    }

    private func tooltip(title: String, shortcut: ShortcutAction) -> String {
        let key = shortcutManager.displayString(for: shortcut)
        return key == "未设置" ? title : "\(title) (\(key))"
    }

    private func menuTitle(title: String, shortcut: ShortcutAction) -> String {
        let key = shortcutManager.displayString(for: shortcut)
        return key == "未设置" ? title : "\(title)  \(key)"
    }
}

/// Crisp WeChat-style rotate 90° clockwise icon: rounded square + top-left clockwise curved arrow.
private struct RotateClockwiseIcon: View {
    var body: some View {
        ZStack {
            // Rounded square in lower-right
            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                .stroke(lineWidth: 1.25)
                .frame(width: 9.5, height: 9.5)
                .offset(x: 1.5, y: 2.0)

            // Curved clockwise arrow over top-left corner
            Path { p in
                p.move(to: CGPoint(x: 2.4, y: 6.4))
                p.addQuadCurve(
                    to: CGPoint(x: 6.8, y: 2.6),
                    control: CGPoint(x: 2.5, y: 2.6)
                )
            }
            .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round))

            // Crisp right-pointing arrowhead
            Path { p in
                p.move(to: CGPoint(x: 6.0, y: 0.7))
                p.addLine(to: CGPoint(x: 8.8, y: 2.6))
                p.addLine(to: CGPoint(x: 6.0, y: 4.5))
                p.closeSubpath()
            }
            .fill()
        }
        .frame(width: 16, height: 16)
    }
}

private struct WeChatIconButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var isStandalonePinned: Bool = false
    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foregroundColor)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(backgroundColor(pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isStandalonePinned && !isActive ? 0.85 : 0)
            )
            .opacity(isEnabled ? 1.0 : 0.28)
            .onHover { hovering in
                isHovering = hovering
            }
    }

    private var foregroundColor: Color {
        if isActive {
            return AppTheme.accentGreen
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.84)
            : Color(nsColor: NSColor(calibratedWhite: 0.22, alpha: 1))
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if isActive {
            return AppTheme.accentGreen.opacity(pressed ? 0.22 : 0.14)
        }
        if pressed {
            return colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.09)
        }
        if isHovering && isEnabled {
            return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055)
        }
        if isStandalonePinned {
            return AppTheme.accentGreen.opacity(0.10)
        }
        return .clear
    }

    private var borderColor: Color {
        isStandalonePinned ? AppTheme.accentGreen.opacity(0.45) : .clear
    }
}
