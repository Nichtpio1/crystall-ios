#!/usr/bin/env bash
# Opens Crystall for Linux with a made-up iPad and takes pictures of it: linux/test.sh <folder of build.sh> <folder for the pictures>
HERE=$(cd "$(dirname "$0")/.." && pwd) IMAGE=$(ls "$(cd "$1" && pwd)"/Crystall-*.AppImage); mkdir -p "$2"; P=$(cd "$2" && pwd); D=$(mktemp -d); bad=0
fail() { echo "FAILED  $1"; bad=1; }
trap 'kill $(jobs -p) 2>/dev/null' EXIT
export HOME="$D/home" CRYSTALL_DATA="$D/data" APPIMAGE_EXTRACT_AND_RUN=1 XDG_RUNTIME_DIR="$D/run" LIBGL_ALWAYS_SOFTWARE=1 SDL_AUDIO_DRIVER=dummy
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
"$IMAGE" --version || fail "it does not start"

# A made-up iPad with something on it, and a game to stream
F="$D/fake" V="$D/fake/Fabric 1.21.11"
for v in "Fabric 1.21.11" "Fabric 26.2"; do mkdir -p "$F/$v/mods" "$F/$v/saves" "$F/$v/screenshots" "$F/$v/shaderpacks"; done
for w in Skyblock "Survival with friends" "Redstone lab"; do mkdir -p "$V/saves/$w/region"; echo x > "$V/saves/$w/level.dat"; head -c 3000000 /dev/urandom > "$V/saves/$w/region/r.0.0.mca"; done
for m in fabric-api-0.140.2+1.21.11 sodium-fabric-0.8.2+mc1.21.11 lithium-fabric-0.21.1+mc1.21.11; do head -c 700000 /dev/zero > "$V/mods/$m.jar"; done
for s in 1 2 3; do convert "$HERE/website/sky.jpg" -crop 640x387+$((s * 200))+0 +repage "$V/screenshots/2026-12-2${s}_18.0$s.00.png"; done
convert "$HERE/website/sky.jpg" -crop 64x64+300+100 +repage "$V/saves/Skyblock/icon.png"
# Minecraft on this PC, once in the home folder and once as a Flatpak
mkdir -p "$HOME/.minecraft/saves/On this PC" "$HOME/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher/instances/Mine/minecraft/mods"
echo x > "$HOME/.minecraft/saves/On this PC/level.dat"; printf '[General]\nname=My 1.21\n' > "$HOME/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher/instances/Mine/instance.cfg"
ffmpeg -v error -loop 1 -i "$HERE/website/sky.jpg" -t 8 -r 60 -vf "scale=1920:1080:force_original_aspect_ratio=increase,crop=1280:720:x='n':y=0,drawbox=x=100:y=100:w=80:h=80:color=red:t=fill" -c:v libx264 -preset fast -tune zerolatency -x264-params keyint=120:bframes=0:repeat-headers=1 -pix_fmt yuv420p -bsf:v h264_mp4toannexb -f h264 "$D/stream.h264" || fail "no film to stream"
CHECK=$(ls "$HERE"/windows/Crystall.Check/bin/Release/net*/Crystall.Check.dll | head -1)
dotnet "$CHECK" fake 51515 "$F" "$D/stream.h264" > "$D/fake.log" 2>&1 &

Xvfb :7 -screen 0 1280x800x24 +extension GLX > /dev/null 2>&1 & export DISPLAY=:7; sleep 1
openbox > /dev/null 2>&1 & sleep 1
shot() { import -window root "$P/$1.png"; }
open() { # page
  CRYSTALL_PAGE=$1 "$IMAGE" > "$D/app.log" 2>&1 & APP=$!
  for i in $(seq 60); do xdotool search --onlyvisible --name '^Crystall$' > /dev/null 2>&1 && break; sleep 0.25; done
}
close() { cat "$D/app.log" >> "$D/all.log"; kill -0 $APP 2>/dev/null || fail "page $1: the app ended by itself"; pkill -f usr/bin/crystall; wait $APP 2>/dev/null; }

