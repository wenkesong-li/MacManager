import SwiftUI
import AppKit
import Combine
import MacCleanKit

/// Live item counter for the Space Lens scan, so the UI can show real movement
/// instead of a fixed 50%. Kept as a MainActor reference type (Sendable) so the
/// scanner's `@Sendable` progress callback can update it safely.
@MainActor
private final class SpaceLensScanProgress: ObservableObject {
    @Published var itemsScanned = 0
    var generation = UUID()
}

struct SpaceLensView: View {
    @State private var report: SpaceLensReport?
    @State private var history = SpaceLensHistory()
    @State private var failure: String?
    @State private var dropActive = false
    @State private var isScanning = false
    @State private var scanTask: Task<Void, Never>?
    @State private var nav = SpaceLensNavigation(root: MCConstants.home)
    @State private var mode: SpaceLensResults.Mode = .chart
    @StateObject private var scanProgress = SpaceLensScanProgress()

    private let scanner = FileTreeScanner()

    private var dropHint: String {
        L10n.tr("拖入文件夹即可分析占用", "Drop a folder to analyze its size")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            breadcrumbBar
            if let failure {
                Label(failure, managerSymbol: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 20)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content.taskStage(isScanning)
        }
        .contentShape(Rectangle())
        .overlay {
            if dropActive {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.managerAccent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(Color.managerAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !isScanning, urls.count == 1, let root = urls.first, root.isFileURL else { return false }
            guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                failure = L10n.tr("请选择文件夹。", "Choose a folder.")
                return false
            }
            nav.changeRoot(to: root.standardizedFileURL)
            startScan()
            return true
        } isTargeted: { dropActive = $0 && !isScanning }
        .onDisappear { if isScanning { cancelScan() } }
        .respondsToModuleShortcuts(
            onScan: startScan,
            canScan: !isScanning
        )
    }

    private var header: some View {
        ToolHeadingLayout {
            ToolHeader(item: .spaceLens, subtitle: nav.current == MCConstants.home
                       ? L10n.tr("个人文件夹", "Home folder") : nav.current.lastPathComponent)
                .lineLimit(2).truncationMode(.middle)
                .help(nav.current.path(percentEncoded: false))
            if let report, !isScanning {
                Text(FileSizeFormatter.format(report.current.bytes))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit().fixedSize()
            }
            if !isScanning {
                ExternalDriveButton(compact: false) { root in
                    nav.changeRoot(to: root)
                    startScan()
                }
                let title = L10n.tr("选择文件夹", "Choose folder")
                ViewThatFits(in: .horizontal) {
                    Button(action: chooseFolder) { Label(title, managerSymbol: "folder") }
                        .buttonStyle(ToolActionStyle(.secondary)).fixedSize()
                    Button(action: chooseFolder) { ManagerSymbol("folder") }
                        .buttonStyle(ToolIconStyle()).help(title).accessibilityLabel(title)
                }
                if report != nil {
                    Button(action: startScan) { ManagerSymbol("arrow.clockwise") }
                        .buttonStyle(ToolIconStyle())
                        .help(L10n.tr("重新扫描", "Rescan"))
                        .accessibilityLabel(L10n.tr("重新扫描", "Rescan"))
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var breadcrumbBar: some View {
        Group {
            if nav.breadcrumbs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Button { nav.up(); startScan() } label: { ManagerSymbol("chevron.up") }
                            .buttonStyle(ToolIconStyle())
                            .disabled(!nav.canGoUp)
                            .help(L10n.tr("上一级", "Up one level", "На уровень выше"))
                            .accessibilityLabel(L10n.tr("上一级", "Up one level", "На уровень выше"))
                        Button { nav.home(); startScan() } label: { ManagerSymbol("house") }
                            .buttonStyle(ToolIconStyle())
                            .disabled(!nav.canGoUp)
                            .help(L10n.tr("返回起点", "Back to start", "Вернуться в начало"))
                            .accessibilityLabel(L10n.tr("返回起点", "Back to start", "Вернуться в начало"))

                        ForEach(nav.breadcrumbs, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                nav.navigate(to: url)
                                startScan()
                            }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                            .help(url.path(percentEncoded: false))
                            .disabled(url == nav.current)
                            .accessibilityAddTraits(url == nav.current ? .isSelected : [])

                            if url != nav.breadcrumbs.last {
                                ManagerSymbol("chevron.forward")
                                    .accessibilityHidden(true)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.primary.opacity(0.4))
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                    .disabled(isScanning)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isScanning {
            let count = scanProgress.itemsScanned.formatted()
            let detail = L10n.format("已扫描 \(count) 个项目", "\(count) items scanned", "Просканировано: \(count)")
            OperationPanel(item: .spaceLens, title: SidebarItem.spaceLens.title,
                           phase: L10n.tr("正在扫描磁盘…", "Scanning disk…", "Сканирование диска…"),
                           detail: detail, cancel: cancelScan)
        } else if let report {
            SpaceLensResults(report: report, mode: $mode, inspectFolder: { folder in
                nav.drillInto(folder)
                startScan()
            }, rescan: startScan)
        } else {
            FitOrScroll {
                VStack(spacing: 13) {
                    ScanArtwork(item: .spaceLens).frame(height: 152)
                    Text(L10n.tr("哪些文件占用了空间？", "What’s taking up space?", "Что занимает место?"))
                        .font(.title.bold()).multilineTextAlignment(.center)
                    Label(dropHint, managerSymbol: "folder")
                        .foregroundStyle(Color.managerMuted).multilineTextAlignment(.center)
                    ScanButton(theme: .files, action: startScan).padding(.top, 6)
                }.padding(.horizontal, 24).padding(.vertical, 14)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = nav.current
        panel.prompt = L10n.tr("扫描", "Scan", "Сканировать")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        nav.changeRoot(to: folder)
        startScan()
    }

    private func cancelScan() {
        scanProgress.generation = UUID()
        scanTask?.cancel()
        nav.cancelPendingNavigation()
        scanTask = nil
        isScanning = false
    }

    private func startScan() {
        scanTask?.cancel()
        isScanning = true
        scanProgress.itemsScanned = 0
        let root = nav.current
        let progress = scanProgress
        let generation = UUID()
        progress.generation = generation
        failure = nil
        let previous = history.previous(for: root)
        scanTask = Task {
            do {
                let next = try await scanner.spaceReport(root: root, previous: previous) { count in
                    Task { @MainActor in
                        if progress.generation == generation, count > progress.itemsScanned {
                            progress.itemsScanned = count
                        }
                    }
                }
                guard !Task.isCancelled, generation == progress.generation else { return }
                if report?.current.identity.root != root, mode == .changes { mode = .chart }
                history.remember(next.current)
                report = next
                nav.commitPendingNavigation()
            } catch {
                guard !Task.isCancelled, generation == progress.generation else { return }
                nav.cancelPendingNavigation()
                failure = L10n.tr("无法读取文件夹", "Cannot read folder") + " · " + error.localizedDescription
            }
            scanTask = nil
            isScanning = false
        }
    }
}
