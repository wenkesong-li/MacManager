import SwiftUI

/// Each action keeps its identity when resizing, including a menu or a
/// button with a presented popover. SwiftUI mirrors layout coordinates in RTL.
struct ToolButtonFlow: Layout {
    var spacing: CGFloat = 8
    var trailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        ActionPlacement(subviews, width: proposal.width, spacing: spacing).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        ActionPlacement(subviews, width: bounds.width, spacing: spacing)
            .place(subviews, in: bounds, trailing: trailing)
    }
}

/// The first child is the title block. Reserve readable space for it before
/// placing trailing controls. Move the group below rather than compressing
/// every label to the width of its icon.
struct ToolHeadingLayout: Layout {
    var spacing: CGFloat = 10
    var minimumTitleWidth: CGFloat = 238

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(subviews, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let title = subviews.first else { return }
        let parts = arrangement(subviews, width: bounds.width)
        let titleY = parts.stacked ? bounds.minY : bounds.midY - parts.title.height / 2
        title.place(at: CGPoint(x: bounds.minX, y: titleY), anchor: .topLeading,
                    proposal: ProposedViewSize(parts.title))
        let controls = parts.controls
        let y = parts.stacked ? bounds.maxY - controls.size.height : bounds.midY - controls.size.height / 2
        controls.place(subviews.dropFirst(), in: CGRect(x: bounds.minX, y: y, width: bounds.width,
                                                         height: controls.size.height), trailing: true)
    }

    private func arrangement(_ children: Subviews, width: CGFloat?)
        -> (size: CGSize, title: CGSize, controls: ActionPlacement, stacked: Bool) {
        let controls = ActionPlacement(children.dropFirst(), width: width, spacing: spacing)
        guard let title = children.first else { return (.zero, .zero, controls, false) }
        let ideal = title.sizeThatFits(.unspecified)
        let group = controls.size
        let required = group.width + (group.width > 0 ? spacing * 1.4 : 0)
        let available = width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? (ideal.width + required)
        let remaining = max(0, available - required)
        var stacked = controls.rows.count > 1 || remaining < min(ideal.width, minimumTitleWidth)
        var heading = title.sizeThatFits(.init(width: stacked ? available : remaining, height: nil))
        if !stacked && required > 0 && (heading.height > max(74, ideal.height * 1.55) || heading.width > remaining + 0.5) {
            stacked = true
            heading = title.sizeThatFits(.init(width: available, height: nil))
        }
        let height = stacked && group.height > 0 ? heading.height + spacing + group.height
                                                  : max(heading.height, group.height)
        return (CGSize(width: available, height: height), heading, controls, stacked)
    }
}

private struct ActionPlacement {
    struct Row {
        var sizes = [CGSize]()
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    let spacing: CGFloat
    private(set) var rows = [Row]()
    private(set) var size = CGSize.zero

    init(_ children: LayoutSubviews, width: CGFloat?, spacing: CGFloat) {
        self.spacing = spacing
        let limit = width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? .infinity
        var row = Row()
        for child in children {
            var value = child.sizeThatFits(.unspecified)
            if value.width > limit {
                value = child.sizeThatFits(.init(width: limit, height: nil))
            }
            if !row.sizes.isEmpty && row.width + spacing + value.width > limit {
                rows.append(row)
                row = Row()
            }
            row.width += (row.sizes.isEmpty ? 0 : spacing) + value.width
            row.height = max(row.height, value.height)
            row.sizes.append(value)
        }
        if !row.sizes.isEmpty { rows.append(row) }
        size.width = rows.map(\.width).max() ?? 0
        size.height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
    }

    func place(_ children: LayoutSubviews, in bounds: CGRect, trailing: Bool) {
        var y = bounds.minY
        var index = children.startIndex
        for row in rows {
            var x = trailing ? bounds.maxX - row.width : bounds.minX
            for childSize in row.sizes {
                children[index].place(at: CGPoint(x: x, y: y + (row.height - childSize.height) / 2),
                                      anchor: .topLeading, proposal: ProposedViewSize(childSize))
                children.formIndex(after: &index)
                x += childSize.width + spacing
            }
            y += row.height + spacing
        }
    }
}
