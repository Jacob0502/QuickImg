import AppKit
import SwiftUI

public struct ToolOptionsBar: View {
    @ObservedObject var document: ImageDocument
    @Environment(\.colorScheme) private var colorScheme

    private let brushSizePresets: [(label: String, width: CGFloat, dotSize: CGFloat)] = [
        ("细", 3, 5),
        ("中", 8, 8),
        ("粗", 16, 11.5)
    ]

    public init(document: ImageDocument) {
        self.document = document
    }

    public var body: some View {
        Group {
            if document.mode == .brush {
                floatingPill { brushControls }
            } else if document.mode == .text || document.selectedTextID != nil {
                floatingPill { textControls }
            } else if document.mode == .crop {
                floatingPill { cropControls }
            } else {
                EmptyView()
            }
        }
    }

    private func floatingPill<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            content()
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
            ScrollView(.horizontal, showsIndicators: false) {
                content()
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(colorScheme == .dark ? Color(nsColor: NSColor(calibratedWhite: 0.20, alpha: 0.96)) : Color.white.opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08), lineWidth: 0.6)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering in
            if hovering {
                NSCursor.arrow.set()
            }
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.38 : 0.12), radius: 12, y: 4)
        .padding(.horizontal, 12)
    }

    private var brushControls: some View {
        HStack(spacing: 10) {
            // Quick brush size preset dots
            HStack(spacing: 4) {
                ForEach(brushSizePresets, id: \.width) { preset in
                    let isSelected = abs(document.brushSettings.lineWidth - preset.width) < 1.5
                    Button {
                        document.brushSettings.lineWidth = preset.width
                    } label: {
                        Circle()
                            .fill(isSelected ? AppTheme.accentGreen : Color.primary.opacity(0.55))
                            .frame(width: preset.dotSize, height: preset.dotSize)
                            .frame(width: 22, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isSelected ? AppTheme.accentGreen.opacity(0.14) : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("画笔\(preset.label) (\(Int(preset.width))px)")
                }
            }

            // Sleek tick-free slim slider
            SlimBrushSlider(value: $document.brushSettings.lineWidth, range: 2...60)
                .frame(width: 82)

            Text("\(Int(document.brushSettings.lineWidth))")
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)

            pillDivider

            colorSwatches(
                selected: Binding(
                    get: { document.brushSettings.color },
                    set: { document.brushSettings.color = $0 }
                )
            )
        }
    }

    private let fontSizeQuickPresets: [CGFloat] = [16, 20, 24, 32, 40, 48, 64, 72, 96]

    private var textControls: some View {
        HStack(spacing: 9) {
            // Compact Chinese font picker (默认 / 行楷 / 楷体 / 宋体 / 圆体 / 翩翩体 / 手札体 / 娃娃体 / 隶书)
            Menu {
                ForEach(TextFontOption.available) { option in
                    Button {
                        document.textSettings.fontFamily = option.familyName
                    } label: {
                        if document.textSettings.fontFamily == option.familyName {
                            Label(option.displayName, systemImage: "checkmark")
                        } else {
                            Text(option.displayName)
                        }
                    }
                }
            } label: {
                Text("\(TextFontOption.displayName(for: document.textSettings.fontFamily)) ▾")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("选择字体")

            // Responsive font size stepper (- [size menu] +) with full 24×24 hit targets & hover feedback
            HStack(spacing: 1) {
                StepperIconButton(symbolName: "minus", tooltip: "减小字号") {
                    document.textSettings.fontSize = max(document.textSettings.fontSize - 4, 12)
                }

                Menu {
                    ForEach(fontSizeQuickPresets, id: \.self) { preset in
                        Button {
                            document.textSettings.fontSize = preset
                        } label: {
                            if Int(document.textSettings.fontSize) == Int(preset) {
                                Label("\(Int(preset)) px", systemImage: "checkmark")
                            } else {
                                Text("\(Int(preset)) px")
                            }
                        }
                    }
                } label: {
                    Text("\(Int(document.textSettings.fontSize))")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("点击快速选择常用字号")

                StepperIconButton(symbolName: "plus", tooltip: "增大字号") {
                    document.textSettings.fontSize = min(document.textSettings.fontSize + 4, 120)
                }
            }
            .padding(.horizontal, 2)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))

            Button {
                document.textSettings.isBold.toggle()
            } label: {
                Text("B")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(document.textSettings.isBold ? AppTheme.accentGreen : .primary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(document.textSettings.isBold ? AppTheme.accentGreen.opacity(0.14) : .clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("粗体")

            // Filled background pill style toggle (auto-contrasts text color, e.g. 红底白字 / 暖金棕字)
            Button {
                document.textSettings.hasBackgroundFill.toggle()
            } label: {
                let filled = document.textSettings.hasBackgroundFill
                let bgColor = document.textSettings.effectiveBackgroundColor
                HStack(spacing: 3) {
                    Text("A")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(
                            filled
                                ? Color(nsColor: document.textSettings.effectiveForegroundColor)
                                : Color.primary
                        )
                }
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(bgColor.map { Color(nsColor: $0) } ?? Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            filled
                                ? (colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.16))
                                : Color.primary.opacity(0.22),
                            lineWidth: 0.8
                        )
                )
            }
            .buttonStyle(.plain)
            .help(document.textSettings.hasBackgroundFill ? "背景填充：已开启（自动配反色字，点击关闭）" : "背景填充：关闭（点击开启，如红底白字）")

            pillDivider

            colorSwatches(
                selected: Binding(
                    get: { document.textSettings.color },
                    set: { document.textSettings.color = $0 }
                )
            )
        }
    }

    private var cropControls: some View {
        HStack(spacing: 10) {
            if let rect = document.cropRect {
                Text("\(max(Int(round(rect.width)), 1)) × \(max(Int(round(rect.height)), 1))")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            pillDivider

            Button("重置") {
                document.resetCropRect()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)

            Button("取消") {
                document.cancelCrop()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.primary)

            Button {
                document.applyCrop()
            } label: {
                Text("确认裁切")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(AppTheme.accentGreen, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var pillDivider: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12))
            .frame(width: 0.75, height: 15)
    }

    private func colorSwatches(selected: Binding<NSColor>) -> some View {
        let isCustomColor = !PresetSwatch.defaults.contains { colorsAreClose(selected.wrappedValue, $0.nsColor) }
        let unselectedBorder = colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.18)

        return HStack(spacing: 8) {
            ForEach(PresetSwatch.defaults) { swatch in
                let isSelected = colorsAreClose(selected.wrappedValue, swatch.nsColor)
                Button {
                    selected.wrappedValue = swatch.nsColor
                } label: {
                    Circle()
                        .fill(swatch.color)
                        .frame(width: 15, height: 15)
                        .overlay(
                            Circle()
                                .strokeBorder(unselectedBorder, lineWidth: 0.75)
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(isSelected ? AppTheme.accentGreen : .clear, lineWidth: 1.75)
                                .padding(-2.5)
                        )
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(swatch.name)
            }

            // Sleek circular rainbow wheel button opening macOS native NSColorPanel (zero rectangular overlap)
            Button {
                ColorPanelBridge.shared.open(initialColor: selected.wrappedValue) { newColor in
                    selected.wrappedValue = newColor
                }
            } label: {
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red]),
                            center: .center
                        )
                    )
                    .frame(width: 15, height: 15)
                    .overlay(
                        Circle()
                            .fill(isCustomColor ? Color(nsColor: selected.wrappedValue) : .clear)
                            .frame(width: 7, height: 7)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(unselectedBorder, lineWidth: 0.75)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(isCustomColor ? AppTheme.accentGreen : .clear, lineWidth: 1.75)
                            .padding(-2.5)
                    )
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("更多自定义颜色")
        }
    }

    private func colorsAreClose(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB),
              let cb = b.usingColorSpace(.sRGB) else {
            return false
        }
        return abs(ca.redComponent - cb.redComponent) < 0.03
            && abs(ca.greenComponent - cb.greenComponent) < 0.03
            && abs(ca.blueComponent - cb.blueComponent) < 0.03
    }
}

