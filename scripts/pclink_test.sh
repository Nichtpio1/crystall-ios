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
clang $FLAGS "$N"/pclink/link.m "$N"/pclink/link_client.m "$N"/pclink/known.m "$N"/pclink/invite.m "$N"/pclink/link_stream.m "$N"/pclink/test_link.m "$N"/steamstream/sender.m -o "$D/test_link" \
  -Wl,-undefined,dynamic_lookup -framework Security -framework Foundation -framework ImageIO -framework CoreGraphics -framework Metal \
  -framework QuartzCore -framework CoreVideo -framework CoreMedia -framework VideoToolbox -framework AudioToolbox
wait $NET
dotnet "$D/check/Crystall.Check.dll" files "$D/pad"
mkdir -p "$D/pad3"
"$D/test_link" "$D/pad3" client
"$D/test_link" "$D/pad" > "$D/port" 2> "$D/pad.log" & PAD=$!
trap 'kill $PAD 2>/dev/null || true' EXIT
for i in $(seq 50); do [ -s "$D/port" ] && break; sleep 0.2; done
bad=0
PAD_ROOT="$D/pad" KEEP_H264="$D/stream.h264" dotnet "$D/check/Crystall.Check.dll" pad 127.0.0.1 "$(cat "$D/port")" || bad=1
kill -0 $PAD 2>/dev/null || { echo "FAILED  Crystall's side ended by itself"; bad=1; }
found=$(grep -E 'ERROR|runtime error|#[0-9]' "$D/pad.log" | head -20 || true)
[ -z "$found" ] || { echo "$found"; bad=1; }
exit $bad
