#!/bin/bash
# Assemble the Mac edition from distribution binaries. This job has no
# publisher key. The update receipt is issued independently after QA.
set -euo pipefail
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
export TOOLS="$PWD/.github/mac" REPORTS="$PWD/Checks"
out="$PWD/Release"
mkdir -p "$REPORTS" "$out"
base="$RUNNER_TEMP/laron-input.dmg"
work="$(mktemp -d "$RUNNER_TEMP/laron-package.XXXXXX")"
cd "$work"
echo "macOS $(sw_vers -productVersion), $(uname -m)"
dmg=LaronGames-1.0.3-macOS.dmg
raceImage=RAT-NICK-3-7.1.1-macOS.dmg
webHash=71d21f06ac793a4796e2dd30823ce21f51edb6cc172c1fc5d304d49c0aba4e05
test "$GITHUB_ACTIONS" = true
check_file(){
    printf '%s  %s\n' "$1" "$2" | shasum -a 256 -c -
}
verify(){
    codesign --verify --deep --strict --all-architectures "$1"
}
mount_copy(){
    local source="$1" title="$2" dest="$3"
    hdiutil verify "$source" >/dev/null
    mkdir -p "$work/vol" "$dest"
    hdiutil attach -nobrowse -readonly -mountpoint "$work/vol" "$source" >/dev/null
    trap 'hdiutil detach -quiet "$work/vol" || true' EXIT
    test "$(readlink "$work/vol/Applications")" = /Applications
    verify "$work/vol/$title.app"
    ditto "$work/vol/$title.app" "$dest/$title.app"
    hdiutil detach -quiet "$work/vol"
    trap - EXIT
    verify "$dest/$title.app"
}
if [[ "$MODE" == assemble ]];then
    check_file eb29e73006e586d2b2769b0d3d2138875a981d905ee376dcd1dc90bdd445ed99 "$base"
    mount_copy "$base" 'Laron Games' image
    shell='image/Laron Games.app'
    test "$(plutil -extract CFBundleShortVersionString raw -o - "$shell/Contents/Info.plist")" = 1.0.3
    echo "PASS checked original launcher image and app"
    # Build from the same public HTML payload as the standalone game.
    mkdir game
    pushd game >/dev/null
    bash "$GITHUB_WORKSPACE/GameKit/.github/mac/package.sh"
    popd >/dev/null
    cp "game/Release/$raceImage" "game/Release/$raceImage.sha256" "$out/"
    mount_copy "game/Release/$raceImage" 'RAT NICK 3' standalone
    game='standalone/RAT NICK 3.app/Contents'
    helper="$shell/Contents/Helpers/RatRace.app"
    # Preserve the helper identity and compatibility version registered by
    # Laron 1.0.3. The game itself, its build number and the judge advance.
    plist="$helper/Contents/Info.plist"
    test "$(plutil -extract CFBundleIdentifier raw -o - "$plist")" = com.loru77.larongames.ratrace
    test "$(plutil -extract CFBundleShortVersionString raw -o - "$plist")" = 7.1.0
    plutil -replace CFBundleVersion -string 70101 "$plist"
    plutil -insert LaronGameVersion -string 7.1.1 "$plist"
    plutil -insert CFBundleGetInfoString -string 'RAT NICK 3 7.1.1 · Laron Games' "$plist"
    cp "$game/MacOS/RatRace" "$helper/Contents/MacOS/RatRace"
    cp "$game/Resources/Check.js" "$game/Resources/RatRace.html" "$helper/Contents/Resources/"
    service="$shell/Contents/Resources/Service/src/ranked.js"
    check_file c4acce1b38bec5af53014bf6a4814a675066ae5b534d0285de259987907c1950 "$service"
    sed -i '' "s/VERSION='7.1.0'/VERSION='7.1.1'/" "$service"
    check_file 157ec3a38bfb2eceab135f0b48b277b0d3cbb8e6fc08facda82a12491889b452 "$service"
    codesign --force --sign - --timestamp=none "$helper"
    codesign --force --sign - --timestamp=none "$shell"
    verify "$shell"
    ln -s /Applications image/Applications
    hdiutil create -quiet -volname 'Laron Games' -fs HFS+ -srcfolder image -format UDZO -o "$dmg"
    shasum -a 256 "$dmg" | tee "$dmg.sha256"
