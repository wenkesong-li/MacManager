#!/usr/bin/env python3
"""Build native macOS permission, Services, login item, Dock and Finder strings."""
import json
import re
from collections import Counter
from xml.etree import ElementTree
from pathlib import Path
import plistlib
import shutil
import sys

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Resources" / "SystemLocalization.json"
ICONS = ROOT / "Resources" / "Lucide" / "icons"
# Native bundles discover languages from .lproj. Listing the same languages
# in CFBundleLocalizations duplicates each entry in Bundle.localizations.
LOCALES = set("ar de en es fa fr hi id it ja ko nl pl pt-BR ru sv th tr vi zh-Hans zh-Hant".split())
PERMISSIONS = ("NSAppleEventsUsageDescription", "NSScreenCaptureUsageDescription",
               "NSMicrophoneUsageDescription", "NSDesktopFolderUsageDescription")
FINDER_ICONS = ("columns-2", "settings-2", "archive", "link", "copy",
                "text-cursor-input", "square-terminal", "terminal", "file-plus-2",
                "file-text", "table-2", "braces", "app-window")


def strings(resources, locale, table, values):
    directory = resources / f"{locale}.lproj"
    directory.mkdir(parents=True, exist_ok=True)
    lines = [f'{json.dumps(k, ensure_ascii=False)} = {json.dumps(v, ensure_ascii=False)};\n'
             for k, v in values.items()]
    (directory / f"{table}.strings").write_text("".join(lines), encoding="utf-8")


def package_interface(resources):
    """Validate offline tables before signing, including repeated parameters."""
    catalogs = ROOT / "Resources" / "Translations"
    # English and Simplified Chinese are the two call-site languages.
    expected = LOCALES - {"en", "zh-Hans"}
    if {p.stem for p in catalogs.glob("*.json")} != expected:
        raise ValueError("Interface languages differ from the native language list")
    signature = re.compile(r"\{[\w]+\}|%ld")
    keys = None
    for language in sorted(expected):
        rows = json.loads((catalogs / f"{language}.json").read_text(encoding="utf-8"))
        if not rows or keys is not None and rows.keys() != keys:
            raise ValueError(f"Inconsistent interface keys for {language}")
        keys = rows.keys()
        for key, text in rows.items():
            if not text.strip() or Counter(signature.findall(key)) != Counter(signature.findall(text)):
                raise ValueError(f"Invalid parameters in {language}: {key}")
            if "%ld" in key and "%" in text.replace("%ld", ""):
                raise ValueError(f"Unexpected format specifier in {language}: {key}")
    artwork = ICONS.parent
    symbols = json.loads((artwork / "symbols.json").read_text(encoding="utf-8"))
    names = set(symbols.values()) | set(FINDER_ICONS)
    for source in ("MacCleanKit/ToolGlyph.swift", "MacClean/Views/SmartScan/HomePinnedTools.swift"):
        code = (ROOT / "Sources" / source).read_text(encoding="utf-8")
        names.update(re.findall(r'(?:ManagerGlyph\(|case \.\w+: )"([a-z0-9-]+)"', code))
    for name in names:
        if not re.fullmatch("[a-z0-9-]+", name):
            raise ValueError(f"Invalid icon name {name}")
        svg = ElementTree.parse(ICONS / f"{name}.svg").getroot()
        if svg.get("viewBox") != "0 0 24 24" or not len(svg):
            raise ValueError(f"Invalid vector for {name}")
    for folder in (catalogs, artwork):
        target = resources / folder.name
        target.mkdir(parents=True, exist_ok=True)
        for file in folder.rglob("*"):
            if file.is_file() and file.suffix in (".json", ".svg"):
                dest = target / file.relative_to(folder)
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(file, dest)
    print(f"  → {len(keys)} interface messages, {len(expected)} offline tables, {len(names)} vectors")


def main(bundle):
    catalog = json.loads(SOURCE.read_text(encoding="utf-8"))
    contents = bundle / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    service = info["NSServices"][0]["NSMenuItem"]["default"]
    if set(catalog) != LOCALES:
        raise ValueError(f"Unexpected or missing locales in {SOURCE.name}: {set(catalog) ^ LOCALES}")

    app = contents / "Resources"
    launcher = contents / "Helpers/MacManagerBrowser.app/Contents/Resources"
    menu = contents / "Library/LoginItems/MacManagerMenu.app/Contents/Resources"
    extension = contents / "PlugIns/MacManagerFinder.appex/Contents/Resources"
    for locale, row in catalog.items():
        if row.keys() != catalog["en"].keys() or row["finder"].keys() != catalog["en"]["finder"].keys():
            raise ValueError(f"Incomplete system localization for {locale}")
        if not all(row.values()) or not all(row["finder"].values()):
            raise ValueError(f"Empty system localization for {locale}")
        for key in ("open", "template"):
            if row["finder"][key].count("{name}") != 1:
                raise ValueError(f"Expected a single name in {locale}/{key}")
        permissions = {k: row[k] for k in PERMISSIONS}
        permissions["Image"] = row["Image"]
        strings(app, locale, "InfoPlist", permissions)
        strings(app, locale, "ServicesMenu", {service: "Mac Manager · " + row["browser"]})
        for target, name in [(launcher, row["browser"]), (menu, row["menu"])]:
            strings(target, locale, "InfoPlist", {"CFBundleName": name, "CFBundleDisplayName": name})
        # System Services workflows are generated in the main app, while
        # Finder Sync renders independently in the extension process.
        for target in (app, extension):
            strings(target, locale, "FinderActions", row["finder"])

    package_interface(app)
    for target in (launcher, extension):
        shutil.copyfile(ICONS.parent / "LICENSE", target / "Lucide.txt")

    # Finder runs the signed extension out of process, without access to the
    # app's resource bundle. Copy only the icons used by the contextual menu.
    shutil.copyfile(ROOT / "assets/mark.svg", extension / "mark.svg")
    for name in FINDER_ICONS:
        shutil.copyfile(ICONS / f"{name}.svg", extension / f"{name}.svg")
    shutil.copyfile(ICONS / "columns-2.svg", launcher / "columns-2.svg")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
