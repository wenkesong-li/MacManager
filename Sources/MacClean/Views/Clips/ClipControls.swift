import SwiftUI
import Carbon.HIToolbox
import MacCleanKit
import UniformTypeIdentifiers

struct ClipSkipButton: View {
    private let history = ClipHistory.shared

    var body: some View {
        Button { history.toggleSkipNext() } label: {
            Label(history.skippingNext ? L10n.tr("取消跳过", "Cancel skip") : L10n.tr("跳过下次", "Skip next"),
                  managerSymbol: history.skippingNext ? "eye.slash.fill" : "forward.end.fill")
        }
        .buttonStyle(ToolActionStyle(history.skippingNext ? .primary : .secondary, compact: true))
        .accessibilityAddTraits(history.skippingNext ? .isSelected : [])
        .help(L10n.tr("跳过下一次系统剪贴板变化，随后自动恢复记录。", "Skip the next clipboard change, then automatically resume recording."))
    }
}

struct ClipLabelDraft: Identifiable {
    let id: UUID
    var text: String

    init(_ entry: ClipEntry) {
        id = entry.id
        text = entry.label
    }
}

struct ClipLabelEditor: View {
    @State var draft: ClipLabelDraft
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.tr("编辑标签", "Edit label"), managerSymbol: "tag")
                .font(.title3.bold())
            Text(L10n.tr("标签可用于搜索，不会更改复制内容。留空可移除标签，退出应用时自动清空。",
                         "Search by label without changing the copied content. Leave blank to remove. Labels are cleared on quit."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(L10n.tr("例如：常用地址", "Example: Mailing address"), text: $draft.text)
                .textFieldStyle(.plain)
                .padding(12).toolSurface()
                .focused($editing)
                .onChange(of: draft.text) { _, text in
                    if text.count > 48 { draft.text = String(text.prefix(48)) }
                }
                .onSubmit { save() }
            HStack {
                Text("\(draft.text.count)/48").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("保存", "Save")) { save() }
                    .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 390)
        .onAppear { editing = true }
    }

    private func save() {
        ClipHistory.shared.setLabel(draft.text, for: draft.id)
        dismiss()
    }
}

struct ClipIgnoredApps: View {
    private let history = ClipHistory.shared
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.tr("忽略应用", "Ignore apps"), managerSymbol: "lock.shield")
                .font(.title2.bold())
            Text(L10n.tr("忽略名单保存在本机，只影响新复制的内容。系统未标明来源时，按检测到的前台应用判断，快速切换应用可能影响准确性。复制敏感信息前请暂停记录。",
                         "This device stores your exclusions for future copies only. Untagged copies are attributed to the foreground app, which can be inaccurate when switching apps. Pause before copying sensitive data."))
                .foregroundStyle(.secondary).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(history.ignoredApps) { app in
                        HStack(spacing: 12) {
                            ManagerSymbol("eye.slash").foregroundStyle(.indigo)
                                .frame(width: 32, height: 32)
                                .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(app.name).fontWeight(.medium).lineLimit(1)
                                Text(app.id).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button(L10n.tr("移除", "Remove")) { history.setIgnored(false, id: app.id) }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                                .accessibilityLabel(L10n.tr("移除", "Remove"))
                                .accessibilityValue(app.name)
                        }
                        .padding(.vertical, 10)
                        if app.id != history.ignoredApps.last?.id { Divider() }
                    }
                }.padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if history.ignoredApps.isEmpty {
                    Text(L10n.tr("未添加应用，仍会自动过滤常见密码管理器。", "No apps added. Known password managers remain excluded."))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                }
            }
            .toolSurface()
            if let error {
                Label(error, managerSymbol: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            HStack {
                Button(action: chooseApps) {
                    Label(L10n.tr("添加应用…", "Add apps…"), managerSymbol: "plus")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 465, height: 390)
        .onExitCommand { dismiss() }
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = L10n.tr("添加", "Add")
        guard panel.runModal() == .OK else { return }
        error = nil
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty else {
                error = L10n.tr("部分应用没有可用的标识符，已跳过。", "Skipped apps without a bundle identifier.")
                continue
            }
            history.setIgnored(true, id: id)
        }
    }
}

/// Route keys only within the active history panel. App-level ⌘1…9 belongs
/// to the main sidebar, and the search field may have an active input method.
struct ClipPanelKeys: NSViewRepresentable {
    enum Command {
        case move(Int), choose(Int?, ClipOperation), pin, remove, preview, escape
    }
    let perform: (Command) -> Void

