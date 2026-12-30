#!/bin/bash
# Extract exact notices from the same dependency checkouts used to build the app.
set -euo pipefail
resources="$1"
test -d "$resources"
mkdir -p "$resources/Licenses"
install -m 644 LICENSE "$resources/LICENSE"
install -m 644 Resources/Lucide/LICENSE "$resources/Licenses/Lucide.txt"
for package in GRDB.swift Sparkle; do
    sourceFile=".build/checkouts/$package/LICENSE"
    if [[ ! -s "$sourceFile" ]]; then
        echo "Cannot package $package without $sourceFile" >&2
        exit 1
    fi
    install -m 644 "$sourceFile" "$resources/Licenses/$package.txt"
done
for notice in LICENSE PaddleOCR/LICENSE PaddleOCR/NOTICE; do
    test -s "$resources/$notice" || { echo "Missing $notice" >&2; exit 1; }
done
# Avoid silently dropping attribution if a new dependency is added to the lockfile.
python3 - "$resources/Licenses" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
pins = json.loads(pathlib.Path('Package.resolved').read_text())['pins']
versions = {p['identity']:p['state']['version'] for p in pins}
if versions.keys() != {'grdb.swift', 'sparkle'}:
    raise SystemExit("Review package-licenses.sh and the in-app notices for the changed dependencies.")
(root / 'Versions.json').write_text(json.dumps(versions, sort_keys=True) + '\n')
PY
