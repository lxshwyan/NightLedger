#!/bin/zsh
# Build and inspect the same disk image users will open.
set -eu
cd "${0:A:h}"
./build.sh
app=dist/眠迹.app
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
arch=$(lipo -archs "$app/Contents/MacOS/NightLedger")
case "$arch" in
    arm64|x86_64) ;;
    *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac
file="NightLedger-$version-macOS-$arch.dmg"
mkdir -p dist/downloads
tmp=$(mktemp -d)
cleanup() {
    if [[ -d "$tmp/mount/眠迹.app" ]]; then
        hdiutil detach "$tmp/mount" || return
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
mkdir "$tmp/image" "$tmp/mount"
ditto --noextattr --norsrc "$app" "$tmp/image/眠迹.app"
ln -s /Applications "$tmp/image/Applications"
hdiutil create -volname "眠迹 $version" -srcfolder "$tmp/image" -format UDZO -fs HFS+ "$tmp/$file"
hdiutil verify "$tmp/$file" >/dev/null
hdiutil attach -nobrowse -readonly -mountpoint "$tmp/mount" "$tmp/$file"
codesign --verify --strict "$tmp/mount/眠迹.app"
cmp "$app/Contents/MacOS/NightLedger" "$tmp/mount/眠迹.app/Contents/MacOS/NightLedger"
[[ $(readlink "$tmp/mount/Applications") == /Applications ]]
hdiutil detach "$tmp/mount"
mv "$tmp/$file" dist/downloads/
cd dist/downloads
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"