open 0; sleep 6; shot 0-first
# Pairing as a player does it, with the address
echo "looking for the iPad"; grep -c . "$D/fake.log"
WIN=$(xdotool search --onlyvisible --name '^Crystall$' | tail -1)
if ! grep -q '"Name": "iPad' "$CRYSTALL_DATA/settings.json" 2>/dev/null; then
  xdotool windowactivate --sync "$WIN" 2>/dev/null
  export CRYSTALL_PAIR=127.0.0.1:51515; close 0; open 0; sleep 3; shot 1-code; sleep 6
fi
shot 2-home; grep -q '"Key": "' "$CRYSTALL_DATA/settings.json" && echo "ok      paired" || fail "not paired"
[ "$(stat -c %a "$CRYSTALL_DATA/settings.json")" = 600 ] && echo "ok      the keys are only for this user" || fail "others can read the keys"
"$IMAGE" & OTHER=$!; for i in $(seq 40); do kill -0 $OTHER 2>/dev/null || break; sleep 0.25; done; kill -0 $OTHER 2>/dev/null && fail "a second one stays open" || echo "ok      a second one only shows the first"
close 0; unset CRYSTALL_PAIR
n=3; for page in 1 2 3 4 5 6 7 8; do open $page; sleep 5; shot $n-page$page; close $page; n=$((n + 1)); done

# The game's window: picture, clip, recording and screenshot
"$IMAGE" --play 1280x800 > "$D/play.log" 2>&1 & APP=$!
sleep 7; W=$(xdotool search --onlyvisible --name 'Crystall$' | tail -1); xdotool mousemove 640 300; sleep 0.3; xdotool mousemove 640 60; sleep 0.7; shot b-play
xdotool windowfocus "$W" 2>/dev/null
xdotool keydown ctrl keydown alt key s keyup alt keyup ctrl; sleep 1; shot c-saved
xdotool keydown ctrl keydown alt key r keyup alt keyup ctrl; sleep 3; xdotool keydown ctrl keydown alt key r keyup alt keyup ctrl; sleep 1
xdotool keydown ctrl keydown alt key c keyup alt keyup ctrl; sleep 2; xdotool mousemove 600 500 click 1; sleep 0.3; xdotool key w; sleep 0.5; xdotool click 1
top -b -n1 -p "$(pgrep -f 'crystall --play' | tail -1)" | tail -1
kill -0 $APP 2>/dev/null || fail "the game's window ended by itself"
xdotool keydown ctrl keydown alt key q keyup alt keyup ctrl; sleep 2; kill -0 $APP 2>/dev/null && { fail "Ctrl+Alt+Q does not close it"; pkill -f 'crystall --play'; } || echo "ok      it closes"
cat "$D/play.log"; find "$HOME" -name '*.png' -path '*Crystall*' -o -name '*.mp4' | while read -r f; do ls -la "$f"; done
shots=$(find "$HOME" -name '*.png' -path '*Crystall/*' | wc -l) clips=$(find "$HOME" -name '*.mp4' | wc -l)
[ "$shots" = 1 ] && echo "ok      a screenshot" || fail "$shots screenshots"
[ "$clips" = 2 ] && echo "ok      a clip and a recording" || fail "$clips films"
find "$HOME" -name '*.png' -path '*Crystall/*' -exec cp {} "$P/d-screenshot.png" \;
find "$HOME" -name '*.mp4' | sort | while read -r f; do ffprobe -v error -show_entries stream=codec_name,width,height,duration,nb_frames -of csv=p=0 "$f" < /dev/null; ffmpeg -nostdin -v error -xerror -i "$f" -f null - && echo "ok      it plays" || echo "FAILED  a broken film"; done | tee "$D/films"; grep -q FAILED "$D/films" && bad=1
grep -aE "Exception|Error|rror:" "$D/all.log" "$D/play.log" | sort | uniq -c | head -20
grep -a -A6 "Unhandled exception" "$D/all.log" "$D/play.log" | cut -c1-200 | head -30
sort "$D/fake.log" | uniq -c | sort -rn | head -12
for f in "$P"/*.png; do convert "$f" -quality 88 "${f%.png}.jpg" && rm "$f"; done
exit $bad
