#!/bin/zsh -f
# Install only a verified, locally downloaded image. Never replace an existing app.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { print -u2 -- "$1"; exit 1; }
[[ $(uname -s) == Darwin && $(sysctl -n hw.optional.arm64 2>/dev/null) == 1 ]] || fail "需要 Apple 芯片的 Mac。"
os=$(sw_vers -productVersion)
(( ${os%%.*} >= 14 )) || fail "需要 macOS 14 或更高版本。"
(( EUID != 0 )) || fail "请用当前用户运行，无需 sudo。"
[[ -n ${HOME:-} && $HOME == /* && $HOME != / ]] || fail "无法确定用户目录。"
dest="$HOME/Applications/眠迹.app"
for file in "$dest" "/Applications/眠迹.app"; do
    if [[ -e "$file" || -L "$file" ]]; then
        print -u2 -- "该位置已有项目，未覆盖：$file"
        exit 2
    fi
done
[[ $# == 1 && -f "$1" ]] || fail "请提供下载好的眠迹 3.2.0 DMG 路径。"
sha=6099522222c42049a753ba5f80ec82437d76b19aed2ca75bbe0afe4f059c8e84
umask 077
mkdir -p "$HOME/Applications"
tmp=$(mktemp -d "$HOME/Applications/.nightledger.XXXXXXXX")
mounted=0
cleanup() {
    if (( mounted )); then
        hdiutil detach "$tmp/volume" -quiet || { print -u2 "请手动推出 $tmp/volume"; return; }
    fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
ditto "${1:A}" "$tmp/app.dmg"
cd "$tmp"
print -r -- "$sha  app.dmg" | shasum -a 256 -c - || fail "校验不符，已停止安装。"
mkdir volume
hdiutil attach -readonly -nobrowse -quiet -mountpoint "$tmp/volume" "$tmp/app.dmg"
mounted=1
verify_app() {
    local plist="$1/Contents/Info.plist"
    [[ -d "$1" && ! -L "$1" && -x "$1/Contents/MacOS/NightLedger" ]] || fail "应用结构不完整。"
    [[ $(plutil -extract CFBundleIdentifier raw "$plist") == app.nightledger.desktop &&
       $(plutil -extract CFBundleShortVersionString raw "$plist") == 3.2.0 &&
       $(plutil -extract CFBundleVersion raw "$plist") == 24 ]] || fail "应用标识或版本不匹配。"
    codesign --verify --strict "$1" || fail "签名完整性检查失败。"
}
verify_app "$tmp/volume/眠迹.app"
ditto "$tmp/volume/眠迹.app" "$tmp/眠迹.app"
verify_app "$tmp/眠迹.app"
cd "$HOME/Applications"
[[ ! -e "$dest" && ! -L "$dest" ]] || fail "安装位置已被占用，未覆盖。"
mv -n "$tmp/眠迹.app" "$dest"
[[ ! -e "$tmp/眠迹.app" ]] || fail "未能移动应用。"
verify_app "$dest"
print -r -- "已安装眠迹 3.2.0（24）到 $dest，尚未启动。"
