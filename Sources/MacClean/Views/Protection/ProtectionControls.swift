import SwiftUI
import MacCleanKit

/// Keep an explicit result count next to the filter, even for an empty match.
struct ProtectionSearch: View {
    @Binding var query: String
    let placeholder: String
    let visible: Int
    let total: Int

    var body: some View {
        CatalogSearch(query: $query, placeholder: placeholder, visible: visible, total: total) {
            EmptyView()
        }
    }
}

/// Reserve room for clearing the field so the list never jumps while typing.
struct CatalogSearch<Options: View>: View {
    @Binding var query: String
    let placeholder: String
    let visible: Int
    let total: Int
    @ViewBuilder let options: () -> Options

    var body: some View {
        VStack(spacing: 0) {
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 232) {
                HStack(spacing: 10) {
                    ToolSearchField(placeholder, text: $query)
                        .frame(minWidth: 160)
                    Text("\(visible) / \(total)")
                        .monospacedDigit().font(.callout.weight(.medium))
                        .foregroundStyle(Color.managerMuted).fixedSize()
                }
                options()
            }
            .padding(.horizontal, 13).padding(.vertical, 10)
            Divider()
        }
    }
}

struct CatalogNoMatches: View {
    let reset: () -> Void
    var body: some View {
        FitOrScroll {
            VStack(spacing: 12) {
                ManagerSymbol("magnifyingglass")
                    .font(.title2.weight(.medium)).foregroundStyle(Color.managerAccent)
                    .frame(width: 46, height: 46)
                    .background(Color.managerAccent.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
                Text(L10n.tr("没有匹配项", "No matches", "Нет совпадений")).font(.headline)
                    .multilineTextAlignment(.center)
                Button(L10n.tr("清除筛选", "Clear filters"), action: reset)
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }.padding(16)
        }
        .frame(minHeight: 140)
    }
}

struct ProtectionMessage: View {
    let symbol: String
    let text: String
    var loading = false

    var body: some View {
        Group {
            if loading {
                CatalogActivity(text)
            } else {
                VStack(spacing: 14) {
                    ManagerSymbol(symbol)
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Color.managerMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .taskStage(loading)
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
                    Label(title, managerSymbol: symbol).fixedSize()
                    Spacer()
                    options().fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label(title, managerSymbol: symbol)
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
