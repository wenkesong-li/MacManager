#!/bin/bash
# Run after build-dmg.sh. Pass release notes, then up to three previous
# published DMGs (original assets, never rebuilt). Upload only the output files.
set +x
set -euo pipefail
source "$(dirname "$0")/macmanager-channel.sh"
NOTES="${1:?Usage: prepare-signed-update.sh notes.md [previous.dmg ...]}"
shift
[[ -s "$NOTES" && $# -le 3 ]] || { echo "Expected release notes and up to three old DMGs"; exit 1; }
VERSION=$(tr -d '[:space:]' < VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
export SPARKLE_TARGET_VERSION="$VERSION"
PREFIX="https://github.com/wenkesong-li/MacManager/releases/download/v$VERSION/"
NAME="MacManager-$VERSION"
DIR=$(mktemp -d "$PWD/.build/signed-update.XXXXXX")
WORK="$DIR/archives"
mkdir "$WORK"
cp -p ".build/$NAME.dmg" "$WORK/"
cp "$NOTES" "$WORK/$NAME.md"
for OLD in "$@"; do
    BASE=$(basename "$OLD")
    [[ "$BASE" =~ ^MacManager-[0-9]+\.[0-9]+\.[0-9]+\.dmg$ && ! -e "$WORK/$BASE" ]] || exit 1
    cp -p "$OLD" "$WORK/"
done
bash "$(dirname "$0")/generate-update-feed.sh" "$WORK" "$PREFIX"
# Fail closed if Sparkle silently omitted a requested patch or included an
# unrelated archive. Keep generated notes and previous DMGs out of the release.
python3 - "$WORK" "$VERSION" "$@" <<'PY'
import pathlib, shutil, sys, urllib.parse, xml.etree.ElementTree as ET
work, version = pathlib.Path(sys.argv[1]), sys.argv[2]
sources = {pathlib.Path(f).stem.split("-")[-1] for f in sys.argv[3:]}
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
feed = work / "appcast.xml"
item, = ET.parse(feed).findall("./channel/item")
deltas = item.findall(f"{ns}deltas/enclosure")
if item.findtext(ns + "version") != version or {e.get(ns + "deltaFrom") for e in deltas} != sources:
    sys.exit("Unexpected release or missing delta. Check the build numbers and previous DMGs.")
names = [urllib.parse.urlsplit(e.attrib["url"]).path.split("/")[-1] for e in [item.find("enclosure"), *deltas]]
if names[0] != f"MacManager-{version}.dmg" or any("%" in name for name in names):
    sys.exit("Unexpected archive name for GitHub Releases")
out = work.parent / "release"
out.mkdir()
for name in ["appcast.xml", *names]:
    shutil.copy2(work / name, out / name)
print(out)
PY
