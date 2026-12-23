#!/bin/bash
# Builds the Steam streaming part (Natives/steamstream) with IHSlib (LGPL 3) and protobuf-c (BSD):
# steam_stream.sh <working folder> <iPhoneOS SDK> : <working folder>/Crystall.app/Frameworks/libcrystallstream.dylib
# steam_stream.sh <working folder> test           : builds it for this Mac and runs Natives/steamstream/test.c
set -e
W="$1"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$HERE/Natives/steamstream"
# With the pairing that Steam wants since autumn 2026 (https://github.com/mariotaku/ihslib/pull/4)
IHSLIB=f68de5f07e0c27ccea9f47f9f5e38fd92c99919e
PROTOBUF_C=v1.5.2
D="$W/steam-stream"
rm -rf "$D"
mkdir -p "$D/o" "$D/include/protobuf-c"
git init -q "$D/ihslib"
git -C "$D/ihslib" fetch -q --depth 1 https://github.com/mariotaku/ihslib "$IHSLIB"
git -C "$D/ihslib" checkout -q FETCH_HEAD
for f in protobuf-c.c protobuf-c.h; do
  curl -fsSL --retry 3 "https://raw.githubusercontent.com/protobuf-c/protobuf-c/$PROTOBUF_C/protobuf-c/$f" -o "$D/include/protobuf-c/$f"
done
# The library asks for the PC's Big Picture; Crystall also names the game, so that the PC starts it
R="$D/ihslib/src/client/streaming.c"
perl -0pi -e 's/(    message\.has_stream_desktop = true;\n)    message\.stream_desktop = true;\n/$1    message.stream_desktop = CrystallStreamGame == 0;\n    message.has_gameid = CrystallStreamGame != 0;\n    message.gameid = CrystallStreamGame;\n/; s/(typedef struct IHS_StreamingState \{)/extern uint64_t CrystallStreamGame;\n\n$1/' "$R"
[ "$(grep -c CrystallStreamGame "$R")" = 4 ] || { echo "The library's request looks different: the game was not added"; exit 1; }

# A mistyped code is not the same as "no" on the PC
A="$D/ihslib/src/client/authorization.c"
perl -0pi -e 's/(failed\(client, &state->host, )IHS_AuthorizationDenied,/$1IHS_AuthorizationFailed,/' "$A"
[ "$(grep -c 'IHS_AuthorizationFailed,' "$A")" = 1 ] || { echo "The library's pairing looks different"; exit 1; }

# A PC that stops answering must not hold the session forever: the library waits for the next packet without a limit,
# and its sending thread can miss the end
perl -0pi -e 's/(    assert\(s->mutex != NULL\);\n)/$1    IHS_UDPSocketSetRecvTimeout(s, 250000);\n/' "$D/ihslib/src/platforms/ihs_udp_posix.c"
grep -q 'SetRecvTimeout(s, 250000)' "$D/ihslib/src/platforms/ihs_udp_posix.c"
perl -0pi -e 's/(            \/\/ Wait till someone add item into the queue\n)/            if (session->base.interrupted) {\n                IHS_MutexUnlock(session->sendQueueMutex);\n                return;\n            }\n$1/; s/(    IHS_ThreadJoin\(session->sendThread\);)/    session->base.interrupted = true;\n    IHS_MutexLock(session->sendQueueMutex);\n    IHS_CondSignal(session->sendQueueCond);\n    IHS_MutexUnlock(session->sendQueueMutex);\n$1/' "$D/ihslib/src/session/session.c"
[ "$(grep -c 'IHS_MutexUnlock(session->sendQueueMutex)' "$D/ihslib/src/session/session.c")" = 6 ] || { echo "The library's session looks different"; exit 1; }

