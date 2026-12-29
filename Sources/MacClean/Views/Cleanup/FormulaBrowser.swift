import MacCleanKit
import SwiftUI

struct FormulaBrowser: View {
    @Environment(\.dismiss) private var dismiss
    @State private var center = DeploymentCenter.shared
    @State private var query = ""
    @State private var choice: String?
    private var matches: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = center.formulae.filter { term.isEmpty || $0.localizedCaseInsensitiveContains(term) }
        if !term.isEmpty && items.contains(term) { return [term] + items.filter { $0 != term } }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.tr("Homebrew 软件库", "Homebrew catalog")).font(.title2.bold())
                Spacer()
                Button(L10n.tr("返回", "Back")) { dismiss() }.buttonStyle(ToolActionStyle(.secondary))
                    .keyboardShortcut(.cancelAction)
            }
            ToolSearchField(L10n.tr("查找软件，例如 ffmpeg、nginx、git", "Find formulae, e.g. ffmpeg, nginx, git"), text: $query)
            if center.scanning { ProgressView().controlSize(.small) }
            if !center.brewAvailable {
                Link(L10n.tr("查看 Homebrew 安装说明", "Homebrew installation instructions"), destination: URL(string: "https://brew.sh/")!)
            } else if let error = center.error { Text(error).foregroundStyle(.orange) }
            let results = matches
            if results.isEmpty && !center.scanning {
                ContentUnavailableView.search(text: query)
            }
            DirectionalScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(results, id: \.self) { name in
                        let installed = center.installed.contains(name)
                        Button { choice = name } label: {
                            HStack {
                                Image(systemName: installed ? "checkmark.circle.fill" : "shippingbox")
                                Text(name).font(.body.monospaced())
                                Spacer()
                                Text(installed ? L10n.tr("已安装", "Installed") : L10n.tr("查看安装", "Review"))
                            }
                            .padding(10)
                            .background(Color.managerAccent.opacity(choice == name ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
                        .accessibilityAddTraits(choice == name ? .isSelected : [])
                        .disabled(installed || center.busy || center.scanning || !center.brewAvailable)
                    }
                }
            }.frame(maxWidth: .infinity).toolSurface()
            if let choice, results.contains(choice), !center.installed.contains(choice), center.brewAvailable {
                HStack {
                    Text("brew install " + choice).font(.body.monospaced()).textSelection(.enabled)
                    Spacer()
                    Button(L10n.tr("确认安装", "Confirm install")) {
                        center.install(formula: choice)
                        if center.busy { dismiss() }
                    }.buttonStyle(ToolActionStyle(.primary)).disabled(center.busy || center.scanning)
                }
            } else {
                Text(L10n.tr("匹配 \(results.count) 个配方。安装会同时下载所需依赖。",
                            "\(results.count) formulae. Installation includes required dependencies."))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20).frame(width: 570, height: 420)
        .onChange(of: query) { choice = nil }
    }
}
