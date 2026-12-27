import AppKit
import ImageIO
import MacCleanKit
import Observation

struct ClipEntry: Identifiable {
    enum Kind: CaseIterable {
        case text, image, files

        var title: String {
            switch self {
            case .text: L10n.tr("文本", "Text")
            case .image: L10n.tr("图片", "Images")
            case .files: L10n.tr("文件", "Files")
            }
        }

        var icon: String {
            switch self {
            case .text: "text.alignleft"
            case .image: "photo"
            case .files: "folder"
            }
        }
    }

    enum Payload {
        case text(String)
        case image(Data, NSPasteboard.PasteboardType, CGImage)
        case files([URL])

        var kind: Kind {
            switch self {
            case .text: .text
            case .image: .image
            case .files: .files
            }
        }

        var size: Int {
            switch self {
            case .text(let value): value.utf8.count
            case .image(let bytes, _, let thumbnail): bytes.count + thumbnail.bytesPerRow * thumbnail.height
            case .files(let files): files.reduce(0) { $0 + $1.absoluteString.utf8.count }
            }
        }

        func matches(_ other: Self) -> Bool {
            switch (self, other) {
            case (.text(let a), .text(let b)): a.utf8.elementsEqual(b.utf8)
            case (.image(let a, _, _), .image(let b, _, _)): a == b
            case (.files(let a), .files(let b)): a == b
            default: false
            }
        }
    }

    let id = UUID()
    let payload: Payload
    var date = Date()
    var pinned = false

    var title: String {
        switch payload {
        case .text(let value):
            return String(value.prefix(120)).components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }.joined(separator: " ")
        case .image(let data, _, _):
            return L10n.tr("图片", "Image") + " · " + ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        case .files(let paths):
            let name = paths.first?.lastPathComponent ?? ""
            return paths.count == 1 ? name : L10n.tr("\(name) 等 \(paths.count) 项", "\(name) and \(paths.count - 1) more")
        }
    }

    func contains(_ term: String) -> Bool {
        guard !term.isEmpty else { return true }
        switch payload {
        case .text(let value): return value.localizedCaseInsensitiveContains(term)
        case .image: return title.localizedCaseInsensitiveContains(term)
        case .files(let files): return files.contains { $0.path.localizedCaseInsensitiveContains(term) }
        }
    }
}

/// Nothing on the pasteboard is inspected on launch, on enabling or on
/// resume. Only the change counter is sampled until the next copy.
@MainActor @Observable
final class ClipHistory {
    static let shared = ClipHistory()
    static let limits = [20, 50, 100, 200]
    private static let enabledKey = "clips.history.enabled"
    private static let limitKey = "clips.history.limit"
    private static let memoryLimit = 48 * 1024 * 1024

    private(set) var entries: [ClipEntry] = []
    private(set) var enabled: Bool
    private(set) var limit: Int
    private(set) var warning: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let board: () -> NSPasteboard
    @ObservationIgnored private let frontApp: () -> String?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var observedCount = 0

