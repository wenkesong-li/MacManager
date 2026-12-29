import SwiftUI

/// Compact page navigation. A native menu takes over before any title or count is truncated.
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

        var label: String { count.map { title + " \($0)" } ?? title }
    }

    let title: String
    @Binding var selection: Value
    let options: [Option]
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focus: Value?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            strip(icons: true)
            strip(icons: false)
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { item in
                    Label(item.label, systemImage: item.icon).tag(item.value)
                }
            }
            .pickerStyle(.menu).labelsHidden()
            .accessibilityLabel(title)
            .help(options.first(where: { $0.value == selection })?.label ?? title)
        }
    }

    private func strip(icons: Bool) -> some View {
        HStack(spacing: icons ? 5 : 2) {
            ForEach(options, id: \.value) { item in
                let active = selection == item.value
                Button {
                    if !active { selection = item.value }
                } label: {
                    HStack(spacing: 5) {
                        if icons { Image(systemName: item.icon).font(.system(size: 12, weight: .medium)) }
                        Text(item.title).font(.system(size: 13, weight: .medium))
                        if let count = item.count {
                            Text("\(count)").font(.caption.monospacedDigit().weight(.medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.primary.opacity(0.065), in: Capsule())
                        }
                    }
                    .foregroundStyle(active ? Color.managerAccent : Color.managerMuted)
                    .padding(.horizontal, icons ? 9 : 6)
                    .frame(height: 32)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        Capsule().fill(Color.managerAccent)
                            .frame(height: 2.5).padding(.horizontal, 6)
                            .scaleEffect(x: active ? 1 : 0.2).opacity(active ? 1 : 0)
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: active)
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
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
