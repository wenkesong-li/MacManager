import CryptoKit
import Foundation
import LidBridge
import MacCleanKit

/// Local certificate builds cannot use a notarized SMAppService daemon. Only
/// installation, replacement and removal run with administrator approval.
enum LidHelperInstaller {
    static let app = "/Applications/Mac Manager.app"
    static let source = app + "/Contents/Helpers/MacManagerLid"
    static let binary = "/Library/PrivilegedHelperTools/" + LidBridge.service
    static let plist = "/Library/LaunchDaemons/" + LidBridge.service + ".plist"

    static var installed: Bool {
        FileManager.default.fileExists(atPath: binary) || FileManager.default.fileExists(atPath: plist)
    }

    private static func job() throws -> String {
        let specification: [String: Any] = [
            "Label": LidBridge.service, "ProgramArguments": [binary],
            "MachServices": [LidBridge.service: true],
            "AssociatedBundleIdentifiers": [LidBridge.appID],
            "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: specification, format: .xml, options: 0)
        return String(decoding: data, as: UTF8.self)
    }

    // All paths are fixed. Stage a fresh file in a root-only directory, then
    // check both its bytes and its signing identity before launchd sees it.
    static func command(remove: Bool) throws -> String {
        guard Bundle.main.bundleURL.path == app, let rule = LidBridge.requirement(forHelper: true)
        else { throw CocoaError(.fileReadNoPermission) }
        var script = #"""
        set -eu
        umask 077
        label=\#(MaintenanceShell.quote(LidBridge.service))
        binary=\#(MaintenanceShell.quote(binary))
        plist=\#(MaintenanceShell.quote(plist))
        marker="/private/var/db/$label.active"
        for dir in /Library/PrivilegedHelperTools /Library/LaunchDaemons; do
            [ ! -L "$dir" ] && [ -d "$dir" ] || exit 30
            case "$(/usr/bin/stat -f '%u:%Lp' "$dir")" in
                0:755|0:750|0:700) ;;
                *) exit 31 ;;
            esac
        done
        for file in "$binary" "$plist"; do
            [ ! -L "$file" ] || exit 32
            if [ -e "$file" ]; then
                [ -f "$file" ] && [ "$(/usr/bin/stat -f '%u' "$file")" = 0 ] || exit 33
            fi
        done
        # A crash may leave an orphan marker. Only a replacement for an
        # unloaded job may inherit it, so the new daemon can restore sleep.
        unload() {
            if /bin/launchctl print "system/$label" >/dev/null 2>&1; then
                [ ! -e "$marker" ] || exit 34
                /bin/launchctl bootout "system/$label" || exit 35
                [ ! -e "$marker" ] || exit 34
            fi
        }
        """# + "\n"

        if remove {
            script += #"""
            [ ! -e "$marker" ] || exit 34
            unload
            /bin/rm -f "$plist" "$binary"
            """#
        } else {
            let data = try Data(contentsOf: URL(fileURLWithPath: source))
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            script += #"""
            source=\#(MaintenanceShell.quote(source))
            [ -f "$source" ] && [ ! -L "$source" ] || exit 36
            stage=$(/usr/bin/mktemp -d "/Library/PrivilegedHelperTools/.$label.XXXXXX")
            cleanup() {
                /bin/rm -f "$stage/tool" "$stage/job"
                /bin/rmdir "$stage"
            }
            trap cleanup EXIT
            (ulimit -f 16384; /bin/cat "$source" > "$stage/tool")
            [ "$(/usr/bin/shasum -a 256 "$stage/tool" | /usr/bin/awk '{print $1}')" = "\#(digest)" ] || exit 37
            /usr/bin/codesign --verify --strict -R=\#(MaintenanceShell.quote(rule)) "$stage/tool"
            /usr/bin/printf '%s' \#(MaintenanceShell.quote(try job())) > "$stage/job"
            /usr/bin/plutil -lint "$stage/job" >/dev/null
            /usr/sbin/chown root:wheel "$stage/tool" "$stage/job"
            /bin/chmod 755 "$stage/tool"
            /bin/chmod 644 "$stage/job"
            unload
            /bin/mv -f "$stage/tool" "$binary"
            /bin/mv -f "$stage/job" "$plist"
            /bin/launchctl bootstrap system "$plist"
            """#
        }
        return MaintenanceShell.commandLine("/usr/bin/env", [
            "-i", "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL=C",
            "/bin/bash", "--noprofile", "--norc", "-p", "-c", script
        ])
    }
}
