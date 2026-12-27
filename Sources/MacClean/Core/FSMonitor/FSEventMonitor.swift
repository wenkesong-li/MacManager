import Foundation
import MacCleanKit

public final class FSEventMonitor: @unchecked Sendable {
    public struct FSChange: Sendable {
        public let path: String
        public let flags: FSEventStreamEventFlags
        public let eventID: UInt64

        public var isCreated: Bool { flags & UInt32(kFSEventStreamEventFlagItemCreated) != 0 }
        public var isRemoved: Bool { flags & UInt32(kFSEventStreamEventFlagItemRemoved) != 0 }
        public var isModified: Bool { flags & UInt32(kFSEventStreamEventFlagItemModified) != 0 }
        public var isRenamed: Bool { flags & UInt32(kFSEventStreamEventFlagItemRenamed) != 0 }
        public var isDirectory: Bool { flags & UInt32(kFSEventStreamEventFlagItemIsDir) != 0 }
        public var mustRescanDir: Bool { flags & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
    }

    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.macclean.fsevents")
    var changeHandler: (([FSChange]) -> Void)?
    private var latestEventID: UInt64 = 0

    public init() {}

    deinit {
        stop()
    }

    public var currentEventID: UInt64 {
        FSEventsGetCurrentEventId()
    }

    // MARK: - Start monitoring (live)

    public func startMonitoring(paths: [String], since: UInt64 = FSEventStreamEventId(kFSEventStreamEventIdSinceNow), handler: @escaping ([FSChange]) -> Void) {
        stop()
        changeHandler = handler

        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()

        let cfPaths = paths as CFArray

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            fsEventCallback,
            &context,
            cfPaths,
            since,
            0.5, // latency: coalesce events within 500ms
            UInt32(
                kFSEventStreamCreateFlagFileEvents |
                kFSEventStreamCreateFlagUseCFTypes |
                kFSEventStreamCreateFlagNoDefer
            )
        ) else { return }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    // MARK: - Get changes since event ID (for incremental scanning)

    public func getChangesSince(eventID: UInt64, paths: [String]) -> [FSChange] {
        var context = FSEventStreamContext()
        let box = ChangesBox()
        context.info = Unmanaged.passUnretained(box).toOpaque()
        context.retain = { info in
            guard let info else { return nil }
            _ = Unmanaged<ChangesBox>.fromOpaque(info).retain()
            return info
        }
        context.release = { info in
            if let info { Unmanaged<ChangesBox>.fromOpaque(info).release() }
        }

        let cfPaths = paths as CFArray

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            historicalCallback,
            &context,
            cfPaths,
            eventID,
            0,
            UInt32(
                kFSEventStreamCreateFlagFileEvents |
                kFSEventStreamCreateFlagUseCFTypes
            )
        ) else { return [] }

        let historyQueue = DispatchQueue(label: "com.macclean.fshistory")
        FSEventStreamSetDispatchQueue(stream, historyQueue)
        // Keep the opaque stream on the caller. The serial queue owns the
        // replay buffer, including the final snapshot after pending callbacks.
        let started = FSEventStreamStart(stream)
        if started {
            _ = box.finished.wait(timeout: .now() + 1)
            FSEventStreamStop(stream)
        }
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        return historyQueue.sync { box.changes }
    }

    // MARK: - Compute invalidated paths

    public func invalidatedPaths(changes: [FSChange]) -> Set<String> {
        var paths = Set<String>()
        for change in changes {
            if change.mustRescanDir {
                paths.insert(change.path)
            } else if change.isCreated || change.isRemoved || change.isModified || change.isRenamed {
                // Invalidate the parent directory
                let url = URL(filePath: change.path)
                paths.insert(url.deletingLastPathComponent().path(percentEncoded: false))
            }
        }
        return paths
    }

    // MARK: - Stop

    public func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }
}

// Box to collect changes from the historical callback
private final class ChangesBox {
    let finished = DispatchSemaphore(value: 0)
    var reachedEnd = false
    var changes: [FSEventMonitor.FSChange] = []
}

// Live monitoring callback
private func fsEventCallback(
    stream: ConstFSEventStreamRef,
    clientInfo: UnsafeMutableRawPointer?,
    numEvents: Int,
    eventPaths: UnsafeMutableRawPointer,
    eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    eventIDs: UnsafePointer<FSEventStreamEventId>
) {
    guard let clientInfo else { return }
    let monitor = Unmanaged<FSEventMonitor>.fromOpaque(clientInfo).takeUnretainedValue()

    let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as! [String]

    var changes: [FSEventMonitor.FSChange] = []
    for i in 0..<numEvents {
        changes.append(FSEventMonitor.FSChange(
            path: paths[i],
            flags: eventFlags[i],
            eventID: eventIDs[i]
        ))
    }

    monitor.changeHandler?(changes)
}

// Historical replay callback
private func historicalCallback(
    stream: ConstFSEventStreamRef,
    clientInfo: UnsafeMutableRawPointer?,
    numEvents: Int,
    eventPaths: UnsafeMutableRawPointer,
    eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    eventIDs: UnsafePointer<FSEventStreamEventId>
) {
    guard let clientInfo else { return }
    let box = Unmanaged<ChangesBox>.fromOpaque(clientInfo).takeUnretainedValue()

    let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as! [String]

    guard !box.reachedEnd else { return }
    for i in 0..<numEvents {
        if eventFlags[i] & UInt32(kFSEventStreamEventFlagHistoryDone) != 0 {
            box.reachedEnd = true
            box.finished.signal()
            return
        }
        box.changes.append(FSEventMonitor.FSChange(
            path: paths[i],
            flags: eventFlags[i],
            eventID: eventIDs[i]
        ))
    }
}
