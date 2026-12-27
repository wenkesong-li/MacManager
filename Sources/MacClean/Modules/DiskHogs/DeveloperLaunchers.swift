import AppKit
import Carbon.HIToolbox
import MacCleanKit
import Observation
import Security

/// Launch only application bundles. No shell, command arguments or custom URL
/// handlers are accepted. Login choices belong to Mac Manager, not System Events.
@MainActor
@Observable
final class DeveloperLaunchers: NSObject {
    static let shared = DeveloperLaunchers()

    struct App: Identifiable, Sendable {
        let url: URL
        let bundleID: String
        let version: String?
        let available: Bool
        let manual: Bool
        var atLogin: Bool
        var running = false
        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    private struct Record: Codable, Equatable, Sendable {
        let bundleID: String
        let manual: Bool
        var signer: String?
    }

    private static let key = "developerAppLaunchers.v1"
    private(set) var apps: [App] = []
    private(set) var scanning = false
    private(set) var busy = Set<String>()
    var message: String?
    @ObservationIgnored private var records: [String: Record] = [:]
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var handledLaunch = false

    private override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: Record].self, from: data) {
            records = saved
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(runningAppsChanged(_:)), name: name, object: nil)
        }
    }

    @objc private nonisolated func runningAppsChanged(_ notification: Notification) {
        Task { @MainActor in updateRunning() }
    }

    private func updateRunning() {
        let paths = Set(NSWorkspace.shared.runningApplications.compactMap {
            $0.isTerminated ? nil : $0.bundleURL?.standardizedFileURL.path
        })
        for index in apps.indices {
            let running = paths.contains(apps[index].id)
            if apps[index].running != running { apps[index].running = running }
        }
    }

    func refresh() {
        revision &+= 1
        let ticket = revision
        let saved = records
        scanning = true
        Task {
            let rows = await Task.detached(priority: .utility) { Self.discover(saved) }.value
            guard ticket == revision else { return }
            apps = rows
            updateRunning()
            scanning = false
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(records), forKey: Self.key)
        refresh()
    }

    func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            let valid = await Task.detached(priority: .userInitiated) {
                urls.compactMap { Self.application($0) }
            }.value
            var added = 0
            for app in valid where records[app.id] == nil && !apps.contains(where: { $0.id == app.id }) {
                records[app.id] = Record(bundleID: app.bundleID, manual: true)
                added += 1
            }
            if added > 0 { save() }
            if valid.count != urls.count {
                message = L10n.tr("已跳过无效的应用或符号链接。请直接选择应用程序。", "Skipped invalid apps or links. Select the actual applications.")
            } else if added == 0 {
                message = L10n.tr("所选应用已在列表中。", "The selected applications are already listed.")
            } else { message = nil }
        }
    }

    func remove(_ app: App) {
        guard records[app.id]?.manual == true, !busy.contains(app.id) else { return }
        records.removeValue(forKey: app.id)
        save()
    }

    func setAutoStart(_ enabled: Bool, for app: App) {
        guard !busy.contains(app.id), let row = apps.first(where: { $0.id == app.id && $0.bundleID == app.bundleID }) else { return }
        message = nil
        if !enabled {
            if records[row.id]?.manual == true { records[row.id]?.signer = nil }
            else { records.removeValue(forKey: row.id) }
            save()
            return
        }
        guard row.available, row.atLogin == false else { return }
        guard LaunchAtLoginManager.shared.refreshStatus() else {
            message = L10n.tr("请先在设置中开启 Mac Manager 的「登录时启动」。", "First turn on Mac Manager’s launch at login in Settings.")
            return
        }
        busy.insert(row.id)
        Task {
            defer { busy.remove(row.id) }
            guard let signer = await Task.detached(priority: .userInitiated, operation: {
                Self.checkedSigner(row.url, bundleID: row.bundleID)
            }).value else {
                message = row.name + L10n.tr(" 无法验证应用签名，未开启自启动。", " could not be verified. Login launch was not enabled.")
                return
            }
            guard !records.contains(where: { $0.key != row.id && $0.value.bundleID == row.bundleID && $0.value.signer != nil }) else {
                message = L10n.tr("此应用的另一个版本已开启自启动，请先将其关闭。", "Turn off login launch for the other copy of this app first.")
                return
            }
            records[row.id] = Record(bundleID: row.bundleID, manual: row.manual, signer: signer)
            save()
        }
    }

    func open(_ app: App) {
        guard let row = apps.first(where: { $0.id == app.id && $0.bundleID == app.bundleID }),
              row.available, !busy.contains(row.id) else { return }
        busy.insert(row.id)
        message = nil
        Task {
            defer { busy.remove(row.id) }
            let current = await Task.detached(priority: .userInitiated) { Self.application(row.url) }.value
            guard current?.bundleID == row.bundleID else {
                message = row.name + L10n.tr(" 已移动或发生变化，请重新确认。", " has moved or changed. Check the app again.")
                refresh()
                return
            }
            await launch(row.url, background: false)
        }
    }

    /// Called once, synchronously in applicationDidFinishLaunching. A normal
    /// reopen, Sparkle relaunch or a URL deep link must not start other apps.
    func startAtLogin() {
        guard !handledLaunch else { return }
        handledLaunch = true
        let login = AEKeyword(keyAELaunchedAsLogInItem)
        guard Bundle.main.bundleIdentifier == MCConstants.bundleIdentifier,
              let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEOpenApplication),
              event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == login
                || event.paramDescriptor(forKeyword: login) != nil,
              LaunchAtLoginManager.shared.refreshStatus() else { return }
        Task { await LocalDeveloperServices.shared.startAtLogin() }
        let saved = records.filter { $0.value.signer != nil }
        guard !saved.isEmpty else { return }
        Task {
            // Serial verification limits disk pressure when several IDEs start.
            for (path, record) in saved.sorted(by: { $0.key < $1.key }) {
                guard records[path] == record, !busy.contains(path),
                      NSRunningApplication.runningApplications(withBundleIdentifier: record.bundleID).isEmpty else { continue }
                let url = URL(filePath: path)
                let signer = await Task.detached(priority: .utility) {
                    Self.checkedSigner(url, bundleID: record.bundleID)
                }.value
                guard records[path] == record, !busy.contains(path) else { continue }
                guard let signer, signer == record.signer else {
                    message = url.lastPathComponent + L10n.tr(" 已跳过自启动，请核对路径和签名。", " was skipped at login. Check its location and signature.")
                    continue
                }
                guard NSRunningApplication.runningApplications(withBundleIdentifier: record.bundleID).isEmpty else { continue }
                busy.insert(path)
                await launch(url, background: true)
                busy.remove(path)
            }
        }
    }

    private func launch(_ url: URL, background: Bool) async {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = !background
        options.promptsUserIfNeeded = !background
        options.allowsRunningApplicationSubstitution = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: options)
            updateRunning()
        } catch {
            message = url.lastPathComponent + " · " + error.localizedDescription
        }
    }

    private nonisolated static func discover(_ saved: [String: Record]) -> [App] {
        var found: [String: App] = [:]
        let roots = [URL(filePath: "/Applications"), MCConstants.home.appending(path: "Applications"),
                     URL(filePath: "/System/Applications")]
        func collect(_ folder: URL, depth: Int) {
            var info = stat()
            guard fstatat(AT_FDCWD, folder.path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
                  info.st_mode & S_IFMT == S_IFDIR,
                  let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [],
                                                                          options: .skipsHiddenFiles) else { return }
            for url in urls {
                if depth == 0, url.pathExtension.isEmpty {
                    collect(url, depth: 1)
                } else if url.pathExtension.lowercased() == "app",
                          saved[url.path] == nil,
                          DeveloperInventory.isDeveloperApp(url) || url.path == "/System/Applications/Utilities/Terminal.app",
                          let app = application(url) {
                    found[app.id] = app
                }
            }
        }
        for root in roots { collect(root, depth: 0) }
        for (path, record) in saved {
            let url = URL(filePath: path)
            guard path.hasPrefix("/"), url.pathExtension.lowercased() == "app" else { continue }
            let app = application(url)
            let available = app?.bundleID == record.bundleID
            found[path] = App(url: url, bundleID: record.bundleID, version: available ? app?.version : nil,
                              available: available, manual: record.manual, atLogin: record.signer != nil)
        }
        return found.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private nonisolated static func application(_ url: URL) -> App? {
        guard url.isFileURL, url.host?.isEmpty != false, url.query == nil, url.fragment == nil,
              url.path == url.standardizedFileURL.path, url.pathExtension.lowercased() == "app",
              !url.deletingLastPathComponent().pathComponents.contains(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        let infoURL = url.appending(path: "Contents/Info.plist")
        let fd = Darwin.open(infoURL.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, (1...2_097_152).contains(info.st_size),
              let data = try? file.read(upToCount: Int(info.st_size)),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundlePackageType"] as? String == "APPL",
              let id = plist["CFBundleIdentifier"] as? String, !id.isEmpty,
              id != MCConstants.bundleIdentifier, !id.hasPrefix(MCConstants.bundleIdentifier + "."),
              let binary = plist["CFBundleExecutable"] as? String, !binary.isEmpty,
              binary != ".", binary != "..", !binary.contains("/"), !binary.contains("\0") else { return nil }
        let executable = url.appending(path: "Contents/MacOS").appending(path: binary)
        guard fstatat(AT_FDCWD, executable.path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o111 != 0 else { return nil }
        let version = plist["CFBundleShortVersionString"] as? String ?? plist["CFBundleVersion"] as? String
        return App(url: url, bundleID: id, version: version, available: true, manual: false, atLogin: false)
    }

    /// Pin the signing team and bundle identifier across legitimate upgrades.
    /// Never trust a bundle ID, an ad-hoc signature, or a path by itself.
    private nonisolated static func checkedSigner(_ url: URL, bundleID: String) -> String? {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var raw: CFDictionary?
        var before = stat(), after = stat()
        guard application(url)?.bundleID == bundleID,
              fstatat(AT_FDCWD, url.path, &before, AT_SYMLINK_NOFOLLOW_ANY) == 0,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(MalwareModule.trustedCodeRequirement as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return nil }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate).union(.enforceRevocationChecks)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code, .init(rawValue: kSecCSSigningInformation), &raw) == errSecSuccess,
              let details = raw as? [String: Any], details[kSecCodeInfoIdentifier as String] as? String == bundleID,
              fstatat(AT_FDCWD, url.path, &after, AT_SYMLINK_NOFOLLOW_ANY) == 0,
              before.st_dev == after.st_dev, before.st_ino == after.st_ino else { return nil }
        if let team = details[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty { return team }
        return bundleID.hasPrefix("com.apple.") ? "apple" : nil
    }
}
