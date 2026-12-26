import Foundation
import MacCleanKit

extension AppDiscovery {
    /// This list also includes protected software and stays separate from
    /// uninstall targets. Determining versions never requires measuring sizes.
    func updateInventory(extra: [URL] = []) -> [AppInfo] {
        let roots = [URL(filePath: "/Applications"), MCConstants.home.appending(path: "Applications"),
                     URL(filePath: "/System/Applications"), URL(filePath: "/System/Library/CoreServices/Applications")]
        var seen = Set<String>()
        var list: [AppInfo] = []
        for candidate in roots.flatMap({ Self.appBundles(in: $0) }) + extra {
            let url = candidate.resolvingSymlinksInPath()
            guard url.pathExtension.lowercased() == "app", seen.insert(url.path).inserted,
                  let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { continue }
            let id = info["CFBundleIdentifier"] as? String ?? ""
            let label = info["CFBundleName"] as? String ?? url.lastPathComponent
            let name = label.hasSuffix(".app") ? String(label.dropLast(4)) : label
            let version = marketingVersion(at: url, id: id) ?? info["CFBundleShortVersionString"] as? String
            list.append(AppInfo(bundleIdentifier: id, name: name, path: url,
                                version: version,
                                isAppleApp: id.hasPrefix("com.apple.")))
        }
        return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // Feishu's Info.plist reports the browser engine build. Only compare its
    // product version, which is shipped in the framework's release manifest.
    private func marketingVersion(at app: URL, id: String) -> String? {
        guard id == "com.electron.lark" else { return nil }
        let manifest = app.appending(path: "Contents/Frameworks/Lark Framework.framework/Versions/Current/Resources/manifest.json")
        guard manifest.resolvingSymlinksInPath().path.hasPrefix(app.path + "/"),
              let data = try? Data(contentsOf: manifest),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              info["appIdName"] as? String == "Feishu",
              info["isOfficialRelease"] as? Bool == true else { return nil }
        return info["appVersion"] as? String
    }
}

/// Do not compare build numbers with marketing versions, or interpret a beta
/// as a newer stable release. Unsupported version formats remain manual.
enum ApplicationVersion {
    static func compare(_ remote: String, installed: String, build: String?) -> ComparisonResult? {
        let pattern = #"^[0-9]+(\.[0-9]+)*(-(?:alpha|beta|rc|preview)\.?[0-9]+)?$"#
        guard [remote, installed].allSatisfy({
            $0.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }) else { return nil }
        let new = remote.components(separatedBy: "-")
        let old = installed.components(separatedBy: "-")
        let lhs = new[0].components(separatedBy: ".")
        let rhs = old[0].components(separatedBy: ".")
        guard (lhs.count == 1) == (rhs.count == 1) else { return nil }
        // Some Electron apps publish a browser-engine version in Info.plist.
        if lhs.count != rhs.count && lhs.first != rhs.first && max(lhs.count, rhs.count) > 3 { return nil }
        if new.count == 2 && old.count == 1 { return nil }
        for (l, r) in zip(lhs, rhs) {
            guard let l = Int(l), let r = Int(r) else { return nil }
            if l != r { return l > r ? .orderedDescending : .orderedAscending }
        }
        if lhs.count > rhs.count && lhs.count <= 3 {
            if lhs.dropFirst(rhs.count).contains(where: { Int($0) != 0 }) { return .orderedDescending }
        } else if lhs.count > rhs.count {
            let suffix = lhs.dropFirst(rhs.count)
            guard suffix.allSatisfy({ $0 == "0" }) || suffix.joined(separator: ".") == build else { return nil }
        }
        if rhs.count > lhs.count && !rhs.dropFirst(lhs.count).allSatisfy({ $0 == "0" }) { return nil }
        if new.count != old.count { return .orderedDescending }
        if old.count == 1 { return .orderedSame }
        return new[1].compare(old[1], options: [.caseInsensitive, .numeric])
    }
}
