import MacCleanKit
import SwiftUI

/// Classify each URL against the entire scan before displaying a subset. A
/// possible threat must stay in the review list even if another scanner calls
/// it a cache. Keep every occurrence for the existing category safety checks.
struct SmartScanPlan: Sendable {
    enum Scope: CaseIterable, Sendable {
        case all, recommended, review

        var title: String {
            switch self {
            case .all: L10n.tr("全部", "All")
            case .recommended: L10n.tr("推荐清理", "Recommended")
            case .review: L10n.tr("需要复核", "Needs review")
            }
        }

        var symbol: String {
            switch self {
            case .all: "square.grid.2x2"
            case .recommended: "checkmark.shield"
            case .review: "exclamationmark.shield"
            }
        }
    }

    struct Group: Sendable {
        var results: [ScanResult] = []
        var count = 0
        var bytes: UInt64 = 0

        var detail: String {
            CleanupStrings.itemCount(count) + " · " + FileSizeFormatter.format(bytes)
        }
    }

    struct Selection: Sendable {
        var urls: Set<URL> = []
        var bytes: UInt64 = 0
        var reviewCount = 0

        func hasHiddenItems(in scope: Scope) -> Bool {
            switch scope {
            case .all: false
            case .recommended: reviewCount > 0
            case .review: urls.count > reviewCount
            }
        }
    }

    let recommendedURLs: Set<URL>
    private let sizes: [URL: UInt64]
    private let all: Group
    private let recommended: Group
    private let review: Group

    /// A directory move includes its descendants. A cache folder containing
    /// even one review-only item must not be a recommended move.
    private static func recommendations(in results: [ScanResult]) -> Set<URL> {
        var safe = CleanupSelectionPolicy.safeURLs(in: results)
        guard !safe.isEmpty else { return [] }
        var parents = Set<String>()
        for result in results {
            for item in result.items where !safe.contains(item.url) {
                let path = item.url.path(percentEncoded: false)
                for i in path.indices where path[i] == "/" && i != path.startIndex {
                    parents.insert(String(path[..<i]))
                }
            }
        }
        if !parents.isEmpty {
            for result in results {
                for item in result.items where item.isDirectory {
                    var path = item.url.path(percentEncoded: false)
                    if path.hasSuffix("/") { path.removeLast() }
                    if parents.contains(path) { safe.remove(item.url) }
                }
            }
        }
        return safe
    }

    init(results: [ScanResult]) {
        let safe = Self.recommendations(in: results)
        var index = [URL: UInt64](minimumCapacity: results.reduce(0) { $0 + $1.items.count })
        var recommended = Group()
        var review = Group()
        for result in results {
            var safeCount = 0
            for item in result.items {
                let isSafe = safe.contains(item.url)
                if isSafe { safeCount += 1 }
                // Use the same first occurrence as the post-cleaning breakdown.
                guard index[item.url] == nil else { continue }
                index[item.url] = item.size
                if isSafe { recommended.bytes.addFileBytes(item.size) }
                else { review.bytes.addFileBytes(item.size) }
            }
            // Most categories are homogeneous. Reuse those arrays by value.
            if safeCount == 0 {
                review.results.append(result)
            } else if safeCount == result.items.count {
                recommended.results.append(result)
            } else {
                var safePart = result
                var reviewPart = result
                safePart.items = result.items.filter { safe.contains($0.url) }
                reviewPart.items = result.items.filter { !safe.contains($0.url) }
                recommended.results.append(safePart)
                review.results.append(reviewPart)
            }
        }
        recommended.count = safe.count
        review.count = index.count - safe.count
        var total = recommended.bytes
        total.addFileBytes(review.bytes)
        self.sizes = index
        self.recommendedURLs = safe
        self.all = Group(results: results, count: index.count, bytes: total)
        self.recommended = recommended
        self.review = review
    }

    subscript(scope: Scope) -> Group {
        switch scope {
        case .all: all
        case .recommended: recommended
        case .review: review
        }
    }

    var recommendation: Selection {
        Selection(urls: recommendedURLs, bytes: recommended.bytes)
    }

    /// Keep the footer and filter guard in sync even for same-count changes.
    func selection(for urls: Set<URL>) -> Selection {
        var selection = Selection(urls: urls)
        for url in urls {
            if let size = sizes[url] { selection.bytes.addFileBytes(size) }
            if !recommendedURLs.contains(url) { selection.reviewCount += 1 }
        }
        return selection
    }
}

/// On a narrow window or with long translations, replace the tabs with a
/// menu containing the same totals, rather than clipping the review action.
struct SmartScanScopeBar: View {
    let plan: SmartScanPlan
    @Binding var scope: SmartScanPlan.Scope
    @Binding var selection: SmartScanPlan.Selection

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                ForEach(SmartScanPlan.Scope.allCases, id: \.self) { option in
                    scopeButton(option)
                }
                Spacer(minLength: 2)
                restore.fixedSize()
                more
            }
            HStack(spacing: 8) {
                scopeMenu
                Spacer(minLength: 0)
                restore.fixedSize()
                more
            }
            HStack(spacing: 6) {
                scopeMenu
                Spacer(minLength: 0)
                restore.labelStyle(.iconOnly)
                more
            }
        }
        .padding(8)
        .toolSurface()
    }

    private func scopeButton(_ option: SmartScanPlan.Scope) -> some View {
        let active = scope == option
        let tint = option == .review ? Color.orange : Color.managerAccent
        let group = plan[option]
        return Button { scope = option } label: {
            HStack(spacing: 8) {
                ManagerSymbol(option.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.title).font(.callout.weight(.semibold))
                    Text(group.detail).font(.caption).monospacedDigit().foregroundStyle(Color.managerMuted)
                }
            }
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? tint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? tint.opacity(0.5) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: tint))
        .accessibilityAddTraits(active ? .isSelected : [])
        .disabled(group.count == 0)
    }

    private var scopeMenu: some View {
        Menu {
            Picker(L10n.tr("智能扫描", "Smart Scan"), selection: $scope) {
                ForEach(SmartScanPlan.Scope.allCases, id: \.self) { option in
                    Text(option.title + " · " + plan[option].detail)
                        .tag(option).disabled(plan[option].count == 0)
                }
            }.pickerStyle(.inline)
        } label: {
            Label(scope.title + " · " + plan[scope].detail, managerSymbol: scope.symbol)
                .fixedSize(horizontal: false, vertical: true)
        }
        .menuStyle(.borderlessButton)
        .help(scope.title + " · " + plan[scope].detail)
    }

    private var restore: some View {
        let title = L10n.tr("恢复推荐选择", "Restore recommended selection")
        return Button {
            selection = plan.recommendation
            scope = .all
        } label: {
            Label(title, managerSymbol: "arrow.counterclockwise")
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .help(title)
    }

    private var more: some View {
        Menu {
            Button(L10n.tr("全选", "Select All", "Выбрать всё")) {
                selection = plan.selection(for: CleanupSelectionPolicy.allURLs(in: plan[.all].results))
            }
            .disabled(scope != .all)
            Button(L10n.tr("取消全选", "Deselect All", "Снять всё")) {
                selection = .init()
            }
            .disabled(selection.urls.isEmpty)
        } label: {
            ManagerSymbol("ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L10n.tr("更多操作", "More actions"))
    }
}
