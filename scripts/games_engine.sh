#!/bin/bash
# games_engine.sh <build dir>: puts the Crystall Games engine into <build dir>/Crystall.app (games_engine.py),
# for Minecraft Legends, Dungeons and Dungeons II. The engine is built by github.com/Nichtpio1/crystall-games
# (a fork of BCD) and published there as releases/download/engine/CrystallGamesEngine.zip.
# Fail-soft: on any problem everything it added is removed again, the reason is an annotation, and
# left-out.txt says the engine is not in this build (the games' pages then say so too).
build="$1"
here="$(cd "$(dirname "$0")" && pwd)"
app="$build/Crystall.app"
url="${CRYSTALL_GAMES_ENGINE_URL:-https://github.com/Nichtpio1/crystall-games/releases/download/engine/CrystallGamesEngine.zip}"
work="$build/games-engine"
list="$build/games-engine-files.txt"
added="$build/games-engine-added.txt"
backup="$build/games-engine-Info.plist"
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
    echo "::warning title=Minecraft games::$1 Crystall is built without the game engine."
    clean_up
    echo "Minecraft Legends/Dungeons game engine ($2)" >> "$build/left-out.txt"
    exit 0
}

clean_up
[ -f "$app/Info.plist" ] || fail "Crystall.app is not there ($app)." "no app"
mkdir -p "$work"
cp -f "$app/Info.plist" "$backup"

echo "[games] downloading $url"
curl -fL --retry 3 --retry-delay 10 --connect-timeout 30 --max-time 1800 -o "$work/engine.zip" "$url" \
    || fail "The engine could not be downloaded ($url)." "not published yet"
echo "[games] $(du -m "$work/engine.zip" | cut -f1) MB, unpacking"
(cd "$work" && ditto -x -k engine.zip .) || fail "The engine zip could not be unpacked." "unreadable download"
[ -f "$work/Madeira.app/Madeira" ] || fail "The engine zip has no Madeira.app/Madeira." "unexpected download"

summary=$(python3 "$here/games_engine.py" "$work/Madeira.app" "$app" "$work/engine.json" "$list" "$added" 2>&1)
status=$?
echo "$summary" | tail -20
if [ $status -ne 0 ]; then
    fail "The engine could not be put into Crystall: $(echo "$summary" | tail -1)" "could not be merged"
fi

# The dylib must still be a Mach-O dylib that has the entry class Crystall looks for
info=$(otool -hv "$app/CrystallGamesEngine.dylib" 2>&1 | tail -1)
echo "$info" | grep -q DYLIB || fail "CrystallGamesEngine.dylib is not a dylib after patching ($info)." "patch failed"
# (the class name stays in the Objective-C metadata even when Xcode strips the symbol table)
grep -aq CrystallGamesEntry "$app/CrystallGamesEngine.dylib" \
    || fail "The engine has no CrystallGamesEntry class (an engine from before the entry point)." "old engine"

rm -rf "$work" "$backup"
echo "::notice title=Minecraft games::game engine added ($(echo "$summary" | tail -1), $(( $(date +%s) - started ))s)"
