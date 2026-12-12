import AppKit
import SwiftUI

public enum AppTheme {
    /// Clean WeChat-inspired fresh green accent (#07C160)
    public static let accentNSColor = NSColor(srgbRed: 7.0 / 255.0, green: 193.0 / 255.0, blue: 96.0 / 255.0, alpha: 1.0)
    public static let accentGreen = Color(nsColor: accentNSColor)
}

/// Top-level application workflow state:
/// - `.viewing`: Browse folder images left/right, zoom, flip/rotate; editing disabled.
/// - `.editing`: Brush, text, crop, zoom, flip, undo, finish (copies to clipboard); folder switching locked until finished.
public enum AppSessionMode: Equatable {
    case viewing
    case editing
}

public enum EditorMode: Equatable {
    case pan
    case brush
    case text
    case crop
}

public enum ViewToolbarAction: String, CaseIterable, Identifiable, Equatable {
    case previousImage
    case nextImage
    case zoomOut
    case zoomIn
    case rotate
    case flipHorizontal
    case flipVertical
    case enterEdit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .previousImage: return "上一张"
        case .nextImage: return "下一张"
        case .zoomOut: return "缩小"
        case .zoomIn: return "放大"
        case .rotate: return "旋转 90°"
        case .flipHorizontal: return "水平翻转"
        case .flipVertical: return "垂直翻转"
        case .enterEdit: return "编辑"
        }
    }

    public var symbolName: String {
        switch self {
        case .previousImage: return "arrow.left"
        case .nextImage: return "arrow.right"
        case .zoomOut: return "minus.magnifyingglass"
        case .zoomIn: return "plus.magnifyingglass"
        case .rotate: return "rotate.right"
        case .flipHorizontal: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .flipVertical: return "arrow.up.and.down.righttriangle.up.righttriangle.down"
        case .enterEdit: return "square.and.pencil"
        }
    }

    public var shortcutAction: ShortcutAction {
        switch self {
        case .previousImage: return .previousImage
        case .nextImage: return .nextImage
        case .zoomOut: return .zoomOut
        case .zoomIn: return .zoomIn
        case .rotate: return .rotate
        case .flipHorizontal: return .flipHorizontal
        case .flipVertical: return .flipVertical
        case .enterEdit: return .enterEdit
        }
    }
}

/// Edit-mode toolbar actions (sequentially arranged; Brush is always standalone when narrow).
public enum ToolbarAction: String, CaseIterable, Identifiable, Equatable {
    case brush
    case text
    case crop
    case zoomIn
    case zoomOut
    case rotate
    case flipHorizontal
    case flipVertical
    case undo

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .brush: return "画笔"
        case .text: return "文字"
        case .crop: return "裁切"
        case .zoomIn: return "放大"
        case .zoomOut: return "缩小"
        case .rotate: return "旋转 90°"
        case .flipHorizontal: return "水平翻转"
        case .flipVertical: return "垂直翻转"
        case .undo: return "撤回"
        }
    }

    public var symbolName: String {
        switch self {
        case .brush: return "paintbrush.pointed"
        case .text: return "t.square"
        case .crop: return "crop"
        case .zoomIn: return "plus.magnifyingglass"
        case .zoomOut: return "minus.magnifyingglass"
        case .rotate: return "rotate.right"
        case .flipHorizontal: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .flipVertical: return "arrow.up.and.down.righttriangle.up.righttriangle.down"
        case .undo: return "arrow.uturn.backward"
        }
    }

    public var shortcutAction: ShortcutAction {
        switch self {
        case .brush: return .brush
        case .text: return .text
        case .crop: return .crop
        case .zoomIn: return .zoomIn
        case .zoomOut: return .zoomOut
        case .rotate: return .rotate
        case .flipHorizontal: return .flipHorizontal
        case .flipVertical: return .flipVertical
        case .undo: return .undo
        }
    }
}

public enum ToolbarLayoutPlan: Equatable {
    /// All function buttons sequentially in one clean single row.
    case sequential([ToolbarAction])
    /// Available width cannot fit all buttons sequentially in one row:
    /// Brush is guaranteed to be listed separately on its own, while remaining buttons
    /// stay sequential up to available width and overflow the rest into a menu.
    case brushStandalone(visibleOthers: [ToolbarAction], overflowed: [ToolbarAction])
}

