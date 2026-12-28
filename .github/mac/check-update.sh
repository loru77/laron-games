#!/bin/bash
set -euo pipefail
proof=Laron-mac.update
image=LaronGames-1.0.3-macOS.dmg
app='Installed/Laron Games.app'
test "$GITHUB_ACTIONS" = true
test -n "$RUNNER_TEMP"
test -n "$HOME"
test -n "$REPORTS"
test "$MODE" = staged || test "$MODE" = live
IFS='|' read -r platform version size sha intel arm signature < <(cat "$proof"; echo)
test "$platform" = LaronGames-mac-1
test "$version" = 1.0.3
[[ "$sha" =~ ^[0-9a-f]{64}$ ]]
test "$(stat -f %z "$image")" = "$size"
echo "$sha  $image" | shasum -a 256 -c -
test "$(cat "$image.sha256")" = "$sha  $image"
test "$(codesign -d -vvv --arch x86_64 "$app" 2>&1 | sed -n 's/^CDHash=//p')" = "$intel"
test "$(codesign -d -vvv --arch arm64 "$app" 2>&1 | sed -n 's/^CDHash=//p')" = "$arm"
printf '%s' "$signature" | openssl base64 -A -d > update.sig
printf '%s' "$platform|$version|$size|$sha|$intel|$arm" > body
openssl dgst -sha256 -verify "$TOOLS/publisher.pem" -signature update.sig body
echo "PASS signed $MODE update"
base=https://github.com/loru77/laron-games/releases/download/v1.0.2
previous=LaronGames-1.0.2-macOS.dmg
curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 180 "$base/$previous" -o "$previous"
echo "f9c3c3f0ddf42734d668dc3c734b95e50210e6c248b9333621755ffe497b5458  $previous" | shasum -a 256 -c -
mkdir before oldvol
hdiutil attach -nobrowse -readonly -mountpoint "$PWD/oldvol" "$previous" >/dev/null
trap 'hdiutil detach -quiet "$PWD/oldvol" || true' EXIT
ditto 'oldvol/Laron Games.app' 'before/Laron Games.app'
hdiutil detach -quiet "$PWD/oldvol"
trap - EXIT
old='before/Laron Games.app'
codesign --verify --strict --deep --all-architectures "$old"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$old/Contents/Info.plist")" = 1.0.2
test "$(codesign -d -vvv --arch x86_64 "$old" 2>&1 | sed -n 's/^CDHash=//p')" = c063ef5df306b3f0168135c8a02dbac5b7b5e68f
test "$(codesign -d -vvv --arch arm64 "$old" 2>&1 | sed -n 's/^CDHash=//p')" = 10a86f1d190a499c3dfea9eea3fbc85dab385866
xcrun clang -O2 -fobjc-arc -framework AppKit "$TOOLS/Observe.m" -o observe
updates="$HOME/Library/Application Support/Laron Games/Updates"
cache="$updates/$sha"
target="$cache/Laron Games.app"
oldbin="$PWD/$old/Contents/MacOS/LaronGames"
if [[ -d "$updates" && -n "$(ls -A "$updates")" ]];then echo 'Nonempty update directory';exit 1;fi
if [[ "$MODE" == staged ]];then
    mkdir -p "$cache"
    ditto "$app" "$target"
    cp "$proof" "$cache/"
else
    ./observe "$oldbin" "$target" online
fi
./observe "$oldbin" "$target" offline
cmp "$proof" "$cache/$proof"
codesign --verify --deep --strict --all-architectures "$target"
cmp "$target/Contents/MacOS/LaronGames" "$app/Contents/MacOS/LaronGames"
cmp "$target/Contents/Helpers/RatRace.app/Contents/Resources/RatRace.html" "$app/Contents/Helpers/RatRace.app/Contents/Resources/RatRace.html"
"$target/Contents/Helpers/RatRace.app/Contents/MacOS/RatRace" --window-test
if [[ "$MODE" == staged ]];then
    echo 'PASS unmodified published 1.0.2 -> 1.0.3 from staged offline cache'
else
    echo 'PASS unmodified published 1.0.2 -> 1.0.3 public download and offline relaunch'
fi
echo "PASS $sha installed on $(uname -m) after ejecting DMG"