private struct SlimBrushSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let knobSize: CGFloat = 12
            let trackW = max(w - knobSize, 1)
            let progress = min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
            let knobX = progress * trackW

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.12))
                    .frame(height: 3)

                Capsule()
                    .fill(AppTheme.accentGreen)
                    .frame(width: knobX + knobSize * 0.5, height: 3)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.6)
                    )
                    .shadow(color: .black.opacity(0.24), radius: 1.5, y: 0.5)
                    .offset(x: knobX)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let clampedX = min(max(drag.location.x - knobSize * 0.5, 0), trackW)
                        let pct = clampedX / trackW
                        let raw = range.lowerBound + pct * (range.upperBound - range.lowerBound)
                        value = round(raw)
                    }
            )
        }
        .frame(height: 20)
    }
}

private struct StepperIconButton: View {
    let symbolName: String
    let tooltip: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isHovering ? Color.primary.opacity(0.11) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.arrow.set()
            }
        }
        .help(tooltip)
    }
}

@MainActor
private final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var onColorChanged: ((NSColor) -> Void)?

    func open(initialColor: NSColor, onChange: @escaping (NSColor) -> Void) {
        self.onColorChanged = onChange
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = initialColor
        panel.setTarget(self)
        panel.setAction(#selector(colorDidChange(_:)))
        panel.orderFront(nil)
    }

    @objc private func colorDidChange(_ sender: NSColorPanel) {
        onColorChanged?(sender.color)
    }
}
