import AppKit
import Darwin
import Foundation
import MacCleanKit

/// A single, verified Homebrew installation. A catalog match alone is never
/// sufficient to allow an upgrade.
struct HomebrewUpgrade: Sendable, Identifiable, Equatable {
    private enum Kind: Sendable, Equatable {
        case cask(URL, String)
        case formula
    }

    private static let prefixes = ["/opt/homebrew", "/usr/local"]
    private let prefix: String
    private let kind: Kind
    let token: String
    private let packageVersion: String
    private let version: String
    private let identity: [Stamp]

    private var brew: String { prefix + "/bin/brew" }
    private var arguments: [String] {
        switch kind {
        case .cask:
            ["upgrade", "--cask", "--no-quit", "--skip-cask-deps", "--require-sha", "homebrew/cask/" + token]
        case .formula:
            ["upgrade", "--formula", "homebrew/core/" + token]
        }
    }
    var id: String { command }
    var command: String { ([brew] + arguments).joined(separator: " ") }

    static func cask(_ token: String, app: AppInfo) -> Self? {
        let id = app.bundleIdentifier
        guard !app.isAppleApp, !id.isEmpty,
              !id.lowercased().hasPrefix(MCConstants.bundleIdentifier.lowercased()),
              id != Bundle.main.bundleIdentifier, app.path.path != Bundle.main.bundleURL.path,
              app.path.pathExtension == "app",
              ["/Applications", MCConstants.home.appending(path: "Applications").path]
                .contains(app.path.deletingLastPathComponent().path) else { return nil }
        let matches = prefixes.compactMap { inspect($0, token, .cask(app.path, id)) }
        guard matches.count == 1, let match = matches.first, match.version == app.version else { return nil }
        return match
    }

    static func formula(at root: URL) -> Self? {
        guard root.isFileURL else { return nil }
        for prefix in prefixes {
            let opt = root.deletingLastPathComponent().path == prefix + "/opt"
            let rack = root.deletingLastPathComponent().path == prefix + "/Cellar"
            let token = opt || rack ? root.lastPathComponent : root.deletingLastPathComponent().lastPathComponent
            guard let item = inspect(prefix, token, .formula) else { continue }
            let active = prefix + "/Cellar/" + token + "/" + item.version
            if rack || (opt && root.resolvingSymlinksInPath().path == active) || root.path == active {
                return item
            }
        }
        return nil
    }

    private static func inspect(_ prefix: String, _ token: String, _ kind: Kind) -> Self? {
        guard token.utf8.count <= 128, !token.contains(".."),
              token.range(of: #"\A[a-z0-9][a-z0-9@+._-]*\z"#, options: .regularExpression) != nil,
              !["brew", "homebrew", "mac-manager", "macmanager", "macsai", "mac-sai"].contains(token)
        else { return nil }
        let brew = URL(filePath: prefix + "/bin/brew").resolvingSymlinksInPath()
        guard brew.path == prefix + "/bin/brew" || (prefix == "/usr/local" && brew.path == "/usr/local/Homebrew/bin/brew"),
              FileManager.default.isExecutableFile(atPath: brew.path), let executable = Stamp(brew) else { return nil }

        switch kind {
        case .formula:
            let rack = URL(filePath: prefix + "/Cellar/" + token)
            let opt = URL(filePath: prefix + "/opt/" + token)
            let root = opt.resolvingSymlinksInPath()
            let receipt = root.appending(path: "INSTALL_RECEIPT.json")
            let name = root.lastPathComponent
            guard root.deletingLastPathComponent().path == rack.path,
                  let folder = Stamp(root, directory: true), let record = Stamp(receipt),
                  let json = receiptJSON(receipt), let source = json["source"] as? [String: Any],
                  source["tap"] as? String == "homebrew/core",
                  source["spec"] as? String == "stable",
                  let versions = source["versions"] as? [String: Any], let stable = versions["stable"] as? String,
                  stable.first?.isNumber == true,
                  name == stable || (name.hasPrefix(stable + "_") && UInt(name.dropFirst(stable.count + 1)) != nil)
            else { return nil }
            return Self(prefix: prefix, kind: kind, token: token, packageVersion: name, version: name,
                        identity: [executable, folder, record])

        case .cask(let app, let id):
            let rack = URL(filePath: prefix + "/Caskroom/" + token)
            let receipt = rack.appending(path: ".metadata/INSTALL_RECEIPT.json")
            guard let record = Stamp(receipt), let json = receiptJSON(receipt),
                  let source = json["source"] as? [String: Any],
                  let artifacts = json["uninstall_artifacts"] as? [[String: Any]],
                  artifacts.allSatisfy({ $0.keys.allSatisfy { ["app", "zap", "binary"].contains($0) } }),
                  artifacts.compactMap({ $0["app"] as? [String] }) == [[app.lastPathComponent]],
                  json["uninstall_flight_blocks"] as? Bool == false,
                  source["tap"] as? String == "homebrew/cask", let package = source["version"] as? String,
                  package.first?.isNumber == true, !package.contains("/"), !package.contains("\0")
            else { return nil }
            let root = rack.appending(path: package)
            let plist = app.appending(path: "Contents/Info.plist")
            guard let folder = Stamp(root, directory: true), let bundle = Stamp(app, directory: true),
                  let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil),
                  entries.filter({ $0.pathExtension.lowercased() == "app" }).count == 1,
                  let link = entries.first(where: { $0.lastPathComponent == app.lastPathComponent }),
                  (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil,
                  link.resolvingSymlinksInPath().path == app.path,
                  let metadata = Stamp(plist), let data = try? Data(contentsOf: plist),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == id,
                  let version = info["CFBundleShortVersionString"] as? String, !version.isEmpty,
                  source["bundle_short_version"] as? String == version,
                  let build = source["bundle_version"] as? String,
                  info["CFBundleVersion"] as? String == build else { return nil }
            return Self(prefix: prefix, kind: kind, token: token, packageVersion: package, version: version,
                        identity: [executable, folder, record, bundle, metadata])
        }
    }

    private static func receiptJSON(_ receipt: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: receipt),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json
    }

