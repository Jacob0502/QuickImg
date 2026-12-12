import AppKit
import Carbon.HIToolbox
import SwiftUI

public struct ShortcutSettingsView: View {
    @ObservedObject var shortcutManager: ShortcutManager
    @Environment(\.dismiss) private var dismiss

    @State private var recordingAction: ShortcutAction?
    @State private var feedbackMessage: String?
    @State private var keyMonitor: Any?

    public init(shortcutManager: ShortcutManager) {
        self.shortcutManager = shortcutManager
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义快捷键")
                        .font(.system(size: 16, weight: .semibold))
                    Text("点击右侧快捷键框后直接按下按键即可修改；按 ⌫ 清除，按 Esc 取消")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            // Action rows (core defaults first, reserved unassigned actions below)
            ScrollView {
                let coreActions = ShortcutAction.allCases.filter { !$0.isReservedByDefault }
                let reservedActions = ShortcutAction.allCases.filter { $0.isReservedByDefault }

                VStack(spacing: 0) {
                    ForEach(coreActions) { action in
                        shortcutRow(for: action)
                        if action != coreActions.last {
                            Divider()
                                .padding(.leading, 20)
                        }
                    }

                    HStack {
                        Text("预留功能（默认未设置，可按需自定义）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.035))

                    ForEach(reservedActions) { action in
                        shortcutRow(for: action)
                        if action != reservedActions.last {
                            Divider()
                                .padding(.leading, 20)
                        }
                    }
                }
            }
            .frame(maxHeight: 390)

            if let message = feedbackMessage {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(AppTheme.accentGreen)
                    Text(message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(AppTheme.accentGreen.opacity(0.09))
            }

            Divider()

            // Fixed native interactions hint
            HStack(spacing: 14) {
                Label("触控板双指捏合：原生缩放", systemImage: "hand.pinch")
                Label("⌘V：粘贴图片", systemImage: "doc.on.clipboard")
                Label("空格+拖动：平移", systemImage: "hand.draw")
            }
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 20)
            .padding(.top, 10)

            // Footer actions
            HStack {
                Button("恢复默认") {
                    stopRecording()
                    shortcutManager.resetToDefaults()
                    feedbackMessage = "已恢复全部默认快捷键"
                }

                Spacer()

                Button {
                    stopRecording()
                    dismiss()
                } label: {
                    Text("完成")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 26)
                        .background(AppTheme.accentGreen, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 480)
        .onDisappear {
            stopRecording()
        }
    }

    private func shortcutRow(for action: ShortcutAction) -> some View {
        let isRecording = recordingAction == action
        let labelText = isRecording ? "请按下按键…" : shortcutManager.displayString(for: action)
        let isUnset = !isRecording && shortcutManager.combo(for: action) == nil

        return HStack(spacing: 12) {
            Text(action.title)
                .font(.system(size: 13))
                .foregroundStyle(.primary)

            Spacer()

            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording(for: action)
                }
            } label: {
                Text(labelText)
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(
                        isRecording ? AppTheme.accentGreen : (isUnset ? Color.secondary : Color.primary)
                    )
                    .frame(minWidth: 96, minHeight: 26)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRecording ? AppTheme.accentGreen.opacity(0.12) : Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                isRecording ? AppTheme.accentGreen : Color.primary.opacity(0.12),
                                lineWidth: isRecording ? 1.5 : 0.75
                            )
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func startRecording(for action: ShortcutAction) {
        stopRecording()
        recordingAction = action
        feedbackMessage = nil

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Ignore bare modifier keys
            if KeyCodeFormatter.isModifierOnlyKeyCode(event.keyCode) {
                return nil
            }

            // Escape cancels recording
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }

            let mods = event.modifierFlags.intersection(KeyCombo.relevantModifiers)

            // Bare Delete/Backspace clears shortcut
            if (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete)) && mods.isEmpty {
                shortcutManager.setShortcut(nil, for: action)
                feedbackMessage = "已清除「\(action.shortTitle)」的快捷键"
                stopRecording()
                return nil
            }

            // Block system quit/close combos so user cannot lock themselves out
            if mods == .command && (event.keyCode == UInt16(kVK_ANSI_Q) || event.keyCode == UInt16(kVK_ANSI_W)) {
                feedbackMessage = "⌘Q / ⌘W 为系统保留快捷键，请选择其他按键"
                return nil
            }

            let newCombo = KeyCombo(keyCode: event.keyCode, modifiers: mods)
            if let replaced = shortcutManager.setShortcut(newCombo, for: action) {
                feedbackMessage = "已将 \(newCombo.displayString) 分配给「\(action.shortTitle)」（原「\(replaced.shortTitle)」已清除）"
            } else {
                feedbackMessage = "已将「\(action.shortTitle)」设为 \(newCombo.displayString)"
            }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recordingAction = nil
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
