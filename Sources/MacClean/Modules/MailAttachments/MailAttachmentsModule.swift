import Foundation
import MacCleanKit

public struct MailAttachmentsModule: ScanModule {
    public let id = "mail_attachments"
    public var name: String { L10n.tr("邮件附件", "Mail Attachments", "Почтовые вложения") }
    public let category = ModuleCategory.cleanup

    public init() {}

    private static let attachmentTypes: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pdf", "csv", "txt", "rtf",
        "jpg", "jpeg", "png", "gif", "bmp", "tiff", "heic", "webp",
        "zip", "gz", "tar", "rar", "7z"
    ]

    public func scan() async -> [ScanResult] {
        await scanReportingPermissions().results
    }

    public func scanReportingPermissions() async -> (results: [ScanResult], permissionDenied: Bool) {
        let exclusions = FolderExclusionPreferences.paths
        let omitted = exclusions.map { URL(filePath: $0, directoryHint: .isDirectory) }
        let cacheRoots = ["com.microsoft.Outlook", "com.readdle.smartemail"].map {
            MCConstants.userContainers.appending(path: $0 + "/Data/Library/Caches", directoryHint: .isDirectory)
        }
        let mailbox = MCConstants.mailData
        let sources = [MCConstants.mailDownloads, MCConstants.mailContainerDownloads, mailbox] + cacheRoots
        let targets = sources.compactMap { root -> ScanTarget? in
            let path = root.path(percentEncoded: false)
            guard !exclusions.contains(where: { PathExclusion.isInside(path, root: $0) }),
                  (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { return nil }
            let isMailbox = root == mailbox
            return ScanTarget(path: root, maxDepth: isMailbox ? 16 : nil,
                              fileExtensions: isMailbox ? Self.attachmentTypes : nil, excludedPaths: omitted)
        }
        guard !Task.isCancelled else { return ([], false) }
        let outcome = await TargetedScanner().scanReportingPermissions(targets: targets)
        guard !Task.isCancelled else { return ([], false) }
        let files = outcome.items.filter { item in
            guard !item.isSymlink else { return false }
            // Never treat mailbox metadata such as an index or a message
            // body as an attachment on the strength of its extension alone.
            guard PathExclusion.isInside(item.url.path(percentEncoded: false), root: mailbox.path) else { return true }
            return !item.isDirectory && item.url.pathComponents.dropLast().contains("Attachments")
        }
        let result = ScanResult(category: .mailAttachments, items: files)
        return ([result].filteringUncleanable().filter { !$0.items.isEmpty }, outcome.permissionDenied)
    }
}