else
    if [[ "$MODE" == staged ]];then
        cp "$RUNNER_TEMP/$dmg" "$RUNNER_TEMP/$dmg.sha256" "$RUNNER_TEMP/Laron-mac.update" .
    elif [[ "$MODE" == live ]];then
        for file in "$dmg" "$dmg.sha256" Laron-mac.update;do
            curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 180 \
                "https://github.com/loru77/laron-games/releases/download/v1.0.3/$file" -o "$file"
        done
    else
        exit 1
    fi
    [[ "$APPROVED" =~ ^[0-9a-f]{64}$ ]]
    check_file "$APPROVED" "$dmg"
    test "$(cat "$dmg.sha256")" = "$APPROVED  $dmg"
fi
mount_copy "$dmg" 'Laron Games' Installed
app="$work/Installed/Laron Games.app"
info="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleIdentifier raw -o - "$info")" = com.loru77.larongames
test "$(plutil -extract CFBundleShortVersionString raw -o - "$info")" = 1.0.3
bin="$app/Contents/MacOS/LaronGames"
helpers="$app/Contents/Helpers"
race="$helpers/RatRace.app/Contents"
metro="$helpers/Metropolis.app/Contents/MacOS/Metropolis"
football="$helpers/Football 3.app/Contents/MacOS/Football3"
runner="$helpers/laron-runtime"
for file in "$bin" "$metro" "$race/MacOS/RatRace" "$football" "$runner" "$app/Contents/Frameworks/libsteam_api.dylib";do
    xcrun lipo "$file" -verify_arch x86_64 arm64
done
for arch in x86_64 arm64; do
    hash="$(codesign -d -vvv --arch "$arch" "$app" 2>&1 | sed -n 's/^CDHash=//p')"
    [[ "$hash" =~ ^[0-9a-f]{40}$ ]]
    echo "$arch $hash" | tee -a "$REPORTS/CodeHashes.txt"
done
test "$(plutil -extract LaronGameVersion raw -o - "$race/Info.plist")" = 7.1.1
check_file "$webHash" "$race/Resources/RatRace.html"
check_file 157ec3a38bfb2eceab135f0b48b277b0d3cbb8e6fc08facda82a12491889b452 "$app/Contents/Resources/Service/src/ranked.js"
echo 'PASS identical RAT NICK 3 game in the installed launcher'
mkdir -p "$work/qa"
"$runner" -v
"$race/MacOS/RatRace" --self-test
"$metro" --self-test "$work/qa" | tee "$REPORTS/city.log"
"$bin" --self-test "$work/qa" | tee "$REPORTS/launcher.log"
grep -q 'PASS launcher,' "$REPORTS/launcher.log"
"$bin" --window-test
"$race/MacOS/RatRace" --window-test
if ! grep -q 'Metal device: none' "$REPORTS/launcher.log";then
    "$metro" --window-test
    "$football" --render-test "$work/graphics" 27
fi
"$race/MacOS/RatRace" --race-test | tee "$REPORTS/race.log"
grep -q 'PASS full race, 24 players' "$REPORTS/race.log"
echo 'PASS mounted read-only DMG, four applications, universal binaries and installed race after eject'
if [[ "$MODE" == assemble ]];then
    "$bin" --install-check | tee "$REPORTS/store.log"
    cp "$dmg" "$dmg.sha256" "$out/"
else
    bash "$TOOLS/check-update.sh" | tee "$REPORTS/update.log"
fi