public enum ToolbarLayoutCalculator {
    public static let spacing: CGFloat = 6
    public static let iconButtonWidth: CGFloat = 30
    public static let brushStandaloneWidth: CGFloat = 36
    public static let overflowButtonWidth: CGFloat = 30
    public static let dividerWidth: CGFloat = 13

    public static func calculate(
        availableWidth: CGFloat,
        actions: [ToolbarAction] = ToolbarAction.allCases
    ) -> ToolbarLayoutPlan {
        let count = actions.count
        guard count > 0 else { return .sequential([]) }

        // Account for subtle dividers before Zoom and Undo when shown sequentially
        let dividerCount = (actions.contains(.zoomIn) ? 1 : 0) + (actions.contains(.undo) ? 1 : 0)
        let extraDividers = CGFloat(dividerCount) * dividerWidth
        let totalSequentialWidth = CGFloat(count) * iconButtonWidth
            + CGFloat(max(count - 1, 0)) * spacing
            + extraDividers

        if availableWidth >= totalSequentialWidth {
            return .sequential(actions)
        }

        // Cannot fit sequentially in one row: Brush MUST be separately listed & pinned.
        let others = actions.filter { $0 != .brush }
        let reserved = brushStandaloneWidth + dividerWidth + overflowButtonWidth + spacing * 2
        let remaining = max(availableWidth - reserved, 0)
        let maxVisibleOthers = Int(floor((remaining + spacing) / (iconButtonWidth + spacing)))
        let clampedCount = min(max(maxVisibleOthers, 0), max(others.count - 1, 0))

        let visible = Array(others.prefix(clampedCount))
        let overflowed = Array(others.dropFirst(clampedCount))
        return .brushStandalone(visibleOthers: visible, overflowed: overflowed)
    }
}

public struct PresetSwatch: Identifiable {
    public let id: String
    public let name: String
    public let nsColor: NSColor

    public var color: Color { Color(nsColor: nsColor) }

    public static let defaults: [PresetSwatch] = [
        PresetSwatch(id: "red", name: "红色", nsColor: NSColor(srgbRed: 245 / 255, green: 78 / 255, blue: 78 / 255, alpha: 1)),
        PresetSwatch(id: "yellow", name: "暖金黄", nsColor: NSColor(srgbRed: 245 / 255, green: 199 / 255, blue: 76 / 255, alpha: 1)),
        PresetSwatch(id: "green", name: "绿色", nsColor: NSColor(srgbRed: 7 / 255, green: 193 / 255, blue: 96 / 255, alpha: 1)),
        PresetSwatch(id: "blue", name: "蓝色", nsColor: NSColor(srgbRed: 24 / 255, green: 144 / 255, blue: 255 / 255, alpha: 1)),
        PresetSwatch(id: "black", name: "黑色", nsColor: NSColor(srgbRed: 34 / 255, green: 34 / 255, blue: 36 / 255, alpha: 1)),
        PresetSwatch(id: "white", name: "白色", nsColor: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ]
}

public struct TextFontOption: Identifiable, Equatable {
    public let id: String
    public let displayName: String
    public let familyName: String?

    public static let available: [TextFontOption] = {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        let candidates: [(display: String, families: [String])] = [
            ("行楷", ["Xingkai SC", "STXingkai"]),
            ("楷体", ["Kaiti SC", "STKaiti", "Kai"]),
            ("宋体", ["Songti SC", "STSong"]),
            ("圆体", ["Yuanti SC"]),
            ("翩翩体", ["HanziPen SC"]),
            ("手札体", ["Hannotate SC"]),
            ("娃娃体", ["Wawati SC"]),
            ("隶书", ["Baoli SC", "Libian SC"])
        ]

        var options: [TextFontOption] = [
            TextFontOption(id: "system", displayName: "默认", familyName: nil)
        ]
        for item in candidates {
            if let matched = item.families.first(where: { installed.contains($0) }) {
                options.append(TextFontOption(id: matched, displayName: item.display, familyName: matched))
            }
        }
        return options
    }()

    public static func displayName(for familyName: String?) -> String {
        guard let family = familyName else { return "默认" }
        return available.first(where: { $0.familyName == family })?.displayName ?? family
    }
}

public struct BrushSettings: Equatable {
    public var color: NSColor
    public var lineWidth: CGFloat