    final class Receiver: NSView {
        var perform: ((Command) -> Void)?
        private var token: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let panel = window as? NSPanel, panel.isKeyWindow,
                      event.window === panel || (event.window == nil && NSApp.keyWindow === panel),
                      (panel.firstResponder as? NSTextView)?.hasMarkedText() != true,
                      let perform else { return event }
                let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
                let command: Command
                switch (Int(event.keyCode), modifiers) {
                case (kVK_UpArrow, []): command = .move(-1)
                case (kVK_DownArrow, []): command = .move(1)
                case (kVK_Escape, []): command = .escape
                case (kVK_ANSI_Y, .command): command = .preview
                case (kVK_ANSI_P, .option): command = .pin
                case (kVK_Delete, .option):
                    // Option-Delete edits the search query before it can remove a history entry.
                    if let editor = panel.firstResponder as? NSTextView, editor.isEditable, !editor.string.isEmpty {
                        return event
                    }
                    command = .remove
                default:
                    let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                     kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
                    let digit = digitKeys.firstIndex(of: Int(event.keyCode))
                    let enter = event.specialKey == .carriageReturn || event.specialKey == .enter
                    guard enter || digit != nil else { return event }
                    switch modifiers {
                    case [] where enter: command = .choose(nil, .useDefault)
                    case .command: command = .choose(digit, enter ? .copy : .useDefault)
                    case .option: command = .choose(digit, .paste)
                    case [.option, .shift]: command = .choose(digit, .plain)
                    default: return event
                    }
                }
                if case .move = command { perform(command) }
                else if !event.isARepeat { perform(command) }
                return nil
            }
        }

        func stop() {
            if let token { NSEvent.removeMonitor(token) }
            token = nil
        }
    }

    func makeNSView(context: Context) -> Receiver { Receiver() }
    func updateNSView(_ nsView: Receiver, context: Context) { nsView.perform = perform }
    static func dismantleNSView(_ nsView: Receiver, coordinator: ()) {
        nsView.stop()
        nsView.perform = nil
    }
}

struct ClipPasteSettings: View {
    @Environment(\.dismiss) private var dismiss
    private let history = ClipHistory.shared
    @State private var access = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(L10n.tr("粘贴设置", "Paste settings"), managerSymbol: "doc.on.clipboard")
                .font(.title2.bold())
            VStack(alignment: .leading, spacing: 10) {
                Toggle(L10n.tr("在快捷面板选中后直接粘贴", "Paste on selection in the quick panel"),
                       isOn: Binding(get: { history.pasteOnSelect }, set: history.setPasteOnSelect))
                Text(L10n.tr("在目标应用内用全局快捷键调出面板，点选、回车或 ⌘1–9 即可粘贴。未开启时只复制，按 ⌥↩ 可单次粘贴。",
                             "Open the panel from another app with the global shortcut. Click, Return or ⌘1–9 pastes when enabled. Otherwise use ⌥↩ to paste once."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                Toggle(L10n.tr("保留新复制文本的 RTF 格式", "Keep RTF formatting for new text"),
                       isOn: Binding(get: { history.keepFormatting }, set: history.setKeepFormatting))
                Text(L10n.tr("仅在内存中保留，可能含链接等附加信息。关闭即清除已记录的格式。按 ⌥⇧↩ 可粘贴纯文本或文件路径。",
                             "Kept in memory and may include links or metadata. Turn off to discard saved formatting. Use ⌥⇧↩ to paste plain text or file paths."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.switch).padding(15).toolSurface()
            HStack(spacing: 12) {
                ManagerSymbol(access ? "checkmark.shield.fill" : "hand.raised.fill")
                    .font(.title2).foregroundStyle(access ? Color.green : .indigo)
                let pane = MenuShelf.permissionName
                Text(access
                     ? L10n.format("已允许发送粘贴快捷键。若某个应用无法粘贴，请在“\(pane)”中检查授权。",
                               "Paste shortcuts are allowed. If an app cannot receive them, check its permissions in \(pane).")
                     : L10n.format("请在“\(pane)”中允许 Mac Manager 控制目标应用。未授权时仅复制。",
                               "Allow Mac Manager to control the target app under \(pane). Without access, items are only copied."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(L10n.tr("系统设置", "Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
            }
            HStack {
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 460)
        .onAppear { access = CGPreflightPostEventAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = CGPreflightPostEventAccess()
        }
        .onExitCommand { dismiss() }
    }
}