# After a lost packet the library waits for it until 2048 others have come (the picture stands still for seconds):
# what is older than a fifth of a second is given up while it waits, too, and a new picture asked for
C="$D/ihslib/src/session/channels/ch_data.c"
perl -0pi -e 's/(            IHS_CondWait\(channel->windowCond, channel->windowLock\);\n)/$1            IHS_SessionPacketsWindowDiscard(channel->window, DISCARD_DIFF);\n/' "$C"
[ "$(grep -c 'IHS_SessionPacketsWindowDiscard(channel->window, DISCARD_DIFF)' "$C")" = 2 ] || { echo "The library's data channel looks different"; exit 1; }

# When the PC asks for a full report it needs one, also if nothing has changed: the library took it for a repetition,
# and without it the PC understands none of the changes that follow
H="$D/ihslib/src/hid/report.c"
perl -0pi -e 's/(    assert\(holder->reportLength >= len\);\n)    if \(DedupAndStash\(holder, current, len\)\) \{\n        return;\n    \}\n/$1    DedupAndStash(holder, current, len);\n/' "$H"
[ "$(grep -c '^    DedupAndStash(holder, current, len);' "$H")" = 1 ] || { echo "The library's controller reports look different"; exit 1; }

# The library always asks for 1080p, 60 pictures and 30 Mbit/s: Crystall's settings instead
N="$D/ihslib/src/session/channels/ch_control_negotiation.c"
perl -0pi -e 's/(#include "ch_control\.h"\n)/$1\nextern int CrystallStreamWidth, CrystallStreamHeight, CrystallStreamRate, CrystallStreamKbps;\n/; s/VideoMode\.width = 1920;/VideoMode.width = CrystallStreamWidth;/; s/VideoMode\.height = 1080;/VideoMode.height = CrystallStreamHeight;/; s/(maximum_resolution_x, )0\)/$1CrystallStreamWidth)/; s/(maximum_resolution_y, )0\)/$1CrystallStreamHeight)/; s/(refresh_rate_numerator|maximum_framerate_numerator), 5994\)/$1, CrystallStreamRate * 999 \/ 10)/g; s/(maximum_bitrate_kbps|maximum_decode_bitrate_kbps), 30000\)/$1, CrystallStreamKbps)/g; s/maximum_burst_bitrate_kbps, 90000\)/maximum_burst_bitrate_kbps, CrystallStreamKbps * 3)/; s/    clientCaps\.system_info = (.*?\}\\n");/my $i = $1; $i =~ s{\\"1920\\"}{\\"%d\\"}; $i =~ s{\\"1080\\"}{\\"%d\\"}; "    char info[1024];\n    snprintf(info, sizeof(info), $i, CrystallStreamWidth, CrystallStreamHeight);\n    clientCaps.system_info = info;"/se' "$N"
[ "$(grep -o 'CrystallStream[A-Z][a-z]*' "$N" | wc -l | tr -d ' ')" = 15 ] && ! grep -qE '5994|1920|30000|90000' "$N" || { echo "The library's negotiation looks different"; exit 1; }

python3 "$HERE/scripts/steam_stream_fix.py" "$D/ihslib"

if [ "$2" = test ]; then
  FLAGS="-arch $(uname -m) -g -fsanitize=address,undefined -fno-sanitize=function"
else
  FLAGS="-arch arm64 -isysroot $2 -miphoneos-version-min=14.0 -O2 -DNDEBUG"
fi
FLAGS="$FLAGS -fvisibility=hidden -I$SRC/include -I$D/ihslib/include -I$D/ihslib/src -I$D/ihslib -I$D/include -I$SRC"
FILES=$(find "$D/ihslib/src" -name '*.c' ! -path '*/hid/sdl/*' ! -name '*_sdl.c' ! -path '*/crypto/*')
pids=
n=0
for f in $FILES "$D/include/protobuf-c/protobuf-c.c"; do
  n=$((n+1))
  clang $FLAGS -std=gnu11 -w -c "$f" -o "$D/o/$n.o" & pids="$pids $!"
done
for f in platform pad host; do
  clang $FLAGS -std=gnu11 -Wall -c "$SRC/$f.c" -o "$D/o/$f.o" & pids="$pids $!"
