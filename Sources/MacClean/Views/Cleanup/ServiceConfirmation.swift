import AppKit
import SwiftUI
import MacCleanKit

/// Shared by the menu-bar controller and the application window. Opening
/// the dialog has no effect on a service or its saved startup settings.
@MainActor
final class ServiceConfirmation: NSPanel {
    enum Response { case cancel, once, remember }

    private static var presented: ServiceConfirmation?
    private var decision: CheckedContinuation<Response, Never>?

    static func show(_ item: DeveloperRuntime, action: DeveloperControl.Action, details: LocalDeveloperServices.LaunchDetails,
                     note: String, formula: String?, canRemember: Bool, owner: NSWindow?) async -> Response {
        guard presented == nil, owner?.isVisible != false, !Task.isCancelled else { return .cancel }
        let dialog = ServiceConfirmation(contentRect: .zero, styleMask: .borderless,
                                         backing: .buffered, defer: false)
        dialog.title = action.title + " · " + item.name
        dialog.backgroundColor = .clear
        dialog.isOpaque = false
        dialog.hasShadow = true
        dialog.isMovableByWindowBackground = true
        dialog.isReleasedWhenClosed = false
        dialog.isRestorable = false
        dialog.hidesOnDeactivate = false
        dialog.animationBehavior = .alertPanel
        dialog.level = .modalPanel
        let content = ServiceActionCard(item: item, action: action, details: details, note: note,
                                        formula: formula, canRemember: canRemember) { [weak dialog] result in
            dialog?.finish(result)
        }
        // Size the borderless panel ourselves. NSHostingView's default sizing
        // constraints otherwise feed the panel size back into SwiftUI layout.
        let hosting = NSHostingView(rootView: content.onGeometryChange(for: CGFloat.self) {
            ceil($0.size.height)
        } action: { [weak dialog] height in
            // A disclosure or a long translation can change the ideal height.
            // Never change an AppKit frame from inside its own layout pass.
            DispatchQueue.main.async { [weak dialog] in
                guard let dialog, dialog.decision != nil, height.isFinite, height > 0,
                      abs(dialog.frame.height - height) >= 1 else { return }
                dialog.setContentSize(NSSize(width: dialog.frame.width, height: height))
            }
        })
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        let size = hosting.fittingSize
        dialog.contentView = hosting
        dialog.setContentSize(size)
        dialog.center()
        // A menu-bar action has no parent. Keep one panel alive until the user
        // decides, without a nested application-wide run loop.
        presented = dialog
        return await withCheckedContinuation { continuation in
            dialog.decision = continuation
            if let owner {
                NotificationCenter.default.addObserver(dialog, selector: #selector(ServiceConfirmation.ownerClosed(_:)),
                                                       name: NSWindow.willCloseNotification, object: owner)
            }
            NSApp.activate(ignoringOtherApps: true)
            dialog.makeKeyAndOrderFront(nil)
        }
    }

    private func finish(_ result: Response) {
        guard let decision else { return }
        self.decision = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
        Self.presented = nil
        orderOut(nil)
        decision.resume(returning: result)
    }

    @objc private func ownerClosed(_ note: Notification) { finish(.cancel) }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { finish(.cancel) }
    override func performClose(_ sender: Any?) { finish(.cancel) }
    override func close() {
        finish(.cancel)
        super.close()
    }
}

private struct ServiceActionCard: View {
    let item: DeveloperRuntime
    let action: DeveloperControl.Action
    let details: LocalDeveloperServices.LaunchDetails
    let note: String
    let formula: String?
    let canRemember: Bool
    let respond: (ServiceConfirmation.Response) -> Void
    @State private var remember = false

    private var symbol: String {
        switch action {
        case .start: "play.fill"
        case .restart: "arrow.clockwise"
        case .stop: "stop.fill"
        case .enableLogin: "power"
        case .disableLogin: "power.circle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 15) {
                DeveloperServiceIcon(name: item.name, size: 48)
                    .frame(width: 66, height: 66)
                    .background(Color.managerPanel, in: RoundedRectangle(cornerRadius: 19))
                    .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Color.primary.opacity(0.07)))
                VStack(alignment: .leading, spacing: 5) {
                    Text(action.title + " · " + item.name)
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Text([item.version, formula.map { "Homebrew · " + $0 } ?? item.source]
                        .compactMap { $0 }.joined(separator: "   ·   "))
                        .foregroundStyle(Color.managerMuted).font(.callout)
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 11) {
                if let summary = details.summary {
                    Text(summary).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    Divider()
                }
                pathRow(details.path, symbol: details.configuration == nil ? "folder" : "terminal")
                if let configuration = details.configuration { pathRow(configuration, symbol: "doc.text") }
                if let endpoint = details.endpoint {
                    Divider()
                    HStack {
                        address("API", port: endpoint.api, symbol: "network")
                        Spacer()
                        address(L10n.tr("控制台", "Console"), port: endpoint.console, symbol: "globe")
                    }
                }
                if !details.arguments.isEmpty {
                    Divider()
                    DisclosureGroup(L10n.tr("启动参数", "Launch arguments")) {
                        ScrollView {
                            Text(verbatim: details.arguments.joined(separator: "\n"))
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(height: 90)
                    }.font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .toolSurface()
            Label(note, managerSymbol: "info.circle")
                .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            if canRemember {
                Toggle(isOn: $remember) {
                    Text(L10n.tr("下次启动此服务时不再询问", "Remember this service for future starts"))
                        .font(.body.weight(.medium))
                }.toggleStyle(.checkbox).accessibilityIdentifier("service.remember")
                Text(L10n.tr("更换程序或主配置后重新确认。可在「环境与部署」恢复提示。",
                             "Changes to the executable or main configuration require confirmation. Reset in Environments."))
                    .font(.caption).foregroundStyle(Color.managerMuted)
                    .padding(.leading, 20).padding(.top, -12).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { respond(.cancel) }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button { respond(remember ? .remember : .once) } label: {
                    Label(action.title, managerSymbol: symbol).frame(minWidth: 72)
                }
                .accessibilityLabel(action.title)
                .buttonStyle(ToolActionStyle(action == .stop || action == .disableLogin ? .destructive : .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(23)
        .frame(width: 490)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            Color.managerCanvas
            LinearGradient(colors: [Color.managerAccent.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .center)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .tint(Color.managerAccent)
    }

    private func pathRow(_ path: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            ManagerSymbol(symbol).frame(width: 16).foregroundStyle(Color.managerMuted).accessibilityHidden(true)
            Text(verbatim: path).font(.system(size: 11.5, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    private func address(_ title: String, port: Int, symbol: String) -> some View {
        Label(title + "  127.0.0.1:" + String(port), managerSymbol: symbol)
            .font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(Color.managerAccent)
            .textSelection(.enabled)
    }
}
