import Foundation
import Darwin

/// Keep startup maintenance and cleanup records in one process-wide queue.
/// Logging is best-effort and must never abort the cleanup itself.
public enum CleanLogManager {
    public static let retention: TimeInterval = 30 * 86_400

    private static let lock = NSLock()
    private static var file: URL { MCConstants.operationLogFile }

    public static func append(_ body: String, now: Date = Date()) {
        let timestamp = now.ISO8601Format()
        let record = Data("\(timestamp) \(body)\n".utf8)
        lock.withLock {
            do {
                try FileManager.default.createDirectory(
                    at: MCConstants.operationLogDir, withIntermediateDirectories: true
                )
                guard let handle = openLog(flags: O_WRONLY | O_APPEND | O_CREAT) else { return }
                defer { try? handle.close() }
                try handle.write(contentsOf: record)
            } catch {
                return
            }
        }
    }

    public static func readLogFile() -> String {
        lock.withLock { read() ?? "" }
    }

    public static func pruneOldEntries(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-retention)
        lock.withLock {
            guard let original = read(),
                  let updated = LogPruner.replacement(for: original, before: cutoff) else { return }

            // Only replace after a complete owner-only write in the same
            // directory. A failed write or failed rename leaves the log intact.
            let scratch = file.deletingLastPathComponent().appending(path: ".log-\(UUID().uuidString)")
            let descriptor = Darwin.open(scratch.path(percentEncoded: false),
                                         O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { return }
            let writer = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            do {
                try writer.write(contentsOf: Data(updated.utf8))
                try writer.close()
                _ = try FileManager.default.replaceItemAt(file, withItemAt: scratch)
            } catch {
                try? FileManager.default.removeItem(at: scratch)
            }
        }
    }

    private static func read() -> String? {
        guard let handle = openLog(flags: O_RDONLY) else { return nil }
        defer { try? handle.close() }
        guard let contents = try? handle.readToEnd() else { return nil }
        return String(data: contents, encoding: .utf8)
    }

    private static func openLog(flags: Int32) -> FileHandle? {
        let descriptor = Darwin.open(file.path(percentEncoded: false),
                                     flags | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == getuid(), metadata.st_nlink == 1 else {
            Darwin.close(descriptor)
            return nil
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
