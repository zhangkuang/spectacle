#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root=$(pwd -P)
release="$root/build/Release"
deployment_target=11.0
mkdir -p "$release"
stage=$(mktemp -d "$root/build/.arm64.XXXXXX")
trap 'rm -rf "$stage"' EXIT

/usr/bin/xcodebuild -version
/usr/bin/xcodebuild -project Spectacle.xcodeproj -scheme Spectacle \
  -configuration Release -sdk macosx -destination 'generic/platform=macOS' \
  -derivedDataPath "$stage/DerivedData" CONFIGURATION_BUILD_DIR="$stage/products" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET="$deployment_target" \
  CODE_SIGN_IDENTITY=- build

app="$stage/products/Spectacle.app"
resources="$app/Contents/Resources"
for resource in Base.lproj/Spectacle.nib Base.lproj/SpectaclePreferencesWindow.nib Assets.car Spectacle.icns; do
  if [[ ! -s "$resources/$resource" ]]; then
    echo "Missing compiled resource: $resource" >&2
    exit 1
  fi
done
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
archs=$(/usr/bin/xcrun lipo -archs "$app/Contents/MacOS/Spectacle")
if [[ "$archs" != arm64 ]]; then
  echo "Expected arm64, found: $archs" >&2
  exit 1
fi
binary_target=$(/usr/bin/xcrun vtool -show-build "$app/Contents/MacOS/Spectacle" | awk '$1 == "minos" { print $2 }')
bundle_target=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$app/Contents/Info.plist")
if [[ "$binary_target" != "$deployment_target" || "$bundle_target" != "$deployment_target" ]]; then
  echo "Expected macOS $deployment_target, found binary $binary_target and bundle $bundle_target" >&2
  exit 1
fi

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
zip_name="Spectacle-$version-arm64.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$zip_name"
if [[ -e "$release/Spectacle.app" ]]; then
  mv "$release/Spectacle.app" "$stage/previous.app"
fi
mv "$app" "$release/Spectacle.app"
mv -f "$stage/$zip_name" "$release/$zip_name"
printf 'Built %s\n' "$release/Spectacle.app" "$release/$zip_name"
