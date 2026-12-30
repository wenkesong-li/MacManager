import MacCleanKit
import SwiftUI

/// Inline controls stay on one line. Standalone page filters can use a second row.
struct ToolFilter<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        let icon: String
        let count: Int?

        init(_ value: Value, _ title: String, _ icon: String, count: Int? = nil) {
            self.value = value
            self.title = title
            self.icon = icon
            self.count = count
        }

        var label: String { count.map { title + " " + $0.formatted() } ?? title }
    }

    let title: String
    @Binding var selection: Value
    let options: [Option]
    var allowsTwoRows = false
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @FocusState private var focus: Value?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            strip(icons: true)
            strip(icons: false)
            if allowsTwoRows && options.count > 2 {
                let middle = (options.count + 1) / 2
                VStack(alignment: .leading, spacing: 3) {
                    strip(icons: false, items: options.prefix(middle))
                    strip(icons: false, items: options.dropFirst(middle))
                }.fixedSize()
            }
            compactMenu(showsTitle: true)
            compactMenu(showsTitle: false)
        }
    }

    private func compactMenu(showsTitle: Bool) -> some View {
        let current = options.first { $0.value == selection }
        let label = current?.label ?? title
        return Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { item in
                    Label(item.label, systemImage: item.icon).tag(item.value)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: current?.icon ?? "slider.horizontal.3")
                if showsTitle { Text(verbatim: label).font(.callout.weight(.medium)) }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .foregroundStyle(Color.managerAccent)
            .padding(.horizontal, 8).frame(minHeight: 30)
            .background(Color.managerAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
        .accessibilityLabel(title).accessibilityValue(label)
        .help(title + " · " + label)
    }

    private func strip(icons: Bool, items: ArraySlice<Option>? = nil) -> some View {
        HStack(spacing: icons ? 5 : 2) {
            ForEach(items ?? options[...], id: \.value) { item in
                let active = selection == item.value
                Button {
                    if !active { selection = item.value }
                } label: {
                    HStack(spacing: 5) {
                        if icons {
                            ManagerSymbol(item.icon).font(.system(size: 13, weight: .medium))
                                .accessibilityHidden(true)
                        }
                        Text(item.title).font(.system(size: 13, weight: .medium))
                        if let count = item.count {
                            Text(count.formatted()).font(.caption.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(active ? Color.managerAccent.opacity(0.12) : Color.managerMuted.opacity(0.09),
                                            in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .foregroundStyle(active ? Color.managerAccent : Color.managerMuted)
                    .padding(.horizontal, icons ? 9 : 6)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        if active {
                            shape.fill(Color.managerAccent.opacity(0.115))
                                .overlay(shape.strokeBorder(Color.managerAccent.opacity(contrast == .increased ? 0.8 : 0.28)))
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if active && (differentiate || contrast == .increased) {
                            Capsule().fill(Color.primary).frame(height: 2).padding(.horizontal, 8)
                        }
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: active)
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
                .focused($focus, equals: item.value)
                .help(item.label)
                .accessibilityLabel(item.label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(title)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            guard key.modifiers.isEmpty, let focus,
                  let index = options.firstIndex(where: { $0.value == focus }) else { return .ignored }
            let forward = (key.key == .rightArrow) == (direction == .leftToRight)
            let next = index + (forward ? 1 : -1)
            guard options.indices.contains(next) else { return .ignored }
            self.focus = options[next].value
            selection = options[next].value
            return .handled
        }
    }
}

/// Preserve search focus while the filter moves to its own line. Keep a usable
/// input width before reserving space for the filter's localized options.
struct FilterToolbar: Layout {
    var filterFirst = true
    var searchWidth: CGFloat = 176
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(for: proposal.width, subviews: subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (child, frame) in zip(subviews, frames(for: bounds.width, subviews: subviews)) {
            child.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                        anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let filter = subviews[filterFirst ? 0 : 1]
        let search = subviews[filterFirst ? 1 : 0]
        let ideal = filter.sizeThatFits(.unspecified).width
        let required = ideal + spacing + searchWidth
        let available = width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? required
        let stacked = available < required
        let inputWidth = stacked ? available : available - spacing - ideal
        let input = search.sizeThatFits(ProposedViewSize(width: inputWidth, height: nil))
        let strip = filter.sizeThatFits(ProposedViewSize(width: min(available, ideal), height: nil))
        let height = max(input.height, strip.height)
        let a = CGRect(x: filterFirst || stacked ? 0 : available - strip.width,
                       y: stacked ? (filterFirst ? 0 : input.height + 5) : (height - strip.height) / 2,
                       width: strip.width, height: strip.height)
        let b = CGRect(x: !filterFirst || stacked ? 0 : available - inputWidth,
                       y: stacked ? (filterFirst ? strip.height + 5 : 0) : (height - input.height) / 2,
                       width: inputWidth, height: input.height)
        return filterFirst ? [a, b] : [b, a]
    }
}
