import SwiftUI
import MacCleanKit

struct DropMarkerIcon: View {
    var body: some View {
        ZStack {
            Image(systemName: "drop")
                .font(.system(size: 18, weight: .medium))
                .rotationEffect(.degrees(-135))
            Text(verbatim: "1").font(.system(size: 10, weight: .bold, design: .rounded))
                .offset(x: 1.2, y: -1.2)
        }.frame(width: 20, height: 20)
    }
}

struct ShapeFillControl: View {
    @Bindable var document: MarkupDocument

    var body: some View {
        ViewThatFits(in: .horizontal) {
            options(showTitles: true)
            options(showTitles: false)
        }
        .frame(maxWidth: 218, alignment: .leading)
    }

    private func options(showTitles: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(MarkupFill.allCases, id: \.self) { mode in
                let active = document.shapeFill == mode
                Button { document.shapeFill = mode } label: {
                    HStack(spacing: 4) {
                        Image(systemName: symbol(mode)).font(.system(size: 11, weight: .medium))
                        if showTitles { Text(mode.title).font(.system(size: 12, weight: .medium)) }
                    }
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .padding(.horizontal, 7).frame(height: 24)
                    .background(active ? Color.managerFill : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 6, tint: active ? .white : .managerAccent))
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(mode.title)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }

    private func symbol(_ mode: MarkupFill) -> String {
        let shape = document.tool == .oval ? "circle" : "square"
        switch mode {
        case .outline: return shape
        case .solid: return shape + ".fill"
        case .mosaic: return "square.grid.3x3.fill"
        }
    }
}

struct MarkupSizeControl: View {
    @Bindable var document: MarkupDocument

    var body: some View {
        if document.tool == .text {
            let sizes = MarkupDocument.textSizes
            HStack(spacing: 6) {
                Text(document.tool.sizeTitle).foregroundStyle(.secondary)
                adjust(-1, title: L10n.tr("减小字号", "Decrease font size"))
                // More travel for ordinary sizes while keeping very large labels reachable.
                Slider(value: Binding(
                    get: { sqrt(document.textSize) },
                    set: { document.textSize = ($0 * $0).rounded() }
                ), in: sqrt(sizes.lowerBound)...sqrt(sizes.upperBound))
                .frame(width: 114)
                .accessibilityLabel(document.tool.sizeTitle)
                .accessibilityValue(Text("\(Int(document.textSize))"))
                adjust(1, title: L10n.tr("增大字号", "Increase font size"))
                Text("\(Int(document.textSize))").monospacedDigit().frame(width: 30)
            }
            .font(.callout).fixedSize()
            .help(L10n.tr("字号 6–256，点击 − 或 + 微调", "Font size 6–256. Click − or + to fine-tune."))
        } else if document.usesMosaic {
            slider(MarkupTool.mosaic.sizeTitle, value: $document.tileSize, range: 4...64)
        } else if document.tool.isMarker {
            slider(document.tool.sizeTitle, value: $document.markerSize, range: 10...72)
        } else {
            slider(document.tool.sizeTitle, value: $document.weight, range: 1...12)
        }
    }

    private func adjust(_ step: Double, title: String) -> some View {
        let next = document.textSize + step
        return Button { document.textSize = next } label: {
            Image(systemName: step < 0 ? "minus" : "plus")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 23, height: 23)
                .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 6, tint: .managerAccent))
        .disabled(!MarkupDocument.textSizes.contains(next))
        .help(title)
        .accessibilityLabel(title)
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 7) {
            Text(label).foregroundStyle(.secondary)
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }), in: range)
                .frame(width: 92).accessibilityLabel(label)
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 18)
        }.font(.callout).fixedSize()
    }
}
