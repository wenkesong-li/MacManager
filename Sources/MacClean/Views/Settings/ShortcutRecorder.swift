import AppKit
import Carbon.HIToolbox
import MacCleanKit
import SwiftUI

/// Persist the same physical key and modifiers that RegisterEventHotKey uses.
/// A display label is resolved from the current keyboard layout, never parsed.
struct ShortcutBinding: Hashable, Codable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32

    private static let flags: [(NSEvent.ModifierFlags, UInt32, String)] = [
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        Self.flags.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 }
    }

    var menuModifiers: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        for (flag, mask, _) in Self.flags where modifiers & mask != 0 { flags.insert(flag) }
        if isKeypad { flags.insert(.numericPad) }
        return flags
    }

    var isValid: Bool {
        let required = UInt32(cmdKey | controlKey | optionKey)
        return modifiers & required != 0 && modifiers & ~(required | UInt32(shiftKey)) == 0
            && !menuKey.isEmpty
    }

    private static let functionCodes = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    private static let specialKeys: [Int: (String, String)] = [
        kVK_Return: ("\r", "↩"), kVK_Tab: ("\t", "⇥"), kVK_Delete: ("\u{7F}", "⌫"),
        kVK_ANSI_KeypadEnter: ("\u{3}", "⌤"), kVK_ForwardDelete: ("\u{F728}", "⌦"),
        kVK_UpArrow: ("\u{F700}", "↑"), kVK_DownArrow: ("\u{F701}", "↓"),
        kVK_LeftArrow: ("\u{F702}", "←"), kVK_RightArrow: ("\u{F703}", "→"),
        kVK_Home: ("\u{F729}", "↖"), kVK_End: ("\u{F72B}", "↘"),
        kVK_PageUp: ("\u{F72C}", "⇞"), kVK_PageDown: ("\u{F72D}", "⇟")
    ]

    private var isKeypad: Bool {
        switch Int(keyCode) {
        case kVK_ANSI_Keypad0...kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
             kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus,
             kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadEnter, kVK_ANSI_KeypadMinus,
             kVK_ANSI_KeypadEquals, kVK_JIS_KeypadComma: true
        default: false
        }
    }

    private var key: (menu: String, label: String) {
        let code = Int(keyCode)
        if let special = Self.specialKeys[code] { return special }
        if code == kVK_Space { return (" ", L10n.tr("空格", "Space")) }
        if let index = Self.functionCodes.firstIndex(of: code), let scalar = Unicode.Scalar(0xF704 + index) {
            return (String(scalar), "F\(index + 1)")
        }
        guard code <= kVK_ANSI_Grave || code == kVK_JIS_Yen || code == kVK_JIS_Underscore || isKeypad,
              let character = layoutCharacter else { return ("", "") }
        return (character.lowercased(), character.uppercased())
    }

    private var layoutCharacter: String? {
        guard let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }
        return withExtendedLifetime(layout) {
            guard let raw = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(data) else { return nil }
            var state: UInt32 = 0
            var length = 0
            var output = [UniChar](repeating: 0, count: 8)
            let result = UCKeyTranslate(UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self),
                                        UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, output.count, &length, &output)
            guard result == noErr, length > 0 else { return nil }
            let character = String(decoding: output.prefix(length), as: UTF16.self)
            return character.count == 1 && character.rangeOfCharacter(from: .controlCharacters) == nil ? character : nil
        }
    }

    fileprivate var modifierLabel: String {
        Self.flags.compactMap { modifiers & $0.1 == 0 ? nil : $0.2 }.joined()
    }

    var display: String { modifierLabel + (isKeypad ? L10n.tr("小键盘 ", "Pad ") : "") + key.label }
    var menuKey: String { key.menu }

    var keyboardShortcut: KeyboardShortcut? {
        // SwiftUI has no numeric-pad modifier. An unqualified digit would
        // unexpectedly bind the top row as well.
        guard !isKeypad, isValid, let character = menuKey.first else { return nil }
        let flags = menuModifiers
        var modifiers = SwiftUI.EventModifiers()
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: modifiers)
    }
}

struct ShortcutRecorder: View {
    let value: ShortcutBinding?
    let onChange: (ShortcutBinding?) -> Void
    let onRecording: (Bool) -> Void

    @Environment(\.isEnabled) private var enabled
    @State private var recording = false
    @State private var held = ""
    @State private var invalid = false

