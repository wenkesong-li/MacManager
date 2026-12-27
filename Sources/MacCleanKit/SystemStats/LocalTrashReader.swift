import Darwin
import Foundation
import Observation

/// Count Finder's top-level items first. Never construct the full cleanable
/// file list on Home, or rewalk the Trash at every system-stats tick.
package actor LocalTrashReader {
    package enum Summary: Sendable {
        case empty, unavailable
        case items(count: Int, bytes: UInt64?, partial: Bool)
    }

    private let root = MCConstants.userTrash
    package static let metadata: Set<String> = [".DS_Store", ".localized"]

    func watch(_ publish: @MainActor @Sendable (Summary) -> Void) async {
        let fd = open(root.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW | O_DIRECTORY)
        guard fd >= 0 else {
            let missing = errno == ENOENT
            await publish(missing ? .empty : .unavailable)
            return
        }
        let (events, updates) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .attrib, .revoke], queue: .global(qos: .utility))
        source.setCancelHandler { close(fd) }
        source.setEventHandler { updates.yield(()) }
        source.resume()
        defer { source.cancel(); updates.finish() }
        updates.yield(())
        for await _ in events {
            guard !Task.isCancelled else { return }
            do {
                let top = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                    .filter { !Self.metadata.contains($0.lastPathComponent) }
                guard !Task.isCancelled else { return }
                if top.isEmpty {
                    await publish(.empty)
                } else {
                    await publish(.items(count: top.count, bytes: nil, partial: false))
                    let result = estimate(count: top.count)
                    if !Task.isCancelled { await publish(result) }
                }
            } catch CocoaError.fileReadNoSuchFile {
                await publish(.empty)
            } catch {
                await publish(.unavailable)
            }
            // Coalesce changes when dragging a batch of files or emptying Trash.
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        }
    }

    private func estimate(count: Int) -> Summary {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        var partial = false
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: [], errorHandler: { _, _ in partial = true; return true })
        var total: UInt64 = 0
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var visited = 0
        while let url = files?.nextObject() as? URL {
            if Task.isCancelled || visited >= 50_000 || ContinuousClock.now > deadline {
                partial = true
                break
            }
            visited += 1
            if files?.level == 1, Self.metadata.contains(url.lastPathComponent) { files?.skipDescendants(); continue }
            guard let values = try? url.resourceValues(forKeys: keys) else { partial = true; continue }
            if values.isSymbolicLink == true { files?.skipDescendants(); continue }
            if values.isDirectory == true { continue }
            guard let bytes = values.totalFileAllocatedSize ?? values.fileSize else { partial = true; continue }
            total += UInt64(max(0, bytes))
        }
        return .items(count: count, bytes: total, partial: partial || files == nil)
    }
}

/// A single directory watch serves the Home screen and the status item.
/// Keep it alive only while one of those surfaces is visible.
@MainActor @Observable
package final class LocalTrashStatus {
    package static let shared = LocalTrashStatus()
    package private(set) var summary: LocalTrashReader.Summary?
    package var busy = false
    private var observers = 0
    private var task: Task<Void, Never>?

    package func beginObserving() {
        observers += 1
        if observers == 1 { refresh() }
    }

    package func endObserving() {
        guard observers > 0 else { return }
        observers -= 1
        if observers == 0 {
            task?.cancel()
            task = nil
            summary = nil
        }
    }

    package func refresh() {
        guard observers > 0 else { return }
        task?.cancel()
        task = Task(priority: .utility) {
            await LocalTrashReader().watch { [weak self] value in
                if !Task.isCancelled { self?.summary = value }
            }
        }
    }
}
