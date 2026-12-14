#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=1.1.1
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
codesign --verify --deep --strict "$APP"
lipo "$APP/Contents/MacOS/DockDoor" -verify_arch arm64
# Reject stale updater linkage and exercise dyld on the actual signed binary.
if otool -L "$APP/Contents/MacOS/DockDoor" | grep -qi Sparkle; then
  echo "Unexpected Sparkle linkage" >&2
  exit 1
fi
test ! -e "$APP/Contents/Frameworks/Sparkle.framework"
"$APP/Contents/MacOS/DockDoor" --orbit-launch-smoke-test
rm -rf build/dmg
mkdir -p build/dmg
ditto "$APP" "build/dmg/Orbit Dock.app"
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Orbit Dock $VERSION" -srcfolder build/dmg -ov -format UDZO "build/OrbitDock-$VERSION.dmg"
hdiutil verify "build/OrbitDock-$VERSION.dmg"
ditto -c -k --keepParent "$APP" "build/OrbitDock-$VERSION.zip"
(cd build && shasum -a 256 "OrbitDock-$VERSION.dmg" "OrbitDock-$VERSION.zip" > SHA256SUMS.txt)
