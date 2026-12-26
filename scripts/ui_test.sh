#!/usr/bin/env bash
# Pictures of every menu at the size of a phone: the launcher's own code in Apple's simulator, with Natives/uitest instead of main().
#   ui_test.sh <results> [device ...]
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
R=$1; shift
[ $# -gt 0 ] || set -- "iPad Air 11-inch (M3)|iPad Air 11-inch (M2)|iPad Air (5th generation)" "iPhone SE (3rd generation)" "iPhone 17 Pro|iPhone 16 Pro|iPhone 15 Pro"
ARCH=$(uname -m)
case $ARCH in arm64) ZERO='mov x0, #0';; *) ZERO='xorl %eax, %eax';; esac
W=$(mktemp -d)
mkdir -p "$R"
N="$HERE/Natives"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
grep -v cmakedefine "$N/config.h.in" > "$N/config.h"
printf '#define CONFIG_BRANCH "test"\n#define CONFIG_COMMIT "test"\n' >> "$N/config.h"
INC=$(sed -n '/^include_directories(/,/^)/p' "$N/CMakeLists.txt" | grep -o '"[^"]*"' | tr -d '"' | sed "s|^|-I$N/|" | tr '\n' ' ')
FLAGS="-target $ARCH-apple-ios16.0-simulator -isysroot $SDK -fcommon -g -O0 -w -ferror-limit=5 $INC -F$N/resources/Frameworks"
# The app's sources, without what belongs to Java's start and the tricks for the device
FILES=$( { sed -n '/^add_library(AFNetworking/,/^)/p' "$N/CMakeLists.txt"; sed -n '/^add_executable(Crystall/,/^)/p' "$N/CMakeLists.txt"; } | grep -oE '[^ ]+\.(m|c)$' | grep -vE 'dyld_|main_hook|mach_exc')
export FLAGS W N
one() { # a source that does not compile fails the test too
  o="$W/$(echo "$1" | tr '/ +' '___').o"; arc=-fobjc-arc; main=
  case $1 in *.c) arc=;; main.m) main=-Dmain=crystall_main;; esac
  # Calls to the JIT debugger are written for the device's processor
  [ "$1" = utils.m ] && set -- "$1" '-Dasm(...)=__asm__("ret")'
  clang $FLAGS $arc $main ${2:+"$2"} -c "$N/$1" -o "$o" 2> "$o.txt" || { echo "NOT COMPILED $1"; touch "$W/broken"; grep -m3 'error:' "$o.txt"; }
}
export -f one
printf '%s\n' $FILES uitest/ui_test.m uitest/unzip.m | xargs -P 6 -I{} bash -c 'one "{}"'
[ -f "$W/uitest_ui_test.m.o" ] || { echo "the test itself does not compile"; exit 1; }
FW=$(sed -n '/^target_link_libraries(Crystall$/,/^)/p' "$N/CMakeLists.txt" | grep -oE 'framework [A-Za-z]+' | awk '{print $2}' | grep -vE 'AltKit|UnzipKit' | sed 's/^/-framework /' | tr '\n' ' ')
APP="$W/Crystall.app"; mkdir -p "$APP"
link() { clang -target $ARCH-apple-ios16.0-simulator -isysroot "$SDK" -ObjC "$W"/*.o $FW -framework Foundation -framework CFNetwork -framework Security -framework SystemConfiguration -framework CoreServices -framework Metal -framework CoreMedia -framework CoreVideo -framework VideoToolbox -framework CoreText -lobjc -lz -o "$APP/Crystall" 2>&1; }
# What only exists for the device becomes something that does nothing
link > "$W/link.txt" || {
  grep -oE '^  "[^"]+", referenced from' "$W/link.txt" | cut -d'"' -f2 | sort -u > "$W/missing"
  echo "$(wc -l < "$W/missing") names only exist on the device"
  tr '\n' ' ' < "$W/missing"; echo
  { echo '#import <Foundation/Foundation.h>'; sed -n 's/^_OBJC_CLASS_\$_\(.*\)/@interface \1 : NSObject @end @implementation \1 @end/p' "$W/missing"; } > "$W/classes.m"
  { echo '.text'; echo '.p2align 2'; grep -v '^_OBJC_' "$W/missing" | while read -r s; do printf '.globl %s\n%s:\n  %s\n  ret\n' "$s" "$s" "$ZERO"; done; } > "$W/functions.s"
  clang -target $ARCH-apple-ios16.0-simulator -isysroot "$SDK" -fobjc-arc -c "$W/classes.m" -o "$W/zz_classes.o"
  clang -target $ARCH-apple-ios16.0-simulator -c "$W/functions.s" -o "$W/zz_functions.o"
  link > "$W/link2.txt" || { echo "does not link"; head -40 "$W/link2.txt"; exit 1; }
}
cp "$N/Info.plist" "$APP/"
(cd "$N/resources" && tar cf - --exclude Frameworks --exclude metal --exclude mcef .) | tar xf - -C "$APP"
xcrun actool "$N/Assets.xcassets" --compile "$APP" --platform iphonesimulator --minimum-deployment-target 16.0 --output-partial-info-plist /dev/null > /dev/null 2>&1 || true
codesign -f -s - "$APP" > /dev/null 2>&1
RUNTIMES=$(xcrun simctl list runtimes iOS | grep -v unavailable | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS[^ ]*' | tail -r)
echo "$ARCH, SDK $(basename "$SDK"), systems:" $RUNTIMES
file "$APP/Crystall" | cut -c1-200
# The newest system that starts on this Mac (some are for Apple's own processors only): sets U
start() {
  local IFS='|' type
  for type in $1; do
    for RUNTIME in $(echo $RUNTIMES | tr ' \n' '||'); do
      U=$(xcrun simctl create "test $2" "$type" "$RUNTIME" 2>/dev/null) || continue
      xcrun simctl boot "$U" 2> "$W/boot.txt" && { echo "$type on $RUNTIME"; return 0; }
      echo "$type does not start on $RUNTIME: $(tail -1 "$W/boot.txt")"
      xcrun simctl delete "$U"
    done
  done
  return 1
}
bad=0; [ -f "$W/broken" ] && bad=1
for device in "$@"; do
  name=$(echo "${device%%|*}" | tr -cd 'A-Za-z0-9')
  start "$device" "$name" || { echo "FAILED $device: no simulator"; bad=1; continue; }
  D="$W/$name"; mkdir -p "$D" "$R/$name"
  xcrun simctl bootstatus "$U" -b > /dev/null
  xcrun simctl status_bar "$U" override --time 9:41 --batteryLevel 100 > /dev/null 2>&1 || true
  xcrun simctl install "$U" "$APP"
  ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
  SIMCTL_CHILD_UITEST_OUT="$D" xcrun simctl launch "$U" "$ID" -AppleLanguages "(en)" > "$D/pid" || { bad=1; cat "$D/pid"; }
  PID=$(awk '{print $2}' "$D/pid")
  last=$SECONDS
  while [ ! -f "$D/done" ] && [ $((SECONDS - last)) -lt 150 ]; do
    if [ -f "$D/ready" ]; then
      shot=$(cat "$D/ready")
      xcrun simctl io "$U" screenshot --type=jpeg "$D/p.jpg" > /dev/null 2>&1
      case $shot in wide*) sips -r 270 "$D/p.jpg" > /dev/null;; esac
      sips -Z 900 -s formatOptions 75 "$D/p.jpg" --out "$R/$name/$shot.jpg" > /dev/null
      rm -f "$D/ready"
      last=$SECONDS
    fi
    kill -0 "$PID" 2>/dev/null || { echo "$device: Crystall ended"; break; }
    sleep 0.05
  done
  [ -f "$D/done" ] || { echo "FAILED $device: stopped after $(ls "$R/$name" | wc -l) pictures"; bad=1; }
  grep -h '^UITEST' "$D/log" | sed 's/^UITEST //' | sort -u > "$R/$name/report.txt"
  tail -60 "$D/log" > "$R/$name/log.txt"
  cp ~/Library/Logs/DiagnosticReports/Crystall*.ips "$R/$name/" 2>/dev/null || true
  xcrun simctl delete "$U" > /dev/null 2>&1 || { xcrun simctl shutdown "$U"; }
  echo "$device: $(ls "$R/$name"/*.jpg | wc -l) pictures, $(wc -l < "$R/$name/report.txt") things that do not fit"
done
exit $bad
