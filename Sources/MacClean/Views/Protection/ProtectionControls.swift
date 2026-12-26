import SwiftUI
import MacCleanKit

/// Keep an explicit result count next to the filter, even for an empty match.
struct ProtectionSearch: View {
    @Binding var query: String
    let placeholder: String
    let visible: Int
    let total: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("清空", "Clear", "Очистить"))
            }
            Text("\(visible) / \(total)")
                .monospacedDigit()
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        Divider()
    }
}

struct ProtectionMessage: View {
    let symbol: String
    let text: String
    var loading = false

    var body: some View {
        VStack(spacing: 14) {
            if loading {
                ProgressView().controlSize(.large)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static var noMatches: Self {
        Self(symbol: "magnifyingglass", text: L10n.tr("没有匹配项", "No matches", "Нет совпадений"))
    }
}

struct ProtectionScope<Options: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let options: () -> Options

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    Label(title, systemImage: symbol).fixedSize()
                    Spacer()
                    options().fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label(title, systemImage: symbol)
                    options()
                }
            }
            .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .toolSurface()
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
    }
}
