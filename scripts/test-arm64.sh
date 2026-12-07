#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
if [[ $(uname -s) != Darwin || $(sysctl -n hw.optional.arm64) != 1 ]]; then
  echo "This regression suite requires an Apple Silicon Mac." >&2
  exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/spectacle-arm64.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
export TMPDIR="$work/tmp" CLANG_MODULE_CACHE_PATH="$work/modules"
mkdir -p "$TMPDIR"
if [[ -z ${DEVELOPER_DIR:-} && -x /Library/Developer/CommandLineTools/usr/bin/clang ]]; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

app="$work/ARM64Smoke.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp -R "$root/Spectacle/Resources/Window Position Calculations" "$app/Resources/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>ARM64Smoke</string>
  <key>CFBundleIdentifier</key><string>org.spectacle.tests.arm64-smoke</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST

# Keep each upstream calculation and expected rectangle together. Only translate
# the test framework syntax; unsupported assertions must fail compilation.
for spec in "$root"/SpectacleSpecs/Sources/*WindowCalculationSpec.m; do
  printf '#line 1 "%s"\n' "$(basename "$spec")"
  sed -E \
    -e '/^#import |^SpecBegin\(|^SpecEnd$/s/.*//' \
    -e 's/expect\(result\.windowRect\)\.to\.equal\(/CheckRect(result.windowRect, /g' \
    "$spec"
done > "$work/UpstreamLayouts.inc"

sources=(
  SpectacleJavaScriptEnvironment SpectacleWindowAction
  SpectacleWindowPositionCalculationRegistry SpectacleWindowPositionCalculationResult
  SpectacleWindowPositionCalculator SpectacleShortcut SpectacleShortcutKeyBindings
  SpectacleShortcutTranslations SpectacleShortcutUserDefaultsStorage SpectacleShortcutRecorder
)
inputs=()
for source in "${sources[@]}"; do
  inputs+=("$root/Spectacle/Sources/$source.m")
done
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun --sdk macosx clang -arch arm64 -isysroot "$sdk" -fobjc-arc \
  -I"$root/Spectacle/Sources" -I"$work" "${inputs[@]}" "$root/SpectacleSpecs/ARM64Smoke.m" \
  -framework Cocoa -framework Carbon -framework JavaScriptCore -framework CoreGraphics \
  -o "$app/MacOS/ARM64Smoke"
/usr/bin/arch -arm64 "$app/MacOS/ARM64Smoke"
