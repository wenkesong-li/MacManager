import Foundation

public enum FileGroup: Sendable {
    case byType, bySize, byAge

    public func group(_ items: [FileItem], now: Date = Date()) -> [(String, [FileItem])] {
        switch self {
        case .byType:
            let sections = Dictionary(grouping: items) { Kind.classify($0.fileExtension) }
            return sections.map { ($0.key.title, $0.value) }.sorted { $0.0 < $1.0 }
        case .bySize:
            return Self.buckets(items, titles: Size.titles) { Size.bucket($0.size) }
        case .byAge:
            return Self.buckets(items, titles: Age.titles) { file in
                guard let date = file.modificationDate else { return nil }
                let seconds = now.timeIntervalSince(date)
                guard seconds.isFinite else { return nil }
                return Age.bucket(days: Int(min(366, max(0, seconds / 86_400))))
            }
        }
    }

    // Rank buckets numerically. Sorting display strings would place 500 MB
    // before 1 GB and change chronological order when switching languages.
    private static func buckets(
        _ files: [FileItem], titles: [String], index: (FileItem) -> Int?
    ) -> [(String, [FileItem])] {
        var rows = Array(repeating: [FileItem](), count: titles.count)
        for file in files {
            if let slot = index(file) { rows[slot].append(file) }
        }
        return titles.indices.compactMap { rows[$0].isEmpty ? nil : (titles[$0], rows[$0]) }
    }

    private enum Size {
        static let titles = ["1 GB+", "500 MB - 1 GB", "100 - 500 MB", "50 - 100 MB", "< 50 MB"]

        static func bucket(_ bytes: UInt64) -> Int {
            switch bytes >> 20 {
            case 1024...: 0
            case 500...: 1
            case 100...: 2
            case 50...: 3
            default: 4
            }
        }
    }

    private enum Age {
        static var titles: [String] {
            [
                L10n.tr("超过 1 年", "Over 1 year", "Более 1 года"),
                L10n.tr("6 个月 - 1 年", "6 months - 1 year", "6 месяцев — 1 год"),
                L10n.tr("3 - 6 个月", "3 - 6 months", "3–6 месяцев"),
                L10n.tr("1 - 3 个月", "1 - 3 months", "1–3 месяца"),
                L10n.tr("最近 1 个月", "Last month", "За последний месяц")
            ]
        }

        static func bucket(days: Int) -> Int {
            switch days {
            case 366...: 0
            case 181...: 1
            case 91...: 2
            case 31...: 3
            default: 4
            }
        }
    }

    private enum Kind: Hashable {
        case video, audio, image, document, pdf, sheet, archive, disk, app, installer, other

        static func classify(_ ext: String) -> Self {
            switch ext.lowercased() {
            case "mp4", "mov", "avi", "mkv", "wmv", "flv", "webm", "m4v": .video
            case "mp3", "wav", "flac", "aac", "m4a", "ogg", "aiff", "opus": .audio
            case "jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "heic", "webp", "raw", "avif", "dng": .image
            case "pdf": .pdf
            case "doc", "docx", "pages", "rtf", "txt", "odt", "md": .document
            case "xls", "xlsx", "numbers", "csv", "ods", "tsv": .sheet
            case "zip", "gz", "tar", "rar", "7z", "bz2", "tgz", "xz", "zst": .archive
            case "dmg", "iso", "img", "sparseimage", "sparsebundle": .disk
            case "app": .app
            case "pkg", "mpkg": .installer
            default: .other
            }
        }

        var title: String {
            switch self {
            case .video: L10n.tr("视频", "Videos", "Видео")
            case .audio: L10n.tr("音频", "Audio", "Аудио")
            case .image: L10n.tr("图片", "Images", "Изображения")
            case .pdf: L10n.tr("PDF", "PDFs", "PDF-файлы")
            case .document: L10n.tr("文档", "Documents", "Документы")
            case .sheet: L10n.tr("表格", "Spreadsheets", "Таблицы")
            case .archive: L10n.tr("压缩包", "Archives", "Архивы")
            case .disk: L10n.tr("磁盘映像", "Disk Images", "Образы дисков")
            case .app: L10n.tr("应用程序", "Applications", "Приложения")
            case .installer: L10n.tr("安装包", "Installers", "Установщики")
            case .other: L10n.tr("其他", "Other", "Другое")
            }
        }
    }

    public static func ageLabel(days: Int) -> String {
        Age.titles[Age.bucket(days: days)]
    }

    public static func fileTypeLabel(_ ext: String) -> String {
        Kind.classify(ext).title
    }
}
