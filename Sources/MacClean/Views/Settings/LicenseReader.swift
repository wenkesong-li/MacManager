import SwiftUI
import MacCleanKit

/// All documents are local to the signed application. No network or permission requests.
struct LicenseReader: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Component.application

    private enum Component: String, CaseIterable, Identifiable {
        case application = "Mac Manager"
        case database = "GRDB.swift"
        case updates = "Sparkle"
        case icons = "Lucide"
        case recognition = "PaddleOCR"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .application: "macwindow"
            case .database: "cylinder"
            case .updates: "arrow.triangle.2.circlepath"
            case .icons: "shapes"
            case .recognition: "text.viewfinder"
            }
        }

        var documents: [String] {
            switch self {
            case .application: ["LICENSE"]
            case .database, .updates, .icons: ["Licenses/\(rawValue).txt"]
            case .recognition: ["PaddleOCR/NOTICE", "PaddleOCR/LICENSE"]
            }
        }

        func heading(versions: [String: String]) -> String {
            let tag: String? = switch self {
            case .application: MCConstants.appVersion
            case .icons: "1.96.0"
            case .recognition: "PP-OCRv5"
            case .database, .updates: versions[rawValue.lowercased()]
            }
            return [rawValue, tag].compactMap { $0 }.joined(separator: "  ")
        }
    }

    private let versions: [String: String]
    private let notices: [Component: String]

    init() {
        let root = Bundle.main.resourceURL
        let index = root.flatMap { try? Data(contentsOf: $0.appending(path: "Licenses/Versions.json")) }
        versions = index.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        notices = Component.allCases.reduce(into: [:]) { docs, component in
            let parts = component.documents.compactMap { relative in
                root.flatMap { try? String(contentsOf: $0.appending(path: relative), encoding: .utf8) }
            }
            if parts.count == component.documents.count {
                docs[component] = parts.joined(separator: "\n\n")
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ProjectStrings.license).font(.title2.bold())
            ToolFilter(title: ProjectStrings.license, selection: $selection, options: Component.allCases.map {
                .init($0, $0.rawValue, $0.symbol)
            })
            Text(selection.heading(versions: versions)).font(.headline)
            if let text = notices[selection] {
                ScrollView {
                    Text(verbatim: text).font(.system(size: 12.5)).lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                .id(selection)
                .toolSurface()
            } else {
                ToolEmptyState(L10n.tr("安装包中缺少此声明", "Notice missing in this build"),
                                       symbol: "doc.badge.ellipsis")
            }
            HStack {
                Link(L10n.tr("项目许可原文", "Project license online"), destination: MCConstants.licenseURL)
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.primary))
            }
        }
        .padding(22)
        .frame(width: 640, height: 488)
    }
}
