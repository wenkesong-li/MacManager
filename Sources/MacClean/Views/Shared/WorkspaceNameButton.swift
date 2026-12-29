import SwiftUI
import MacCleanKit

struct WorkspaceNameButton: View {
    let font: Font
    var settings = false
    @AppStorage(WorkspaceName.key, store: SharedAppState.defaults) private var nickname = ""
    @State private var showEditor = false

    private var title: String {
        WorkspaceName.title(nickname, fallback: L10n.tr("我的 Mac", "My Mac", "Мой Mac"))
    }

    var body: some View {
        Button { showEditor = true } label: {
            HStack(spacing: 5) {
                Text(verbatim: title)
                    .font(font).lineLimit(1).minimumScaleFactor(0.74).truncationMode(.tail)
                Image(systemName: "pencil")
                    .font(.system(size: settings ? 13 : 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.tr("编辑显示昵称", "Edit nickname", "Изменить имя"))
        .accessibilityValue(title)
        .help(title + " · " + L10n.tr("编辑显示昵称", "Edit nickname", "Изменить имя"))
        .popover(isPresented: $showEditor) {
            NicknameEditor(draft: nickname) { name in
                nickname = WorkspaceName.normalized(name)
                showEditor = false
            }
        }
    }
}

private struct NicknameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: String
    let save: (String) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L10n.tr("显示昵称", "Display nickname", "Отображаемое имя"), systemImage: "character.cursor.ibeam")
                .font(.headline)
            TextField(L10n.tr("我的 Mac", "My Mac", "Мой Mac"), text: $draft)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .focused($focused)
            Text(L10n.tr("同步显示在首页和 M 面板。留空可恢复默认，电脑名称不变。",
                         "Shown on Home and in the M panel. Leave blank to reset. Your computer name stays unchanged.",
                         "Отображается на главной и в панели M. Оставьте пустым для сброса. Имя компьютера не изменится."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.tr("恢复默认", "Reset", "Сбросить")) { draft = ""; focused = true }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(draft.isEmpty)
                Spacer()
                Button(L10n.tr("取消", "Cancel", "Отмена")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button(L10n.tr("保存", "Save", "Сохранить")) { save(draft) }
                    .keyboardShortcut(.defaultAction).buttonStyle(ToolActionStyle(.primary, compact: true))
            }
        }
        .padding(17).frame(width: 327)
        .onAppear { focused = true }
    }
}
