import Darwin
import Foundation
import MacCleanKit

enum DuplicateKeepRule: Equatable {
    case recommended, newest, oldest
    case specific(group: UUID, copy: URL)

    private func preferredURL(in group: DuplicateDisplayGroup) -> URL? {
        switch self {
        case .recommended:
            return DuplicateDetection.chooseOriginal(group.allFiles).url
        case .specific(let id, let copy):
            return group.id == id ? copy : nil
        case .newest, .oldest:
            // A tie or missing timestamp must not displace a known keeper.
            var candidate = group.original
            for item in group.duplicates {
                guard let date = item.modificationDate else { continue }
                if let previous = candidate.modificationDate,
                   self == .newest ? date <= previous : date >= previous { continue }
                candidate = item
            }
            return candidate.url
        }
    }

    /// Transfer a checkmark only when the promoted copy was selected. Remember
    /// a manually spared copy while it's the keeper, even across rule changes.
    func apply(to group: DuplicateDisplayGroup, selection: inout Set<URL>,
               uncheckedKeepers: inout Set<UUID>) -> DuplicateDisplayGroup {
        guard group.canChangeOriginal, let url = preferredURL(in: group),
              url != group.original.url,
              let index = group.duplicates.firstIndex(where: { $0.url == url }) else { return group }
        var copies = group.duplicates
        let keeper = copies[index]
        copies[index] = group.original
        let spareOriginal = uncheckedKeepers.remove(group.id) != nil
        if selection.remove(url) == nil {
            uncheckedKeepers.insert(group.id)
        } else if !spareOriginal {
            selection.insert(group.original.url)
        }
        return DuplicateDisplayGroup(id: group.id, original: keeper, duplicates: copies, canChangeOriginal: true)
    }
}

/// Bind each selected path to its keeper at confirmation. Revalidate both
/// scan snapshots just before the trash operation, including the file that
/// stays in place and therefore isn't checked by the generic cleaning engine.
struct DuplicateRemovalPlan: Sendable {
    private let keepers: [URL: FileItem]
    private let reference: DuplicateReferenceFolder?
    let copies: [FileItem]

    init(groups: [DuplicateDisplayGroup], selection: Set<URL>, reference: DuplicateReferenceFolder? = nil) {
        var byCopy: [URL: FileItem] = [:]
        var copies = [FileItem]()
        for group in groups {
            for item in group.duplicates where selection.contains(item.url) && byCopy[item.url] == nil {
                byCopy[item.url] = group.original
                copies.append(item)
            }
        }
        keepers = byCopy
        self.copies = copies
        self.reference = reference
    }

    func verify(_ copy: FileItem, compareContents: Bool = true) -> Bool {
        guard !Task.isCancelled, let keeper = keepers[copy.url], keeper.url != copy.url,
              keeper.inode != copy.inode || keeper.deviceID != copy.deviceID else { return false }
        let excluded = FolderExclusionPreferences.paths
        guard !PathExclusion.isExcluded(copy.url, by: excluded),
              !PathExclusion.isExcluded(keeper.url, by: excluded),
              Self.matchesScan(keeper), Self.matchesScan(copy),
              Darwin.access(copy.url.path(percentEncoded: false), W_OK) == 0 else { return false }
        if let reference {
            guard reference.isCurrent(excluded: excluded),
                  reference.contains(keeper.url.resolvingSymlinksInPath()),
                  !reference.contains(copy.url), !reference.contains(copy.url.resolvingSymlinksInPath())
            else { return false }
        }
        // FileConsolidator compares content itself. Trash needs a fresh match
        // too, even when a program has preserved a file's size and timestamp.
        guard compareContents else { return true }
        guard let hash = DuplicatesModule.fullHash(keeper.url),
              hash == DuplicatesModule.fullHash(copy.url) else { return false }
        return !Task.isCancelled && Self.matchesScan(keeper) && Self.matchesScan(copy)
    }

    func consolidate(onProgress: (@Sendable (CleaningEngine.Progress) -> Void)? = nil) -> ConsolidationSummary {
        var summary = ConsolidationSummary()
        var nextReport = ContinuousClock.now + .milliseconds(120)
        for (index, copy) in copies.enumerated() {
            guard !Task.isCancelled else { break }
            defer {
                if index + 1 == copies.count || ContinuousClock.now >= nextReport {
                    nextReport = ContinuousClock.now + .milliseconds(120)
                    onProgress?(.init(totalItems: copies.count, processedItems: index + 1,
                                      removedSoFar: summary.consolidatedCount, freedBytesSoFar: summary.reclaimedBytes))
                }
            }
            guard let keeper = keepers[copy.url], verify(copy, compareContents: false) else {
                summary.skipped.append(SkippedItem(url: copy.url, reason: .contentChanged))
                continue
            }
            switch FileConsolidator.consolidate(master: keeper.url, copy: copy.url) {
            case .reclaimed(let bytes):
                summary.reclaimedBytes.addFileBytes(bytes)
                summary.consolidatedCount += 1
            case .skipped(let reason): summary.skipped.append(SkippedItem(url: copy.url, reason: reason))
            case .failed(let message): summary.failed.append(FailedItem(url: copy.url, message: message))
            }
        }
        return summary
    }

    private static func matchesScan(_ item: FileItem) -> Bool {
        var info = stat()
        guard item.inode != 0, let modified = item.modificationDate,
              !DownloadInventory.isIncompleteTransfer(item.url),
              lstat(item.url.path(percentEncoded: false), &info) == 0,
              info.st_mode & S_IFMT == S_IFREG,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              Darwin.access(item.url.path(percentEncoded: false), R_OK) == 0,
              info.st_dev == item.deviceID, info.st_ino == item.inode,
              info.st_size >= 0, UInt64(info.st_size) == item.size else { return false }
        let stamp = info.st_mtimespec
        // URLResourceValues converts a subsecond timespec to a floating-point Date.
        let seconds = Double(stamp.tv_sec) + Double(stamp.tv_nsec) / 1_000_000_000
        return abs(modified.timeIntervalSince1970 - seconds) < 0.000001
    }
}
