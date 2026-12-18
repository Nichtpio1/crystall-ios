#!/bin/bash
# nx_engine.sh <build dir>: puts Crystall NX into <build dir>/Crystall.app, for the Switch versions of Minecraft
# Dungeons, Legends and Dungeons II. Crystall NX is a fork of MeloNX (MIT, based on Ryujinx) built by
# github.com/Nichtpio1/Crystall-NX and published there as releases/download/engine/CrystallNXEngine.zip
# (MeloNX.app plus engine.json). games_engine.py does the merge, with the names below:
# - the app's executable becomes Crystall.app/CrystallNXEngine.dylib (CrystallNX.m loads it and asks its
#   CrystallNXEntry class for the Switch screen), its frameworks go to Crystall.app/NXFrameworks
# - a file name Crystall already has is left out (Crystall's stays); its extensions (RAM donor) are left out
# Fail-soft like games_engine.sh: on any problem everything it added is removed again and left-out.txt says so.
build="$1"
here="$(cd "$(dirname "$0")" && pwd)"
app="$build/Crystall.app"
url="${CRYSTALL_NX_ENGINE_URL:-https://github.com/Nichtpio1/Crystall-NX/releases/download/engine/CrystallNXEngine.zip}"
work="$build/nx-engine"
list="$build/nx-engine-files.txt"
added="$build/nx-engine-added.txt"
backup="$build/nx-engine-Info.plist"
started=$(date +%s)

clean_up() {
    if [ -f "$added" ]; then
        while read -r rel; do
            [ -n "$rel" ] && rm -rf "${app:?}/$rel"
        done < "$added"
    fi
    [ -f "$backup" ] && cp -f "$backup" "$app/Info.plist"
    rm -rf "$work" "$list" "$added" "$backup"
}

fail() {
    echo "::warning title=Switch games::$1 Crystall is built without Crystall NX."
    clean_up
    echo "Switch games engine, Crystall NX ($2)" >> "$build/left-out.txt"
    exit 0
}

clean_up
[ -f "$app/Info.plist" ] || fail "Crystall.app is not there ($app)." "no app"
mkdir -p "$work"
cp -f "$app/Info.plist" "$backup"

echo "[nx] downloading $url"
curl -fL --retry 3 --retry-delay 10 --connect-timeout 30 --max-time 1800 -o "$work/engine.zip" "$url" \
    || fail "Crystall NX could not be downloaded ($url)." "not published yet"
echo "[nx] $(du -m "$work/engine.zip" | cut -f1) MB, unpacking"
(cd "$work" && ditto -x -k engine.zip .) || fail "The Crystall NX zip could not be unpacked." "unreadable download"
[ -f "$work/MeloNX.app/MeloNX" ] || fail "The Crystall NX zip has no MeloNX.app/MeloNX." "unexpected download"

summary=$(ENGINE_EXE=MeloNX ENGINE_DYLIB=CrystallNXEngine.dylib ENGINE_FRAMEWORKS=NXFrameworks \
    ENGINE_PLIST=CrystallNXEngine.plist ENGINE_SKIP_CONFLICTS=1 \
    python3 "$here/games_engine.py" "$work/MeloNX.app" "$app" "$work/engine.json" "$list" "$added" 2>&1)
status=$?
echo "$summary" | tail -20
if [ $status -ne 0 ]; then
    fail "Crystall NX could not be put into Crystall: $(echo "$summary" | tail -1)" "could not be merged"
fi
# Crystall shows the engine's build: engine.json goes beside the dylib
cp -f "$work/engine.json" "$app/CrystallNXEngine.json" 2>/dev/null && echo "CrystallNXEngine.json" >> "$added"

info=$(otool -hv "$app/CrystallNXEngine.dylib" 2>&1 | tail -1)
echo "$info" | grep -q DYLIB || fail "CrystallNXEngine.dylib is not a dylib after patching ($info)." "patch failed"
grep -aq CrystallNXEntry "$app/CrystallNXEngine.dylib" \
    || fail "Crystall NX has no CrystallNXEntry class (a build from before Crystall NX went into Crystall)." "old engine"

rm -rf "$work" "$backup"
echo "::notice title=Switch games::Crystall NX added ($(echo "$summary" | tail -1), $(( $(date +%s) - started ))s)"
