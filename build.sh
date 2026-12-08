#!/bin/bash
# Builds and installs ~/Applications/Claude Notify.app (the banner sender for ~/.claude/hooks/notify.sh).
# Rerun after editing src/. Recolour a kind in src/icons.swift.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$HOME/Applications/Claude Notify.app"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

swift "$here/src/icons.swift" "$work"
iconutil -c icns "$work/AppIcon.iconset" -o "$work/AppIcon.icns"
swiftc -O -o "$work/claude-notify" "$here/src/main.swift"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$work/claude-notify" "$app/Contents/MacOS/"
cp "$work/AppIcon.icns" "$work"/kind-*.png "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.claude-notify</string>
  <key>CFBundleName</key><string>Claude Notify</string>
  <key>CFBundleDisplayName</key><string>Claude Notify</string>
  <key>CFBundleExecutable</key><string>claude-notify</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Clicking a notification brings the Terminal tab of the Claude Code session that sent it to the front.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
# Register with LaunchServices, so a click on a banner can relaunch the app.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
echo "installed: $app"
