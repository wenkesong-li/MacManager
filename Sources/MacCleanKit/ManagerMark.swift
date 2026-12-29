import AppKit
import SwiftUI

/// Read our signed resource directly so the main app and its login helper
/// display the same artwork even while the Dock rebuilds its icon cache.
package struct ManagerMark: View {
    private static let icon: NSImage = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) } ?? NSApplication.shared.applicationIconImage ?? NSImage()
    package static let template: NSImage = {
        let image = Bundle.main.url(forResource: "mark", withExtension: "svg")
            .flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "m.circle", accessibilityDescription: MCConstants.appName)
            ?? NSImage()
        image.isTemplate = true
        return image
    }()

    let size: CGFloat

    package init(size: CGFloat) { self.size = size }

    package var body: some View {
        Image(nsImage: Self.icon)
            .resizable()
            .interpolation(.high)
            // Apple's 1024 pt canvas includes 100 pt of transparent padding.
            .frame(width: size * 1024 / 824, height: size * 1024 / 824)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
