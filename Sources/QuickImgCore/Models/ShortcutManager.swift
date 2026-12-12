import AppKit
import Carbon.HIToolbox
import Foundation

public enum ShortcutAction: String, CaseIterable, Codable, Identifiable, Equatable {
    // Core pre-configured shortcuts
    case undo
    case brush
    case zoomIn
    case zoomOut
    case previousImage
    case nextImage
    case rotate

    // Reserved shortcuts (unset by default; user can bind anytime)
    case enterEdit
    case text
    case crop
    case flipHorizontal
    case flipVertical

    public var id: String { rawValue }

    public var isReservedByDefault: Bool {
        defaultCombo == nil
    }

    public var title: String {
        switch self {
        case .undo: return "撤回上一步"
        case .brush: return "画笔工具（编辑模式）"
        case .zoomIn: return "放大图片（以鼠标为定位点）"
        case .zoomOut: return "缩小图片（以鼠标为定位点）"
        case .previousImage: return "上一张图片（查看模式）"
        case .nextImage: return "下一张图片（查看模式）"
        case .rotate: return "旋转翻转（顺时针 90°）"
        case .enterEdit: return "进入编辑模式"
        case .text: return "输入文字（编辑模式）"
        case .crop: return "裁切图片（编辑模式）"
        case .flipHorizontal: return "水平镜像翻转"
        case .flipVertical: return "垂直镜像翻转"
        }
    }

    public var shortTitle: String {
        switch self {
        case .undo: return "撤回"
        case .brush: return "画笔"
        case .zoomIn: return "放大"
        case .zoomOut: return "缩小"
        case .previousImage: return "上一张"
        case .nextImage: return "下一张"
        case .rotate: return "旋转 90°"
        case .enterEdit: return "编辑"
        case .text: return "文字"
        case .crop: return "裁切"
        case .flipHorizontal: return "水平翻转"
        case .flipVertical: return "垂直翻转"
        }
    }

    public var defaultCombo: KeyCombo? {
        switch self {
        case .undo:
            return KeyCombo(keyCode: UInt16(kVK_ANSI_Z), modifiers: .command)
        case .brush:
            return KeyCombo(keyCode: UInt16(kVK_ANSI_B), modifiers: [])
        case .zoomIn:
            return KeyCombo(keyCode: UInt16(kVK_ANSI_Equal), modifiers: .command)
        case .zoomOut:
            return KeyCombo(keyCode: UInt16(kVK_ANSI_Minus), modifiers: .command)
        case .previousImage:
            return KeyCombo(keyCode: UInt16(kVK_LeftArrow), modifiers: [])
        case .nextImage:
            return KeyCombo(keyCode: UInt16(kVK_RightArrow), modifiers: [])
        case .rotate:
            return KeyCombo(keyCode: UInt16(kVK_ANSI_R), modifiers: [])
        case .enterEdit, .text, .crop, .flipHorizontal, .flipVertical:
            return nil
        }
    }
}

public struct KeyCombo: Codable, Equatable, Hashable {
    public let keyCode: UInt16
    public let modifiersRawValue: UInt

    public static let relevantModifiers: NSEvent.ModifierFlags = [
        .command, .option, .control, .shift
    ]

    public var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRawValue).intersection(Self.relevantModifiers)
    }

    public init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiersRawValue = modifiers.intersection(Self.relevantModifiers).rawValue
    }

    public var displayString: String {
        var result = ""
        let mods = modifiers
        if mods.contains(.control) { result += "⌃" }
        if mods.contains(.option) { result += "⌥" }
        if mods.contains(.shift) { result += "⇧" }
        if mods.contains(.command) { result += "⌘" }

        // Display ⌘= naturally as ⌘+ for macOS convention.
        if keyCode == UInt16(kVK_ANSI_Equal) && mods == .command {
            return "⌘+"
        }
        return result + KeyCodeFormatter.name(for: keyCode)
    }
}

public enum KeyCodeFormatter {
    public static func name(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_ANSI_KeypadPlus: return "Num+"
        case kVK_ANSI_KeypadMinus: return "Num-"
        case kVK_ANSI_KeypadMultiply: return "Num*"
        case kVK_ANSI_KeypadDivide: return "Num/"
        case kVK_ANSI_Keypad0: return "Num0"
        case kVK_ANSI_Keypad1: return "Num1"
        case kVK_ANSI_Keypad2: return "Num2"
        case kVK_ANSI_Keypad3: return "Num3"
        case kVK_ANSI_Keypad4: return "Num4"
        case kVK_ANSI_Keypad5: return "Num5"
        case kVK_ANSI_Keypad6: return "Num6"
        case kVK_ANSI_Keypad7: return "Num7"
        case kVK_ANSI_Keypad8: return "Num8"
        case kVK_ANSI_Keypad9: return "Num9"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(keyCode))"
        }
    }

    public static func isModifierOnlyKeyCode(_ keyCode: UInt16) -> Bool {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand,
             kVK_Shift, kVK_RightShift,
             kVK_Option, kVK_RightOption,
             kVK_Control, kVK_RightControl,
             kVK_CapsLock, kVK_Function:
            return true
        default:
            return false
        }
    }
}

