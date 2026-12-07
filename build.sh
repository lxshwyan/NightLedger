#!/bin/zsh
set -eu
cd "${0:A:h}"
swift build -c release
bin=$(swift build -c release --show-bin-path)
dest="$PWD/dist/眠迹.app/Contents"
mkdir -p "$dest"/{MacOS,Resources} .build/AppIcon.iconset
cp "$bin/NightLedger" "$dest/MacOS/"; cp Assets/Info.plist "$dest/"
for n in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$((n*scale)); suffix=""; [[ $scale == 2 ]] && suffix="@2x"
    sips -s format png -z $px $px Assets/AppIcon.svg --out ".build/AppIcon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
  done
done
iconutil -c icns .build/AppIcon.iconset -o "$dest/Resources/AppIcon.icns"
codesign --force --sign - "$dest:h"
