#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="${1:-鼠须管设置 5.app}/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
if [ -f predict.db ]; then cp predict.db "$app/Resources/"; fi
cp palette_pass.lua palette_tools.lua Credits.txt Catalog.json Palette.icns "$app/Resources/"
swiftc -module-cache-path "${TMPDIR:-/tmp}/palette-modules" -target arm64-apple-macosx14.0 -parse-as-library Installer.swift SetupView.swift Market.swift MarketView.swift Toolkit.swift Studio.swift Extensions.swift ExtensionPane.swift IceSettings.swift IcePane.swift Library.swift Gallery.swift Config.swift Options.swift Extras.swift Panel.swift -o "$app/MacOS/Palette"
codesign --force --sign - "$app/.."
