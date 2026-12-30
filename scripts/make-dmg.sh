#!/bin/bash
# Packs build/Separ.app into build/Separ.dmg next to a shortcut to Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto build/Separ.app "$stage/Separ.app"
ln -s /Applications "$stage/Applications"
for attempt in 1 2 3; do   # hdiutil is occasionally "busy" on build machines
  hdiutil create -quiet -volname Separ -srcfolder "$stage" -fs HFS+ -format UDZO -ov build/Separ.dmg && break
  [ "$attempt" = 3 ] && exit 1
  sleep 5
done
echo build/Separ.dmg