@MainActor
public final class ShortcutManager: ObservableObject {
    public static let shared = ShortcutManager()

    @Published public private(set) var bindings: [ShortcutAction: KeyCombo] = [:]

    private let defaults: UserDefaults
    private let storageKey = "QuickImg.CustomShortcuts.v2"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    public func combo(for action: ShortcutAction) -> KeyCombo? {
        bindings[action]
    }

    public func displayString(for action: ShortcutAction) -> String {
        bindings[action]?.displayString ?? "未设置"
    }

    /// Assigns a new shortcut (or nil to unbind). If another action already used `combo`,
    /// that previous action is unbound and returned so the UI can notify the user.
    @discardableResult
    public func setShortcut(_ combo: KeyCombo?, for action: ShortcutAction) -> ShortcutAction? {
        var replacedAction: ShortcutAction?
        if let combo = combo {
            for (otherAction, otherCombo) in bindings where otherAction != action && otherCombo == combo {
                bindings.removeValue(forKey: otherAction)
                replacedAction = otherAction
            }
            bindings[action] = combo
        } else {
            bindings.removeValue(forKey: action)
        }
        save()
        return replacedAction
    }

    public func resetToDefaults() {
        bindings = Self.defaultBindings()
        save()
    }

    public func action(for event: NSEvent) -> ShortcutAction? {
        action(forKeyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    public func action(forKeyCode keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> ShortcutAction? {
        let normalized = KeyCombo(keyCode: keyCode, modifiers: modifiers)

        // 1. Exact match
        if let exact = bindings.first(where: { $0.value == normalized })?.key {
            return exact
        }

        // 2. Ergonomic equivalents for Zoom +/- keys:
        // Allow Shift+= (+) or Numpad + to trigger a binding on = with the same non-shift modifiers,
        // and Numpad - to trigger a binding on - with the same modifiers.
        let modsWithoutShift = normalized.modifiers.subtracting(.shift)
        if keyCode == UInt16(kVK_ANSI_Equal) && normalized.modifiers.contains(.shift) {
            let eqCombo = KeyCombo(keyCode: UInt16(kVK_ANSI_Equal), modifiers: modsWithoutShift)
            if let match = bindings.first(where: { $0.value == eqCombo })?.key {
                return match
            }
        }
        if keyCode == UInt16(kVK_ANSI_KeypadPlus) {
            let eqCombo = KeyCombo(keyCode: UInt16(kVK_ANSI_Equal), modifiers: normalized.modifiers)
            if let match = bindings.first(where: { $0.value == eqCombo })?.key {
                return match
            }
        }
        if keyCode == UInt16(kVK_ANSI_KeypadMinus) {
            let minusCombo = KeyCombo(keyCode: UInt16(kVK_ANSI_Minus), modifiers: normalized.modifiers)
            if let match = bindings.first(where: { $0.value == minusCombo })?.key {
                return match
            }
        }
        if keyCode == UInt16(kVK_ANSI_Keypad0) {
            let zeroCombo = KeyCombo(keyCode: UInt16(kVK_ANSI_0), modifiers: normalized.modifiers)
            if let match = bindings.first(where: { $0.value == zeroCombo })?.key {
                return match
            }
        }

        return nil
    }

    public static func defaultBindings() -> [ShortcutAction: KeyCombo] {
        var result: [ShortcutAction: KeyCombo] = [:]
        for action in ShortcutAction.allCases {
            if let combo = action.defaultCombo {
                result[action] = combo
            }
        }
        return result
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: KeyCombo?].self, from: data) else {
            bindings = Self.defaultBindings()
            return
        }
        var loaded: [ShortcutAction: KeyCombo] = [:]
        for action in ShortcutAction.allCases {
            if let storedOpt = decoded[action.rawValue] {
                if let combo = storedOpt {
                    loaded[action] = combo
                }
            } else if let defaultCombo = action.defaultCombo {
                loaded[action] = defaultCombo
            }
        }
        bindings = loaded
    }

    private func save() {
        var payload: [String: KeyCombo?] = [:]
        for action in ShortcutAction.allCases {
            payload[action.rawValue] = bindings[action]
        }
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