    public init(
        color: NSColor = NSColor(srgbRed: 245 / 255, green: 78 / 255, blue: 78 / 255, alpha: 1),
        lineWidth: CGFloat = 8.0
    ) {
        self.color = color
        self.lineWidth = lineWidth
    }
}

public struct TextSettings: Equatable {
    public var color: NSColor
    public var fontSize: CGFloat
    public var isBold: Bool
    public var hasBackgroundFill: Bool
    public var fontFamily: String?

    public init(
        color: NSColor = NSColor(srgbRed: 245 / 255, green: 78 / 255, blue: 78 / 255, alpha: 1),
        fontSize: CGFloat = 32.0,
        isBold: Bool = false,
        hasBackgroundFill: Bool = false,
        fontFamily: String? = nil
    ) {
        self.color = color
        self.fontSize = fontSize
        self.isBold = isBold
        self.hasBackgroundFill = hasBackgroundFill
        self.fontFamily = fontFamily
    }

    public var effectiveForegroundColor: NSColor {
        hasBackgroundFill ? TextAnnotation.contrastingTextColor(for: color) : color
    }

    public var effectiveBackgroundColor: NSColor? {
        hasBackgroundFill ? TextAnnotation.harmonizedBackgroundColor(for: color) : nil
    }
}

public struct TextAnnotation: Identifiable, Equatable {
    public let id: UUID
    public var text: String
    /// Top-left of the text glyph area in image pixel coordinates.
    public var origin: CGPoint
    public var fontSize: CGFloat
    public var isBold: Bool
    /// Text color when `hasBackgroundFill == false`; pill base color when `hasBackgroundFill == true`.
    public var color: NSColor
    public var hasBackgroundFill: Bool
    public var fontFamily: String?

    public init(
        id: UUID = UUID(),
        text: String,
        origin: CGPoint,
        fontSize: CGFloat,
        isBold: Bool,
        color: NSColor,
        hasBackgroundFill: Bool,
        fontFamily: String? = nil
    ) {
        self.id = id
        self.text = text
        self.origin = origin
        self.fontSize = fontSize
        self.isBold = isBold
        self.color = color
        self.hasBackgroundFill = hasBackgroundFill
        self.fontFamily = fontFamily
    }

    public var foregroundColor: NSColor {
        hasBackgroundFill ? Self.contrastingTextColor(for: color) : color
    }

    public var backgroundColor: NSColor? {
        hasBackgroundFill ? Self.harmonizedBackgroundColor(for: color) : nil
    }

    public var bgPadX: CGFloat {
        hasBackgroundFill ? max(round(fontSize * 0.26), 5) : 0
    }

    public var bgPadY: CGFloat {
        hasBackgroundFill ? max(round(fontSize * 0.14), 3) : 0
    }

    public var cornerRadius: CGFloat {
        max(round(fontSize * 0.22), 4)
    }

    /// Gently softens harsh neon yellows into a warm creamy-gold stationery highlight when used as a fill.
    public static func harmonizedBackgroundColor(for base: NSColor) -> NSColor {
        let srgb = base.usingColorSpace(.sRGB) ?? base
        if isWarmYellowHue(srgb) {
            // Soft warm cream-gold highlight (#FFE89E style) instead of harsh caution-sign yellow
            let cream = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.80, alpha: 1.0)
            return srgb.blended(withFraction: 0.35, of: cream) ?? srgb
        }
        return srgb
    }

    /// Selects a tasteful high-contrast foreground color for filled pills:
    /// - Warm yellow/gold fills -> rich warm chestnut brown (#663C00) instead of harsh cold black
    /// - Neutral light/white fills -> deep charcoal (#222222)
    /// - Rich/dark fills (red, green, blue, black, etc.) -> crisp pure white (#FFFFFF)
    public static func contrastingTextColor(for background: NSColor) -> NSColor {
        let srgb = background.usingColorSpace(.sRGB) ?? background
        let luminance = 0.299 * srgb.redComponent + 0.587 * srgb.greenComponent + 0.114 * srgb.blueComponent
        if luminance > 0.62 {
            if isWarmYellowHue(srgb) {
                return NSColor(srgbRed: 102 / 255, green: 60 / 255, blue: 0 / 255, alpha: 1)
            }
            return NSColor(srgbRed: 34 / 255, green: 34 / 255, blue: 36 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    }

    private static func isWarmYellowHue(_ srgb: NSColor) -> Bool {
        srgb.redComponent > 0.78 && srgb.greenComponent > 0.62 && srgb.blueComponent < 0.55
    }
}
