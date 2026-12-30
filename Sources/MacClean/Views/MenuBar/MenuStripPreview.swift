import SwiftUI
import MacCleanKit

struct MenuStripPreview: View {
    let image: CGImage
    let dragScope: UUID
    @State private var acceptingCard = false
    private let shelf = MenuShelf.shared
    @GestureState private var drag: DragGesture.Value?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay {
                    GeometryReader { proxy in
                        let w = proxy.size.width
                        let h = proxy.size.height
                        ZStack(alignment: .topLeading) {
                            Color.clear
                            if let drag, let from = shelf.previewItem(x: drag.startLocation.x, width: w) {
                                let scale = w / max(1, shelf.stripFrame.width)
                                let x = (from.frame.minX - shelf.stripFrame.minX) * scale
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(from.movable ? Color.cyan : .orange, lineWidth: 2)
                                    .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                                    .frame(width: from.frame.width * scale, height: h)
                                    .offset(x: x)
                                if let slot = shelf.previewDrop(from, x: drag.location.x, width: w) {
                                    let edge = slot.line
                                    Capsule().fill(Color.cyan).frame(width: 3, height: h + 4)
                                        .offset(x: (edge - shelf.stripFrame.minX) * scale - 1.5, y: -2)
                                }
                                if let icon = shelf.thumbnail(from) {
                                    Image(decorative: icon, scale: 1).resizable().scaledToFit().frame(height: h)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .shadow(color: .black.opacity(0.4), radius: 4)
                                        .position(x: drag.location.x, y: h / 2 - 4)
                                }
                            }
                        }
                        .frame(width: w, height: h, alignment: .topLeading)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .local)
                            .updating($drag) { value, state, _ in state = value }
                            .onEnded { value in
                                guard (-14...h+14).contains(value.location.y) else { return }
                                let source = shelf.previewItem(x: value.startLocation.x, width: w)
                                let drop = source.flatMap { shelf.previewDrop($0, x: value.location.x, width: w) }
                                shelf.moveInPreview(source, to: drop)
                            })
                        .onTapGesture(coordinateSpace: .local) { point in shelf.openFromPreview(x: point.x, width: w) }
                        .dropDestination(for: ShelfDrag.self) { cards, point in
                            guard cards.count == 1, let card = cards.first, card.view == dragScope,
                                  let item = shelf.items.first(where: { $0.id == card.id && $0.visible }),
                                  let drop = shelf.previewDrop(item, x: point.x, width: w) else { return false }
                            shelf.moveInPreview(item, to: drop)
                            return true
                        } isTargeted: { acceptingCard = $0 }
                        .overlay {
                            if acceptingCard {
                                RoundedRectangle(cornerRadius: 7).strokeBorder(Color.managerAccent, lineWidth: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                        .allowsHitTesting(shelf.accessible && !shelf.moving)
                    }
                }
                // This is a physical screenshot. Its drag offsets and hit
                // tests use the display's left edge even in an RTL window.
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, maxHeight: 46, alignment: .trailing)
                .padding(4)
                .background(Color.managerMuted.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityLabel(L10n.tr("当前显示器菜单栏实时预览", "Live menu bar on this display"))
            if shelf.accessible {
                Label(shelf.overflow == nil
                      ? L10n.tr("在预览中拖动图标，或将下方卡片拖到预览中的目标位置。", "Drag in the preview, or drop a tile onto the strip.")
                      : L10n.tr("展开双箭头，将普通图标拖到右侧。直接在屏幕顶部拖动时请按住 ⌘。", "Expand the double arrow and drag an app icon to the right. Hold ⌘ when dragging on the actual menu bar."),
                      managerSymbol: "arrow.left.and.right")
                    .font(.caption).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
