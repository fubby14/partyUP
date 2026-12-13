#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    '') name="Party Up" ;;
    --preview) name="Party Up Bestiary Preview" ;;
    *) echo "Usage: ./scripts/build.sh [--preview]" >&2; exit 2 ;;
esac

swift build --configuration release
bin="$(swift build --configuration release --show-bin-path)"
mkdir -p "$PWD/build"
destination="$PWD/build/$name.app"
stage="$(mktemp -d "$PWD/build/.partyup-stage.XXXXXXXX")"
app="$stage/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/SRD" "$app/Contents/Resources/Brand"
install -m 755 "$bin/PartyUp" "$app/Contents/MacOS/PartyUp"
install -m 644 scripts/Info.plist "$app/Contents/Info.plist"
if [[ "${1:-}" == --preview ]]; then
    plutil -replace CFBundleIdentifier -string games.f14.partyup.bestiarypreview "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "$name" "$app/Contents/Info.plist"
    plutil -insert PartyUpInkPreview -bool YES "$app/Contents/Info.plist"
fi
mkdir -p "$app/Contents/Resources/Examples"
install -m 644 Examples/bell-hound.md "$app/Contents/Resources/Examples/"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE"
install -m 644 Sources/PartyUp/SRD/{NOTICE.txt,monsters.json} "$app/Contents/Resources/SRD/"
install -m 644 Sources/PartyUp/Brand/party-up.svg "$app/Contents/Resources/Brand/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

# Move complete directories on the same volume. Some external drives don't
# implement RENAME_SWAP. Leave the old executable and its signature intact.
if [[ -d "$destination/Contents" ]]; then
    mv "$destination/Contents" "$stage/previous-contents"
    if ! mv "$app/Contents" "$destination/Contents"; then
        mv "$stage/previous-contents" "$destination/Contents"
        exit 1
    fi
    rmdir "$app"
else
    mv "$app" "$destination"
    rmdir "$stage"
fi
codesign --verify --strict "$destination"
printf '%s\n' "$destination"
