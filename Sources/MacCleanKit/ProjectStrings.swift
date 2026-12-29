/// Localized labels for Settings and the optional post-clean guide.
public enum ProjectStrings {
    public static var author: String { L10n.tr("作者", "Author") + " · " + MCConstants.authorName }
    public static var authorProjects: String { L10n.tr("作者仓库", "Author’s repositories") }
    public static var repository: String { L10n.tr("软件仓库", "Project repository") }

    public static var guide: String {
        L10n.tr("使用指南", "User guide", "Руководство пользователя")
    }

    public static var guideCaption: String {
        L10n.tr("了解 Mac Manager 的功能和设置", "Explore Mac Manager features and settings", "Функции и настройки Mac Manager")
    }

    public static var license: String {
        L10n.tr("许可与声明", "Licenses and notices", "Лицензии и уведомления")
    }

    public static var cleanTip: String {
        L10n.tr("移入废纸篓的文件可从清理历史恢复。清空废纸篓前，请确认不再需要这些文件。",
                "You can restore files moved to the Trash from Cleanup History. Check them before emptying the Trash.",
                "Вы можете восстановить файлы из Корзины через историю очистки. Проверьте их перед очисткой Корзины.")
    }
}
