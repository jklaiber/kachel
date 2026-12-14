#!/bin/bash
# Put build/Kachel.app (from scripts/bundle.sh) into a disk image with a link
# to Applications to drag it to: build/Kachel.dmg. The name has no version, so
# releases/latest/download/Kachel.dmg is always the latest.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -d build/Kachel.app ]] || { echo "error: no build/Kachel.app, run ./scripts/bundle.sh first" >&2; exit 1; }
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto build/Kachel.app "$STAGE/Kachel.app"
ln -s /Applications "$STAGE/Applications"

# hdiutil sometimes finds its own volume busy on CI: try again.
for try in 1 2 3; do
    if hdiutil create -quiet -volname Kachel -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/Kachel.dmg; then
        hdiutil verify -quiet build/Kachel.dmg
        echo "Built build/Kachel.dmg"
        exit 0
    fi
    echo "hdiutil failed (try $try)" >&2
    sleep 5
done
exit 1
