#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=1.2.9
mkdir -p build
# Test the portable dependency gate before spending time on the macOS build.
printf 'DockDoor:\n\t/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit (compatibility version 1.0.0)\n\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0)\n\t@rpath/libswift_Concurrency.dylib (compatibility version 1.0.0)\n' | awk -f scripts/verify-ui-dependencies.awk
for dependency in '@rpath/MediaRemoteAdapter.framework/MediaRemoteAdapter' '@rpath/libswiftFake/evil.dylib' '/tmp/evil.dylib'; do
  if printf 'DockDoor:\n\t%s (compatibility version 1.0.0)\n' "$dependency" | awk -f scripts/verify-ui-dependencies.awk; then
    echo "Dependency gate accepted a forbidden test fixture" >&2
    exit 1
  fi
done
if printf 'DockDoor:\n' | awk -f scripts/verify-ui-dependencies.awk; then
  echo "Dependency gate accepted empty input" >&2
  exit 1
fi
# Regenerate every fallback AppIcon raster before compiling the asset catalog.
swift scripts/render-dock-icon.swift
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
# The dynamic bridge is never linked into the UI process. Build only its C
# component from the exact previously locked revision; keep the Perl protocol.
MEDIA_REV=5b6afde3f501a3da567e23bf7f23d562938a1809
MEDIA_SOURCE="$PWD/build/MediaBridgeSource"
rm -rf "$MEDIA_SOURCE"
git init -q "$MEDIA_SOURCE"
git -C "$MEDIA_SOURCE" remote add origin https://github.com/ejbills/mediaremote-adapter.git
git -C "$MEDIA_SOURCE" fetch --depth=1 origin "$MEDIA_REV"
git -C "$MEDIA_SOURCE" checkout --detach FETCH_HEAD
test "$(git -C "$MEDIA_SOURCE" rev-parse HEAD)" = "$MEDIA_REV"
C_SOURCE="$MEDIA_SOURCE/Sources/CIMediaRemote"
HELPER="$APP/Contents/Helpers/OrbitMediaBridge.dylib"
SCRIPT="$APP/Contents/Resources/orbit-media.pl"
mkdir -p "$APP/Contents/Helpers"
xcrun clang -dynamiclib -arch arm64 -mmacosx-version-min=13.0 -O2 -fobjc-arc -fblocks \
  -I "$C_SOURCE/include" "$C_SOURCE/MediaRemote.m" "$C_SOURCE/MediaRemoteAdapter.m" \
  "$C_SOURCE/MediaRemoteAdapterKeys.m" -framework Foundation -framework AppKit \
  -framework CoreFoundation -Wl,-install_name,@rpath/OrbitMediaBridge.dylib -o "$HELPER"
cp "$MEDIA_SOURCE/Sources/MediaRemoteAdapter/Resources/run.pl" "$SCRIPT"
cp licenses/mediaremote-adapter-BSD-3-Clause.txt "$APP/Contents/Resources/"
cp licenses/TopPin-MIT.txt "$APP/Contents/Resources/"
codesign --force --sign - "$HELPER"
sha() { shasum -a 256 "$1" | awk '{print $1}'; }
PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :OrbitMediaBridgeSHA256 string $(sha "$HELPER")" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :OrbitMediaScriptSHA256 string $(sha "$SCRIPT")" "$PLIST"
# Keep hardened runtime AND library validation, with no runtime exceptions.
codesign --force --sign - --options runtime --entitlements DockDoor/DockDoor.entitlements "$APP"
verify_app() {
  local candidate="$1"
  local actual="$PWD/build/actual-entitlements.plist"
  local helper="$candidate/Contents/Helpers/OrbitMediaBridge.dylib"
  local script="$candidate/Contents/Resources/orbit-media.pl"
  codesign --verify --deep --strict "$candidate"
  codesign --verify --strict "$helper"
  codesign -d --entitlements :- "$candidate" > "$actual"
  if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.cs.disable-library-validation' "$actual" >/dev/null 2>&1; then
    echo "Forbidden library-validation exception" >&2
    exit 1
  fi
  codesign -dv --verbose=4 "$candidate" 2>&1 | grep 'flags=.*runtime'
  # Fail closed if the UI executable links any non-system dynamic code.
  otool -L "$candidate/Contents/MacOS/DockDoor" | awk -f scripts/verify-ui-dependencies.awk
  test "$(sha "$helper")" = "$(/usr/libexec/PlistBuddy -c 'Print :OrbitMediaBridgeSHA256' "$candidate/Contents/Info.plist")"
  test "$(sha "$script")" = "$(/usr/libexec/PlistBuddy -c 'Print :OrbitMediaScriptSHA256' "$candidate/Contents/Info.plist")"
  # Verify the system Perl process, not the privileged UI, can load the bridge.
  /usr/bin/perl -c "$script"
  /usr/bin/perl -MDynaLoader -e 'my $l=DynaLoader::dl_load_file($ARGV[0]) or die DynaLoader::dl_error(); for my $s (qw(bootstrap get loop play pause_command toggle_play_pause next_track previous_track set_time_from_env)) { (DynaLoader::dl_find_symbol($l,$s) || DynaLoader::dl_find_symbol($l,"_".$s)) or die "Missing symbol $s"; }' "$helper"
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
