#!/bin/zsh
# Installable side-by-side build with separate defaults and report storage.
set -eu
cd "${0:A:h}"
./build.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dest="dist/眠迹 3 预览.app"
ditto --noextattr --norsrc dist/眠迹.app "$tmp/preview.app"
bundle="$tmp/preview.app/Contents"
mv "$bundle/MacOS/NightLedger" "$bundle/MacOS/NightLedgerPreview"
plutil -replace CFBundleIdentifier -string app.nightledger.preview3 "$bundle/Info.plist"
plutil -replace CFBundleExecutable -string NightLedgerPreview "$bundle/Info.plist"
for key in CFBundleDisplayName CFBundleName; do
  plutil -replace "$key" -string "眠迹 3 预览" "$bundle/Info.plist"
done
codesign --force -s - "$tmp/preview.app"
codesign --verify --strict "$tmp/preview.app"
if [[ -e "$dest" ]]; then
  [[ $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") == app.nightledger.preview3 ]]
  mv "$dest" "$tmp/previous.app"
fi
ditto "$tmp/preview.app" "$dest"
codesign --verify --strict "$dest"