    private struct Stamp: Sendable, Equatable {
        let volume: dev_t
        let inode: ino_t
        let seconds: Int
        let nanos: Int

        init?(_ url: URL, directory: Bool = false) {
            var info = stat()
            guard url.isFileURL, url.path == url.resolvingSymlinksInPath().path,
                  lstat(url.path, &info) == 0, info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
                  info.st_mode & S_IWOTH == 0, info.st_uid == 0 || info.st_uid == geteuid(),
                  directory || (info.st_size > 0 && info.st_size < 8_388_608) else { return nil }
            volume = info.st_dev
            inode = info.st_ino
            seconds = info.st_ctimespec.tv_sec
            nanos = info.st_ctimespec.tv_nsec
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    enum Outcome: Sendable { case updated(String), unchanged(String) }

    func run() async throws -> Outcome {
        guard geteuid() != 0, Self.inspect(prefix, token, kind) == self else {
            throw Failure(L10n.tr("Homebrew 安装信息已变化或无法验证，请刷新后重试。",
                          "The Homebrew installation changed or cannot be verified. Refresh and try again."))
        }
        if case .cask(let app, let id) = kind {
            let running = await MainActor.run {
                NSWorkspace.shared.runningApplications.contains {
                    $0.bundleIdentifier == id || $0.bundleURL?.path == app.path ||
                    $0.bundleURL?.path.hasPrefix(app.path + "/") == true
                }
            }
            guard !running else {
                throw Failure(L10n.format("请先退出 \(app.deletingPathExtension().lastPathComponent) 再更新。",
                              "Quit \(app.deletingPathExtension().lastPathComponent) before updating."))
            }
        }
        // env execs brew with a clean environment. No user shell, inherited
        // package options, interactive prompts, auto-cleanup or other upgrades.
        let environment = [
            "-i", "HOME=" + MCConstants.home.path, "USER=" + NSUserName(),
            "LANG=en_US.UTF-8", "PATH=/usr/bin:/bin:/usr/sbin:/sbin:" + prefix + "/bin",
            "NONINTERACTIVE=1", "GIT_TERMINAL_PROMPT=0", "SUDO_ASKPASS=/usr/bin/false",
            "HOMEBREW_NO_SUDO=1", "HOMEBREW_NO_AUTO_UPDATE=1", "HOMEBREW_NO_INSTALL_CLEANUP=1",
            "HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1", "HOMEBREW_NO_ANALYTICS=1",
            "HOMEBREW_NO_ASK=1", "HOMEBREW_NO_COLOR=1"
        ]
        try Task.checkCancellation()
        let result = await BoundedProcess.run("/usr/bin/env", environment + [brew] + arguments, timeout: .seconds(900))
        switch result {
        case .cancelled: throw CancellationError()
        case .timedOut:
            throw Failure(L10n.tr("更新超时，请刷新并核对已安装版本。", "Update timed out. Refresh to verify the installed version."))
        case .launchFailed:
            throw Failure(L10n.tr("无法启动 Homebrew。", "Could not launch Homebrew."))
        case .exited(let status, _, _) where status != 0:
            throw Failure(L10n.format("Homebrew 更新失败（退出码 \(status)），请在终端检查。",
                          "Homebrew failed (exit code \(status)). Check in Terminal."))
        case .exited: break
        }
        if let after = Self.inspect(prefix, token, kind),
           after.packageVersion == packageVersion, after.version == version {
            return .unchanged(version)
        }
        guard let after = Self.inspect(prefix, token, kind),
              after.packageVersion.compare(packageVersion, options: .numeric) == .orderedDescending,
              after.version.compare(version, options: .numeric) == .orderedDescending else {
            throw Failure(L10n.tr("未能确认已安装更高版本，请刷新并检查 Homebrew。",
                          "A newer installed version could not be verified. Refresh and check Homebrew."))
        }
        return .updated(after.version)
    }
}
