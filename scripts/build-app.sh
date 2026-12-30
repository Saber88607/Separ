#!/bin/bash
# Builds build/Separ.app with an ad-hoc signature. Extra arguments go to swift build,
# e.g. --arch arm64 --arch x86_64 for a universal app (needs full Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product SeparApp "$@"
app=build/Separ.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path "$@")/SeparApp" "$app/Contents/MacOS/Separ"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.separ.app</string>
<key>CFBundleName</key><string>Separ</string>
<key>CFBundleExecutable</key><string>Separ</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --options runtime --sign - "$app"
echo "$app"
