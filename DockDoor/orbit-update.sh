#!/bin/bash
set -euo pipefail
pid="$1"
target="$2"
stage="$3"
candidate="$stage/Orbit Dock.app"
backup="$stage/previous.app"
[[ "$pid" =~ ^[0-9]+$ && "$target" == *.app && "$stage" == "$(dirname "$target")"/.orbit-update-* ]]
[[ -d "$target" && -d "$candidate" && ! -e "$backup" && ! -L "$target" && ! -L "$candidate" ]]
for ((i=0; i<60; i++)); do
  if ! kill -0 "$pid" 2>/dev/null; then break; fi
  sleep 1
done
if kill -0 "$pid" 2>/dev/null; then exit 1; fi
/usr/bin/codesign --verify --deep --strict "$candidate"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$candidate/Contents/Info.plist")" == "com.gabriel2069.orbitdock" ]]
mv "$target" "$backup"
rollback() {
  if [[ -d "$backup" ]]; then
    if [[ -e "$target" ]]; then mv "$target" "$stage/failed.app"; fi
    mv "$backup" "$target"
    /usr/bin/open "$target" || true
  fi
}
trap rollback EXIT
mv "$candidate" "$target"
/usr/bin/codesign --verify --deep --strict "$target"
/usr/bin/open "$target"
trap - EXIT
rm -rf "$stage"