done
if [ "$2" = test ]; then
  clang $FLAGS -std=gnu11 -Wall -c "$SRC/test.c" -o "$D/o/test.o" & pids="$pids $!"
  clang $FLAGS -fobjc-arc -Wall -Wno-unguarded-availability-new -c "$SRC/test_sender.m" -o "$D/o/test_sender.o" & pids="$pids $!"
else
  clang $FLAGS -fobjc-arc -Wall -Wno-unguarded-availability-new -c "$SRC/CrystallStream.m" -o "$D/o/screen.o" & pids="$pids $!"
  clang $FLAGS -fobjc-arc -Wall -Wno-unguarded-availability-new -c "$SRC/CrystallStreamHost.m" -o "$D/o/host_screen.o" & pids="$pids $!"
fi
clang $FLAGS -fobjc-arc -Wall -Wno-unguarded-availability-new -c "$SRC/sender.m" -o "$D/o/sender.o" & pids="$pids $!"
for p in $pids; do wait $p; done

if [ "$2" = test ]; then
  clang $FLAGS "$D"/o/*.o -o "$D/test" -framework Security -framework CoreFoundation \
    -framework Foundation -framework Metal -framework QuartzCore -framework CoreVideo -framework CoreMedia -framework VideoToolbox -framework AudioToolbox
  openssl genrsa -out "$D/private.pem" 2048 2>/dev/null
  openssl rsa -in "$D/private.pem" -pubout -outform DER -out "$D/public.der" 2>/dev/null
  # Steam's key has the exponent 17
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -pkeyopt rsa_keygen_pubexp:17 -out "$D/private17.pem" 2>/dev/null
  openssl rsa -in "$D/private17.pem" -pubout -outform DER -out "$D/public17.der" 2>/dev/null
  (cd "$D" && ./test)
  # The library's own tests of the pairing and of the encryption under it, with Crystall's encryption
  echo '#include <stdint.h>
uint64_t CrystallStreamGame;' > "$D/game.c"
  for t in test_crypto test_authorization; do
    clang $FLAGS -std=gnu11 -w "$D/ihslib/tests/$t.c" "$D/game.c" $(ls "$D"/o/*.o | grep -v '/test') -o "$D/$t" -framework Security -framework CoreFoundation \
      -framework Foundation -framework Metal -framework QuartzCore -framework CoreVideo -framework CoreMedia -framework VideoToolbox -framework AudioToolbox
    "$D/$t"
  done
  # What the PC would read
  openssl pkeyutl -decrypt -inkey "$D/private.pem" -pkeyopt rsa_padding_mode:oaep -in "$D/rsa.bin" | grep -qx 'for the PC'
  openssl pkeyutl -decrypt -inkey "$D/private17.pem" -pkeyopt rsa_padding_mode:oaep -in "$D/rsa17.bin" | grep -qx 'for the PC'
  openssl enc -d -aes-256-cbc -K "$(printf '07%.0s' {1..32})" -iv "$(printf '09%.0s' {1..16})" -in "$D/aes.bin" | grep -qx 'a message'
  echo "Steam streaming test passed"
  exit
fi
F="$W/Crystall.app/Frameworks"
mkdir -p "$F"
clang -arch arm64 -isysroot "$2" -miphoneos-version-min=14.0 -dynamiclib "$D"/o/*.o -o "$F/libcrystallstream.dylib" \
  -install_name @rpath/libcrystallstream.dylib -Wl,-dead_strip -framework Foundation -framework UIKit -framework AVFoundation \
  -framework AudioToolbox -framework CoreMedia -framework CoreFoundation -framework CoreGraphics -framework QuartzCore -framework GameController -framework Security \
  -framework Metal -framework CoreVideo -framework VideoToolbox -framework WebKit
nm -a "$F/libcrystallstream.dylib" > "$D/symbols" # to a file: grep -q ends early and nm then fails
grep -q 'OBJC_CLASS_$_CrystallStreamEntry' "$D/symbols"
grep -q 'OBJC_CLASS_$_CrystallStreamHost' "$D/symbols"
echo "Steam streaming: $(stat -f %z "$F/libcrystallstream.dylib") bytes"
