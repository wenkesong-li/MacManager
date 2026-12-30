import AppKit
import Carbon.HIToolbox
import MacCleanKit

enum ClipOperation {
    case useDefault, copy, paste, plain

    @MainActor static func forClick() -> Self {
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) { return flags.contains(.shift) ? .plain : .paste }
        return flags.contains(.command) ? .copy : .useDefault
    }
}

/// The panel is non-activating. Paste only into the app that had focus
/// when it opened. Never activate a background app or send global keystrokes.
@MainActor
struct ClipPaste {
    let app: NSRunningApplication?

    private var target: NSRunningApplication? {
        guard let app, !app.isTerminated, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app == NSWorkspace.shared.frontmostApplication, app.isActive else { return nil }
        return app
    }

    var title: String {
        guard let name = target?.localizedName else {
            return L10n.tr("当前无外部应用，将仅复制", "No external app. Copy only.")
        }
        return L10n.format("粘贴到 \(name)", "Paste into \(name)")
    }

    // A fixed ANSI-V key can invoke a different command on Dvorak and
    // other layouts. Find the key producing Command-V on the active layout.
    private var pasteKey: CGKeyCode? {
        guard let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }
        return withExtendedLifetime(layout) {
            guard let raw = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(data) else { return nil }
            let map = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
            for code in [kVK_ANSI_V] + Array(0...kVK_ANSI_Grave) {
                var state: UInt32 = 0
                var length = 0
                var result = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(map, UInt16(code), UInt16(kUCKeyActionDown),
                                            UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &state,
                                            result.count, &length, &result)
                if status == noErr, length == 1, result[0] == 0x76 || result[0] == 0x56 { return CGKeyCode(code) }
            }
            return nil
        }
    }

    func fallbackReason() -> String? {
        if target == nil { return L10n.tr("没有可用的目标应用", "Target unavailable") }
        if IsSecureEventInputEnabled() { return L10n.tr("安全输入已开启", "Secure input is on") }
        if pasteKey == nil { return L10n.tr("未找到粘贴键", "Paste key unavailable") }
        if !CGPreflightPostEventAccess() {
            let pane = MenuShelf.permissionName
            return L10n.format("请在“\(pane)”中授权 Mac Manager", "Allow Mac Manager in \(pane)")
        }
        return nil
    }

    func sendIfReady(history: ClipHistory) {
        let generation = history.copyGeneration
        Task { @MainActor in
            // Let the quick panel and any context menu yield the keyboard.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let app = target, fallbackReason() == nil,
                  history.hasCurrentCopy(generation), let key = pasteKey,
                  let source = CGEventSource(stateID: .privateState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            else { return }
            for event in [down, up] {
                event.flags = .maskCommand
                event.postToPid(app.processIdentifier)
            }
        }
    }
}
