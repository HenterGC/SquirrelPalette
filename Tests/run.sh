#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -f "$temp/tests"; rmdir "$temp"' EXIT
swiftc -module-cache-path "${TMPDIR:-/tmp}/palette-modules" -parse-as-library Installer.swift Market.swift Toolkit.swift Config.swift Extensions.swift IceSettings.swift Options.swift Library.swift Tests/ToolkitTests.swift -o "$temp/tests"
"$temp/tests"
