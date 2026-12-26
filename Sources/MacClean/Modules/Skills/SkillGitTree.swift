import Foundation
import MacCleanKit

/// Public repository metadata when the REST API is rate-limited. The bare
/// clone has no working tree. Files still pass through SkillCheckout.
enum SkillGitTree {
    static func load(_ source: SkillSource) async throws -> SkillCheckout.Tree {
        try SkillCheckout.validate(source)
        let unavailable = SkillFailure(L10n.tr(
            "GitHub API 限流，系统 Git 暂时无法读取公开仓库，请稍后重试。",
            "GitHub API limit reached and system Git could not read this public repository. Try again later."))
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: "/usr/bin/git"),
              fm.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git") ||
              fm.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
        else { throw unavailable }

        let temp = try SkillCheckout()
        let url = "https://github.com/" + source.repository + ".git"
        var clone = ["clone", "--bare", "--quiet", "--filter=blob:none", "--depth=1",
                     "--single-branch", "--no-tags", "--template="]
        if let ref = source.ref, ref != "HEAD" { clone += ["--branch", ref] }
        clone += ["--", url, "metadata"]
        _ = try await run(clone, in: temp.root, error: unavailable)
        let revision = try await run(["-C", "metadata", "rev-parse", "HEAD"], in: temp.root, error: unavailable)
        let sha = revision.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = try await run(["-C", "metadata", "ls-tree", "-rz", "HEAD"], in: temp.root, error: unavailable)
        let entries = try files.split(separator: "\0").map { row -> SkillCheckout.Tree.Entry in
            let record = row.split(separator: "\t", maxSplits: 1)
            let fields = record.first?.split(separator: " ") ?? []
            guard record.count == 2, fields.count == 3 else { throw unavailable }
            return .init(path: String(record[1]), mode: String(fields[0]), sha: String(fields[2]), size: nil)
        }
        return .init(sha: sha, truncated: false, tree: entries)
    }

    private static func run(_ args: [String], in folder: URL, error: SkillFailure) async throws -> String {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.currentDirectoryURL = folder
        process.environment = [
            "HOME": folder.path, "PATH": "/usr/bin:/bin", "GIT_ALLOW_PROTOCOL": "https",
            "GIT_TERMINAL_PROMPT": "0", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"
        ]
        process.arguments = [
            "-c", "credential.helper=", "-c", "core.hooksPath=/dev/null", "-c", "http.followRedirects=false",
            "-c", "protocol.version=2", "-c", "http.version=HTTP/1.1",
            "-c", "http.lowSpeedLimit=50", "-c", "http.lowSpeedTime=15"
        ] + args
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = folder.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: output.path, contents: nil) else { throw error }
        let writer = try FileHandle(forWritingTo: output)
        defer { try? writer.close() }
        process.standardOutput = writer
        return try await withTaskCancellationHandler {
            let timeout = Task {
                try await Task.sleep(for: .seconds(45))
                if process.isRunning { process.terminate() }
            }
            defer { timeout.cancel() }
            let status: Int32 = try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { task in continuation.resume(returning: task.terminationStatus) }
                do {
                    try process.run()
                    if Task.isCancelled && process.isRunning { process.terminate() }
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
            try Task.checkCancellation()
            guard status == 0, let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= 32 * 1024 * 1024 else { throw error }
            return try String(contentsOf: output, encoding: .utf8)
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
