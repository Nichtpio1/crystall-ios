#!/bin/bash
# Built-in JIT: Crystall's JIT helper extension and its on-device pairing, built without Xcode.
#
#   jit_helper.sh <build dir> <iOS SDK> <Natives/jithelper>
#
# 1. <build>/Crystall.app/PlugIns/CrystallJITHelper.appex: a small app extension (iOS 17.4+) that
#    attaches a debugger to Crystall through StikJIT (https://github.com/StikDebug/StikJIT, MPL-2.0),
#    compiled here from StikJIT's Swift sources at a fixed commit, with the idevice library
#    (https://github.com/jkcoxson/idevice, MIT) StikJIT ships.
# 2. <build>/Crystall.app/Frameworks/CrystallPairing.framework: pairing the device with Crystall
#    itself on iOS 27+ (Natives/jithelper/CrystallPairing.m), loaded by Crystall only when asked.
#
# Never fails the build: whatever cannot be built is left out (Crystall then asks StikDebug for JIT
# as before), and the reason shows up as a "Built-in JIT" annotation on the run.

build=$1 sdk=$2 src=$3

STIKJIT_REPO=https://github.com/StikDebug/StikJIT
STIKJIT_TAG=2.0.1
STIKJIT_COMMIT=b3e01a30ded4cd0b27cf1b6bd42f123bbdf49c3a
htriple=arm64-apple-ios17.4

