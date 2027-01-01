#!/usr/bin/env bash
# Lets the PC's side of the connection (windows/Crystall.Check) talk to Crystall's own (Natives/pclink), on a Mac
set -e
HERE=$(cd "$(dirname "$0")/.." && pwd)
D=$1
mkdir -p "$D/pad"
N="$HERE/Natives"
(cd "$HERE/windows" && dotnet build -c Release Crystall.Check -o "$D/check" -v q -nologo) & NET=$!
FLAGS="-arch $(uname -m) -g -O1 -fsanitize=address,undefined -fno-sanitize=function -Wall -Wno-unguarded-availability-new -fobjc-arc -I$N/steamstream"
# host.c is Steam's half: not needed here
clang $FLAGS "$N"/pclink/link.m "$N"/pclink/link_client.m "$N"/pclink/known.m "$N"/pclink/invite.m "$N"/pclink/far.m "$N"/pclink/link_stream.m "$N"/pclink/test_link.m "$N"/steamstream/sender.m -o "$D/test_link" \
  -Wl,-undefined,dynamic_lookup -framework Security -framework Foundation -framework ImageIO -framework CoreGraphics -framework Metal \
  -framework QuartzCore -framework CoreVideo -framework CoreMedia -framework VideoToolbox -framework AudioToolbox
wait $NET
dotnet "$D/check/Crystall.Check.dll" files "$D/pad"
mkdir -p "$D/pad3"
"$D/test_link" "$D/pad3" client
# Watching from another network, through a relay that runs here (server/relay)
mkdir -p "$D/relay" "$D/pad4"; cp "$HERE"/server/relay/* "$D/relay/"
(cd "$D/relay" && npm install --no-save --silent wrangler@4 && exec npx wrangler dev --local --port 8790 > "$D/relay.log" 2>&1) & RELAY=$!
trap 'kill $RELAY 2>/dev/null; pkill workerd || true' EXIT
for i in $(seq 120); do curl -s -o /dev/null http://127.0.0.1:8790/ && break; sleep 1; done
"$D/test_link" "$D/pad4" far http://127.0.0.1:8790 || { tail -5 "$D/relay.log"; exit 1; }
"$D/test_link" "$D/pad" > "$D/port" 2> "$D/pad.log" & PAD=$!
trap 'kill $PAD $RELAY 2>/dev/null; pkill workerd || true' EXIT
for i in $(seq 50); do [ -s "$D/port" ] && break; sleep 0.2; done
bad=0
PAD_ROOT="$D/pad" KEEP_H264="$D/stream.h264" dotnet "$D/check/Crystall.Check.dll" pad 127.0.0.1 "$(cat "$D/port")" || bad=1
kill -0 $PAD 2>/dev/null || { echo "FAILED  Crystall's side ended by itself"; bad=1; }
found=$(grep -E 'ERROR|runtime error|#[0-9]' "$D/pad.log" | head -20 || true)
[ -z "$found" ] || { echo "$found"; bad=1; }
exit $bad