    init(defaults: UserDefaults = .standard, board: @escaping () -> NSPasteboard = { .general },
         frontApp: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }) {
        self.defaults = defaults
        self.board = board
        self.frontApp = frontApp
        let stored = defaults.integer(forKey: Self.limitKey)
        limit = Self.limits.contains(stored) ? stored : 50
        enabled = defaults.bool(forKey: Self.enabledKey)
    }

    func start() {
        guard enabled, monitor == nil else { return }
        observedCount = board().changeCount
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(450), tolerance: .milliseconds(50)) }
                catch { break }
                guard let self else { break }
                await self.readChange()
            }
        }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: Self.enabledKey)
        warning = nil
        monitor?.cancel()
        monitor = nil
        start()
    }

    var pinnedCount: Int { entries.lazy.filter(\.pinned).count }

    func setLimit(_ value: Int) {
        guard Self.limits.contains(value), pinnedCount <= value else { return }
        limit = value
        defaults.set(value, forKey: Self.limitKey)
        trim()
    }

    func togglePin(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].pinned.toggle()
    }

    func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    func clear(keepingPinned: Bool) {
        entries.removeAll { !keepingPinned || !$0.pinned }
        if enabled {
            // Cancel a pending thumbnail so it cannot repopulate a cleared history.
            monitor?.cancel()
            monitor = nil
            start()
        }
        warning = nil
    }

    func copy(_ entry: ClipEntry) -> Bool {
        guard entries.contains(where: { $0.id == entry.id }) else { return false }
        let target = board()
        target.prepareForNewContents(with: [.currentHostOnly])
        let written: Bool
        switch entry.payload {
        case .text(let text): written = target.setString(text, forType: .string)
        case .image(let bytes, let type, _): written = target.setData(bytes, forType: type)
        case .files(let paths): written = target.writeObjects(paths as [NSURL])
        }
        observedCount = target.changeCount
        if written { insert(entry.payload) }
        return written
    }

    private func trim() {
        var bytes = entries.reduce(0) { $0 + $1.payload.size }
        while entries.count > limit || bytes > Self.memoryLimit {
            guard let index = entries.lastIndex(where: { !$0.pinned }) else { break }
            bytes -= entries.remove(at: index).payload.size
        }
    }

    private func insert(_ payload: ClipEntry.Payload) {
        var entry = ClipEntry(payload: payload)
        if let index = entries.firstIndex(where: { $0.payload.matches(payload) }) {
            entry = entries.remove(at: index)
            entry.date = Date()
        }
        entries.insert(entry, at: 0)
        trim()
        if !entries.contains(where: { $0.id == entry.id }) {
            warning = L10n.tr("置顶记录已占满可用空间，请取消部分置顶。", "Pinned items fill the available space. Unpin some items.")
        }
    }

    private func readChange() async {
        guard enabled else { return }
        let source = board()
        let count = source.changeCount
        guard count != observedCount else { return }
        observedCount = count
        warning = nil
        guard !ClipPrivacy.excludedApp(frontApp()) else { return }
        if #available(macOS 15.4, *), source.accessBehavior == .alwaysDeny {
            warning = L10n.tr("系统已拒绝剪贴板访问，请在系统设置中允许从其他 App 粘贴。", "Clipboard access denied. Allow pasting from other apps in System Settings.")
            return
        }
        guard let items = source.pasteboardItems, !items.isEmpty, items.count <= 256,
              !items.contains(where: ClipPrivacy.excludedItem) else { return }
        let payload: ClipEntry.Payload
        if items.contains(where: { $0.types.contains(.fileURL) }) {
            let paths = items.compactMap { item -> URL? in
                guard let raw = item.string(forType: .fileURL), let file = URL(string: raw),
                      file.isFileURL, file.host == nil || file.host == "" || file.host == "localhost" else { return nil }
                return file
            }
            guard paths.count == items.count else { return }
            payload = .files(paths)
        } else if let first = items.first, let type = first.availableType(from: [.png, .tiff]) {
            guard let bytes = first.data(forType: type), bytes.count <= 16 * 1024 * 1024 else {
                warning = L10n.tr("图片超过 16 MB 或无法读取，已跳过。", "Skipped an unreadable image or one over 16 MB.")
                return
            }
            // Keep original bytes for copying. Decode only a small preview off the UI thread.
            let preview = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let image = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(image, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 640
                ] as CFDictionary)
            }.value
            guard let preview else { return }
            payload = .image(bytes, type, preview)
        } else {
            let strings = items.compactMap { $0.string(forType: .string) }
            guard strings.count == items.count else { return }
            let text = strings.joined(separator: "\n")
            guard text.utf8.count <= 1_048_576 else {
                warning = L10n.tr("文本超过 1 MB，已跳过。", "Text over 1 MB was skipped.")
                return
            }
            let allowed = await Task.detached(priority: .utility) {
                strings.allSatisfy(ClipPrivacy.acceptsText)
            }.value
            guard allowed else { return }
            payload = .text(text)
        }
        guard enabled, !Task.isCancelled, source.changeCount == count else { return }
        insert(payload)
    }
}

private enum ClipPrivacy {
    private static let excludedTypes: Set<String> = [
        "org.nspasteboard.concealedtype", "org.nspasteboard.transienttype", "org.nspasteboard.autogeneratedtype",
        "com.agilebits.onepassword", "com.typeit4me.clipping", "de.petermaurer.transientpasteboardtype",
        "com.apple.is-remote-clipboard", "com.apple.passwordmanager", "com.apple.pasteboard.promised-file-url"
    ]

    static func excludedApp(_ name: String?) -> Bool {
        guard let id = name?.lowercased() else { return false }
        return ["1password", "onepassword", "agilebits", "bitwarden", "dashlane", "keepass", "lastpass",
                "enpass", "protonpass", "com.apple.passwords", "com.apple.keychainaccess"].contains { id.contains($0) }
    }

    @MainActor static func excludedItem(_ item: NSPasteboardItem) -> Bool {
        if item.types.contains(where: { excludedTypes.contains($0.rawValue.lowercased()) }) { return true }
        let type = NSPasteboard.PasteboardType("org.nspasteboard.source")
        return item.types.contains(type) && excludedApp(item.string(forType: type))
    }

    // Heuristics supplement pasteboard privacy tags. Untagged text cannot
    // always be identified, so collection remains optional and memory-only.
    private static let sensitive = try? NSRegularExpression(
        pattern: #"(?i)(?:^\d{4,8}$|^(?:\d[ -]?){13,19}$|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|(?:password|passphrase|passwd|api[_-]?key|access[_-]?token|auth(?:orization)?|secret|token|otp)\s*["']?\s*[:=]|bearer\s+\S+|验证码|动态口令|密[码钥]\s*[:：=]|(?:sk-|gh[pousr]_|github_pat_|xox[baprs]-)[a-z0-9_-]{12,}|eyJ[a-z0-9_-]{6,}\.[a-z0-9_-]+\.[a-z0-9_-]+)"#
    )

    static func acceptsText(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let sensitive else { return false }
        return sensitive.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    }
}
