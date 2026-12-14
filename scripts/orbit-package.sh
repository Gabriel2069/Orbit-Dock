#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=1.1.2
mkdir -p build
xcodebuild -project DockDoor.xcodeproj -scheme DockDoor -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData \
  -clonedSourcePackagesDirPath build/SourcePackages \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES \
  COMPILER_INDEX_STORE_ENABLE=NO build
APP="build/Orbit Dock.app"
rm -rf "$APP"
ditto "build/DerivedData/Build/Products/Release/DockDoor.app" "$APP"
# Verify the exact shipped app and resource identities before packaging.
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")" = com.gabriel2069.orbitdock
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION"
test -f "$APP/Contents/Resources/orbit-update.sh"
test -d "$APP/Contents/Resources/pt-BR.lproj"
# Free ad-hoc distribution has no Developer ID Team ID. Keep hardened runtime
# and grant only the library-validation exception to the main app.
ENTITLEMENTS="$PWD/build/orbit-distribution.entitlements"
cp DockDoor/DockDoor.entitlements "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.cs.disable-library-validation bool true' "$ENTITLEMENTS"
# Re-sign embedded Mach-O code inside-out, then seal the main bundle.
# Do not propagate the main app's entitlements into frameworks.
if [[ -d "$APP/Contents/Frameworks" ]]; then
  while IFS= read -r -d '' binary; do
    if file -b "$binary" | grep -q 'Mach-O'; then
      codesign --force --sign - "$binary"
    fi
  done < <(find "$APP/Contents/Frameworks" -type f -print0)
  while IFS= read -r -d '' bundle; do
    codesign --force --sign - "$bundle"
  done < <(find "$APP/Contents/Frameworks" -depth -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.appex' \) -print0)
fi
codesign --force --sign - --options runtime --entitlements "$ENTITLEMENTS" "$APP"
verify_app() {
  local candidate="$1"
  codesign --verify --deep --strict "$candidate"
  local actual="$PWD/build/actual-entitlements.plist"
  codesign -d --entitlements :- "$candidate" > "$actual"
  test "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.cs.disable-library-validation' "$actual")" = true
  codesign -dv --verbose=4 "$candidate" 2>&1 | grep 'flags=.*runtime'
  "$candidate/Contents/MacOS/DockDoor" --orbit-launch-smoke-test
}
verify_app "$APP"
lipo "$APP/Contents/MacOS/DockDoor" -verify_arch arm64
# Reject stale updater linkage and exercise dyld on the actual signed binary.
if otool -L "$APP/Contents/MacOS/DockDoor" | grep -qi Sparkle; then
  echo "Unexpected Sparkle linkage" >&2
  exit 1
fi
test ! -e "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf build/dmg
mkdir -p build/dmg
ditto "$APP" "build/dmg/Orbit Dock.app"
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Orbit Dock $VERSION" -srcfolder build/dmg -ov -format UDZO "build/OrbitDock-$VERSION.dmg"
hdiutil verify "build/OrbitDock-$VERSION.dmg"
MOUNT="$(mktemp -d)"
cleanup_mount() { hdiutil detach "$MOUNT" >/dev/null 2>&1 || true; rmdir "$MOUNT" 2>/dev/null || true; }
trap cleanup_mount EXIT
hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT" "build/OrbitDock-$VERSION.dmg"
verify_app "$MOUNT/Orbit Dock.app"
hdiutil detach "$MOUNT"
rmdir "$MOUNT"
trap - EXIT
ditto -c -k --keepParent "$APP" "build/OrbitDock-$VERSION.zip"
ZIPCHECK="$(mktemp -d)"
trap 'rm -rf "$ZIPCHECK"' EXIT
ditto -x -k "build/OrbitDock-$VERSION.zip" "$ZIPCHECK"
verify_app "$ZIPCHECK/Orbit Dock.app"
rm -rf "$ZIPCHECK"
trap - EXIT
(cd build && shasum -a 256 "OrbitDock-$VERSION.dmg" "OrbitDock-$VERSION.zip" > SHA256SUMS.txt)
