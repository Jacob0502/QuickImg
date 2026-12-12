import SwiftUI
import UniformTypeIdentifiers

public struct MainEditorView: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var shortcutManager: ShortcutManager
    @State private var isDropTargeted = false
    @State private var isHoveringLeftEdge = false
    @State private var isHoveringRightEdge = false
    @Environment(\.colorScheme) private var colorScheme

    public init(document: ImageDocument, shortcutManager: ShortcutManager) {
        self.document = document
        self.shortcutManager = shortcutManager
    }

    public var body: some View {
        VStack(spacing: 0) {
            EditorToolbar(document: document, shortcutManager: shortcutManager)
                .zIndex(1)

            ZStack {
                EditorCanvasRepresentable(document: document, shortcutManager: shortcutManager)

                if !document.hasImage {
                    emptyStateOverlay
                }

                // Hover-only left/right folder navigation arrows (Viewing mode only)
                if document.isViewing && document.galleryItems.count > 1 {
                    edgeNavigationOverlay
                }

                // Floating Brush / Text options pill (Editing mode only, never shifts canvas)
                if document.isEditing && document.hasImage && (document.mode == .brush || document.mode == .text || document.selectedTextID != nil) {
                    VStack {
                        ToolOptionsBar(document: document)
                            .padding(.top, 10)
                        Spacer()
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Floating Crop confirmation pill (Editing mode only)
                if document.isEditing && document.hasImage && document.mode == .crop {
                    VStack {
                        Spacer()
                        ToolOptionsBar(document: document)
                            .padding(.bottom, 16)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                // Transient zoom percentage HUD (auto-fades after 0.9s)
                if document.hasImage && document.showZoomHUD {
                    Text("\(document.zoomDisplayPercent)%")
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Transient toast notification
                if let notice = document.statusNotice {
                    VStack {
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.accentGreen)
                            Text(notice)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.72), in: Capsule())
                        .padding(.bottom, document.mode == .crop ? 60 : 18)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .clipped()
            .animation(.easeOut(duration: 0.16), value: document.sessionMode)
            .animation(.easeOut(duration: 0.16), value: document.mode)
            .animation(.easeOut(duration: 0.16), value: document.showZoomHUD)
            .animation(.easeOut(duration: 0.16), value: document.statusNotice)
        }
        .ignoresSafeArea(.all, edges: .top)
        .background(
            WindowChromeConfigurator(
                isPinnedOnTop: document.isPinnedOnTop,
                topBarHeight: EditorToolbar.barHeight
            )
        )
        .sheet(isPresented: $document.isShowingShortcutSettings) {
            ShortcutSettingsView(shortcutManager: shortcutManager)
        }
    }

    private var edgeNavigationOverlay: some View {
        GeometryReader { geo in
            HStack {
                if isHoveringLeftEdge && document.canGoPrevious {
                    Button {
                        document.goToPreviousImage()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 14)
                    .help("上一张 (←)")
                    .transition(.opacity)
                }

                Spacer()

                if isHoveringRightEdge && document.canGoNext {
                    Button {
                        document.goToNextImage()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                    .help("下一张 (→)")
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let pt):
                    let edgeZone: CGFloat = 76
                    let left = pt.x <= edgeZone
                    let right = pt.x >= geo.size.width - edgeZone
                    if left != isHoveringLeftEdge || right != isHoveringRightEdge {
                        withAnimation(.easeOut(duration: 0.14)) {
                            isHoveringLeftEdge = left
                            isHoveringRightEdge = right
                        }
                    }
                case .ended:
                    if isHoveringLeftEdge || isHoveringRightEdge {
                        withAnimation(.easeOut(duration: 0.14)) {
                            isHoveringLeftEdge = false
                            isHoveringRightEdge = false
                        }
                    }
                }
            }
        }
    }

    private var emptyStateOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 36, weight: .ultraLight))
                .foregroundStyle(.secondary.opacity(0.75))

            VStack(spacing: 4) {
                Text("拖入图片或文件夹，或按 ⌘V 粘贴图片")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                Text("查看时可左右切换与翻转；点击编辑进入标注，完成后自动放入剪贴板")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button {
                    document.openFileOrFolderPanel(directoriesOnly: true)
                } label: {
                    Text("打开文件夹")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .frame(height: 28)
                        .background(AppTheme.accentGreen, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    document.openFileOrFolderPanel(directoriesOnly: false)
                } label: {
                    Text("打开图片")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    document.pasteFromClipboard()
                } label: {
                    Text("粘贴图片")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 32)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? AppTheme.accentGreen : Color.clear,
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileProviders.isEmpty {
            let group = DispatchGroup()
            var urls: [URL] = []
            let lock = NSLock()

            for provider in fileProviders {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        lock.lock()
                        urls.append(url)
                        lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                if !urls.isEmpty {
                    document.loadURLs(urls)
                }
            }
            return true
        }

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data = data, let img = ImageProcessor.loadImage(from: data) else { return }
                Task { @MainActor in
                    document.loadImage(img, displayName: "拖入的图片", notice: "已载入图片")
                }
            }
            return true
        }
        return false
    }
}