    private var label: String {
        if !recording { return value?.display ?? L10n.tr("录入快捷键", "Set shortcut") }
        if invalid { return L10n.tr("请加 ⌃、⌥ 或 ⌘", "Add ⌃, ⌥ or ⌘") }
        return held.isEmpty ? L10n.tr("按下组合键…", "Press keys…") : held + " …"
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if recording { stop() }
                else {
                    recording = true
                    onRecording(true)
                }
            } label: {
                HStack(spacing: 6) {
                    ManagerSymbol("keyboard").foregroundStyle(recording ? Color.accentColor : .secondary)
                    Text(label).font(.system(size: 12, weight: .medium, design: .rounded))
                        .multilineTextAlignment(.center).allowsTightening(true)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(invalid ? Color.orange : value == nil && !recording ? .secondary : .primary)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
            }
            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            .accessibilityLabel(label)
            .help(recording ? L10n.tr("Esc 取消，删除键清空", "Esc cancels, Delete clears")
                            : L10n.tr("点击并按下新的组合键", "Click and press a new shortcut"))
            if recording || value != nil {
                let hint = recording ? L10n.tr("取消录入", "Cancel recording") : L10n.tr("清除快捷键", "Clear shortcut")
                Button {
                    if recording { stop() } else { onChange(nil) }
                } label: {
                    ManagerSymbol(recording ? "xmark" : "xmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
                .accessibilityLabel(hint)
                .help(hint)
            }
        }
        .buttonStyle(.plain)
        .frame(width: 160)
        .background((recording ? Color.managerAccent : Color.primary).opacity(recording ? 0.1 : 0.045),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(recording ? Color.managerAccent : Color.primary.opacity(0.12), lineWidth: recording ? 1.5 : 1)
            .allowsHitTesting(false))
        .background {
            if recording { RecorderInput(receive: receive, cancel: stop) }
        }
        .onDisappear(perform: stop)
        .onChange(of: enabled) { _, enabled in if !enabled { stop() } }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        held = ""
        invalid = false
        onRecording(false)
    }

    private func receive(_ event: NSEvent) -> Bool {
        let shortcut = ShortcutBinding(keyCode: UInt32(event.keyCode),
                                       modifiers: ShortcutBinding.carbonModifiers(event.modifierFlags))
        if event.type == .flagsChanged {
            held = shortcut.modifierLabel
            if !held.isEmpty { invalid = false }
            return false
        }
        guard !event.isARepeat else { return true }
        let code = Int(event.keyCode)
        if code == kVK_Escape {
            stop()
        } else if code == kVK_Tab && shortcut.modifiers & ~UInt32(shiftKey) == 0 {
            stop()
            return false
        } else if (code == kVK_Delete || code == kVK_ForwardDelete) && shortcut.modifiers == 0 {
            stop()
            onChange(nil)
        } else if shortcut.isValid {
            stop()
            onChange(shortcut)
        } else {
            invalid = true
        }
        return true
    }
}

/// Only present while the user is recording. A local monitor sees ⌘ shortcuts
/// before NSMenu and the app's SwiftUI commands, even for ⌘, and ⌘1…9.
private struct RecorderInput: NSViewRepresentable {
    let receive: (NSEvent) -> Bool
    let cancel: () -> Void

    func makeNSView(context: Context) -> Receiver { Receiver() }
    func updateNSView(_ view: Receiver, context: Context) {
        view.receive = receive
        view.cancel = cancel
    }

    static func dismantleNSView(_ view: Receiver, coordinator: ()) { view.stop() }

    final class Receiver: NSView {
        var receive: ((NSEvent) -> Bool)?
        var cancel: (() -> Void)?
        private var token: Any?
        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                guard window.isKeyWindow, window.makeFirstResponder(self) else {
                    self.cancel?()
                    return
                }
                NotificationCenter.default.addObserver(self, selector: #selector(self.lostFocus),
                    name: NSWindow.didResignKeyNotification, object: window)
                self.token = NSEvent.addLocalMonitorForEvents(
                    matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
                ) { [weak self] event in
                    guard let self else { return event }
                    guard let window = self.window, window.isKeyWindow, window.firstResponder === self,
                          event.window === window || (event.window == nil && NSApp.keyWindow === window) else {
                        self.lostFocus()
                        return event
                    }
                    if event.type == .keyDown || event.type == .flagsChanged {
                        return self.receive?(event) == true ? nil : event
                    }
                    if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.lostFocus() }
                    return event
                }
            }
        }

        override func resignFirstResponder() -> Bool {
            lostFocus()
            return true
        }

        @objc private func lostFocus() {
            guard token != nil else { return }
            stop()
            cancel?()
        }

        func stop() {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            if let token { NSEvent.removeMonitor(token) }
            token = nil
        }
    }
}