note() { echo "::notice title=Built-in JIT::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
warn() { echo "::warning title=Built-in JIT::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
left_out() { echo "$1" >> "$build/left-out.txt"; }
# Several lines in one annotation (GitHub reads %0A as a line break)
report() {
    local text
    text=$(printf '%s' "$2" | tail -c 3500 | sed -e 's/%/%25/g' -e 's/\r//g' | awk '{printf "%s%%0A", $0}')
    echo "::warning title=Built-in JIT::$1%0A$text"
}

if ! command -v xcrun >/dev/null 2>&1; then
    echo "Built-in JIT: no Xcode tools here, skipped"
    exit 0
fi

app="$build/Crystall.app"
appex="$app/PlugIns/CrystallJITHelper.appex"
fw="$app/Frameworks/CrystallPairing.framework"
work="$build/stikjit"
rm -rf "$appex" "$fw" "$work"
drop_appex() { rm -rf "$appex"; rmdir "$app/PlugIns" 2>/dev/null; }
give_up() { left_out "Built-in JIT"; warn "$1"; exit 0; }

swiftc=$(xcrun --sdk iphoneos -f swiftc 2>/dev/null)
[ -n "$swiftc" ] || give_up "swiftc not found: no built-in JIT in this build"

# StikJIT's source at the fixed commit (a moved tag is not used)
if ! out=$(git clone -q --depth 1 --branch "$STIKJIT_TAG" "$STIKJIT_REPO" "$work" 2>&1); then
    give_up "StikJIT $STIKJIT_TAG could not be downloaded: $out"
fi
got=$(git -C "$work" rev-parse HEAD 2>/dev/null)
[ "$got" = "$STIKJIT_COMMIT" ] || give_up "StikJIT $STIKJIT_TAG is commit $got, not $STIKJIT_COMMIT: not used"
# JIT pages above 64 GB (Crystall NX's JIT region): StikJIT writes their address with too few digits
if ! out=$(python3 "$(dirname "$0")/stikjit_wide_addresses.py" "$work/Sources/ScriptRunner.swift" 2>&1); then
    warn "StikJIT's page blessing could not be widened ($out): built-in JIT can't prepare JIT memory above 64 GB (Switch)"
fi
lib="$work/idevice/libidevice_ffi.a"
if [ "$(head -c 7 "$lib" 2>/dev/null)" != '!<arch>' ]; then
    give_up "StikJIT's idevice library is missing or not a static library"
fi

libdir=$(cd "$(dirname "$swiftc")/../lib/swift/iphoneos" 2>/dev/null && pwd)
# What StikJIT's own framework links (its project.yml), IOKit only if this SDK has it
syslibs=(-framework Foundation -framework JavaScriptCore -framework Network -framework Security
         -framework CFNetwork -framework SystemConfiguration -lc++)
[ -e "$sdk/System/Library/Frameworks/IOKit.framework" ] && syslibs+=(-framework IOKit)

sdkver=$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null)
sdkbuild=$(xcrun --sdk iphoneos --show-sdk-build-version 2>/dev/null)
xcodebuildver=$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')
# The app's version numbers and the SDK keys Xcode adds, into the plist $1
stamp_plist() {
    local key value
    for key in CFBundleShortVersionString CFBundleVersion; do
        value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$app/Info.plist" 2>/dev/null)
        [ -n "$value" ] && plutil -replace "$key" -string "$value" "$1"
    done
    [ -n "$sdkver" ] && plutil -replace DTPlatformVersion -string "$sdkver" "$1"
    [ -n "$sdkver" ] && plutil -replace DTSDKName -string "iphoneos$sdkver" "$1"
    [ -n "$sdkbuild" ] && plutil -replace DTSDKBuild -string "$sdkbuild" "$1"
    [ -n "$sdkbuild" ] && plutil -replace DTPlatformBuild -string "$sdkbuild" "$1"
    [ -n "$xcodebuildver" ] && plutil -replace DTXcodeBuild -string "$xcodebuildver" "$1"
    plutil -replace DTCompiler -string com.apple.compilers.llvm.clang.1_0 "$1"
}
licenses() {
    {
        echo "Crystall's built-in JIT uses StikJIT $STIKJIT_TAG ($STIKJIT_REPO, commit $STIKJIT_COMMIT),"
        echo "licensed under the Mozilla Public License 2.0; its source is available there. It includes idevice"
        echo "(https://github.com/jkcoxson/idevice), licensed under the MIT License."
        echo
        cat "$work/LICENSE" 2>/dev/null
    } > "$1/THIRD-PARTY-NOTICES.txt"
}

# 1. The helper: StikJIT's sources (except its IOKit TXM check, see TXMPresence.swift) and Crystall's
sources=()
for f in "$work"/Sources/*.swift; do
    [ "$(basename "$f")" = "ProcessInfo+TXM.swift" ] && continue
    sources+=("$f")
done
sources+=("$src/TXMPresence.swift" "$src/CrystallJITHelper.swift")
obj="$build/CrystallJITHelper.o"
helper_note=""
if ! out=$("$swiftc" -target "$htriple" -sdk "$sdk" -module-name CrystallJITHelper -parse-as-library -swift-version 5 \
    -O -wmo -application-extension -I "$work/idevice" -c "${sources[@]}" -o "$obj" 2>&1); then
    echo "$out"
    report "JIT helper: Swift compile failed, no built-in JIT in this build" "$(echo "$out" | grep -E -m8 'error:')"
    left_out "Built-in JIT"
else
    mkdir -p "$appex"
    # Starts in NSExtensionMain, like every app extension (see the widget in app_intents.sh)
    if out=$(xcrun --sdk iphoneos clang -target "$htriple" -isysroot "$sdk" -fapplication-extension \
        "$obj" "$lib" -o "$appex/CrystallJITHelper" ${libdir:+-L"$libdir"} -L"$sdk/usr/lib/swift" \
        -Wl,-rpath,/usr/lib/swift "${syslibs[@]}" -Wl,-dead_strip -Wl,-e,_NSExtensionMain 2>&1); then
        cp "$src/Info.plist" "$appex/Info.plist"
        stamp_plist "$appex/Info.plist"
        licenses "$appex"
        if ! plutil -lint "$appex/Info.plist" >/dev/null; then
            drop_appex
            left_out "Built-in JIT"; warn "JIT helper: its Info.plist is not valid, no built-in JIT in this build"
        else
            built=$(otool -l "$appex/CrystallJITHelper" 2>/dev/null | grep -A4 LC_BUILD_VERSION | awk '/minos|sdk/ {printf "%s %s ", $1, $2}')
            nm -u "$appex/CrystallJITHelper" 2>/dev/null | grep -q '_NSExtensionMain' && built="${built}starts in NSExtensionMain" || built="${built}NOT started by NSExtensionMain"
            size=$(du -sk "$appex" | awk '{print $1}')
            helper_note="JIT helper built (${size} KB, StikJIT $STIKJIT_TAG, $built)"
        fi
    else
        echo "$out"
        drop_appex
        report "JIT helper: link failed, no built-in JIT in this build" "$(echo "$out" | grep -E -m12 'error|Undefined|undefined|referenced from' )"
        left_out "Built-in JIT"
    fi
fi

# 2. On-device pairing: only useful together with the helper
pair_note=""
if [ -d "$appex" ]; then
    mkdir -p "$fw"
    if out=$(xcrun --sdk iphoneos clang -target "$htriple" -isysroot "$sdk" -fobjc-arc -dynamiclib \
        "$src/CrystallPairing.m" "$lib" -o "$fw/CrystallPairing" \
        -install_name @rpath/CrystallPairing.framework/CrystallPairing \
        "${syslibs[@]}" -Wl,-dead_strip -Wl,-exported_symbol,_CrystallPairingRun 2>&1); then
        cat > "$fw/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>CrystallPairing</string>
	<key>CFBundleIdentifier</key>
	<string>com.crystall.ios.pairing</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>CrystallPairing</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>iPhoneOS</string>
	</array>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>MinimumOSVersion</key>
	<string>17.4</string>
</dict>
</plist>
PLIST
        stamp_plist "$fw/Info.plist"
        licenses "$fw"
        if nm -gU "$fw/CrystallPairing" 2>/dev/null | grep -q '_CrystallPairingRun'; then
            pair_note="on-device pairing built ($(du -sk "$fw" | awk '{print $1}') KB)"
        else
            rm -rf "$fw"
            left_out "On-device pairing"; warn "pairing: CrystallPairingRun is not exported, no on-device pairing in this build"
        fi
    else
        echo "$out"
        rm -rf "$fw"
        report "pairing: link failed, no on-device pairing in this build (importing a pairing file still works)" \
            "$(echo "$out" | grep -E -m12 'error|Undefined|undefined|referenced from')"
        left_out "On-device pairing"
    fi
fi

[ -n "$helper_note" ] && note "$helper_note${pair_note:+; $pair_note}"
rm -rf "$work" "$obj"
exit 0
