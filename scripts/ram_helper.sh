#!/bin/bash
# More RAM: Crystall.app/Frameworks/CrystallAccount.framework, the Apple ID sign-in that turns on
# Apple's "Increased Memory Limit" for Crystall's App ID (Natives/ramhelper).
#
#   ram_helper.sh <build dir> <iOS SDK> <Natives/ramhelper>
#
# Built with xcodebuild from a small Swift package on top of SideStore's SideSign
# (https://github.com/SideStore/SideSign, AGPL-3.0) and its libraries, all at fixed commits
# (Natives/ramhelper/Package.resolved). Frameworks and Swift libraries it needs are copied next to
# it; their paths inside Crystall.app/Frameworks are listed in <build dir>/account-frameworks.txt
# for signing.
#
# It takes minutes and hardly ever changes, so the result is kept in depends/prebuilt/account together
# with a checksum of everything it is made from, and used again as long as that stays the same.
#
# Never fails the build: if it cannot be built it is left out (Settings then says this build has
# no built-in RAM sign-in), and the reason shows up as a "More RAM" annotation on the run.

build=$1 sdk=$2 src=$3

note() { echo "::notice title=More RAM::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
warn() { echo "::warning title=More RAM::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
left_out() { echo "$1" >> "$build/left-out.txt"; }
report() {
    local text
    text=$(printf '%s' "$2" | tail -c 3500 | sed -e 's/%/%25/g' -e 's/\r//g' | awk '{printf "%s%%0A", $0}')
    echo "::warning title=More RAM::$1%0A$text"
}

app="$build/Crystall.app"
fwdir="$app/Frameworks"
fw="$fwdir/CrystallAccount.framework"
work="$build/ramhelper"
list="$build/account-frameworks.txt"
rm -rf "$fw" "$work" "$list"

if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "More RAM: no Xcode here, skipped"
    exit 0
fi

root=$(cd "$(dirname "$0")/.." && pwd)
kept="$root/depends/prebuilt/account"
stamp=$( { xcodebuild -version; cat "$root/scripts/ram_helper.sh"; cd "$src" && git ls-files -s . ; git diff HEAD -- .; } 2>/dev/null | shasum -a 256 | cut -d' ' -f1)
if [ "$(cat "$kept/stamp" 2>/dev/null)" = "$stamp" ] && [ -f "$kept/Frameworks/CrystallAccount.framework/CrystallAccount" ]; then
    mkdir -p "$fwdir"
    if cp -R "$kept/Frameworks/." "$fwdir/" && cp "$kept/account-frameworks.txt" "$list"; then
        note "CrystallAccount: unchanged, the one built before is used"
        exit 0
    fi
    rm -f "$list"
fi
# Takes out everything this script put into Crystall.app
clean_up() {
    if [ -f "$list" ]; then
        while read -r rel; do rm -rf "$fwdir/${rel%%/*}"; done < "$list"
    fi
    rm -rf "$fw" "$work"
    rm -f "$list"
}
give_up() { left_out "Built-in More RAM sign-in"; warn "$1"; clean_up; exit 0; }
give_up_log() { left_out "Built-in More RAM sign-in"; report "$1" "$2"; clean_up; exit 0; }

cp -R "$src" "$work" || give_up "could not copy Natives/ramhelper"
dd="$work/dd"
flags=(-skipPackagePluginValidation -skipMacroValidation -derivedDataPath "$dd")

start=$(date +%s)
# Resolve first, from the pinned commits
if ! out=$(cd "$work" && xcodebuild -resolvePackageDependencies -scheme CrystallAccount "${flags[@]}" 2>&1); then
    give_up_log "the Swift packages could not be fetched" "$out"
fi
# Every package must still be at its pinned commit
moved=""
for rev in $(grep -o '"revision" : "[0-9a-f]*"\|"revision": "[0-9a-f]*"' "$src/Package.resolved" | grep -o '[0-9a-f]\{40\}'); do
    found=$(find "$dd/SourcePackages" -name Package.resolved -o -name "workspace-state.json" 2>/dev/null | xargs grep -l "$rev" 2>/dev/null | head -1)
    [ -n "$found" ] || moved="$moved $rev"
done
[ -z "$moved" ] || warn "these pinned commits were not used (a newer one was):$moved"

if ! out=$(cd "$work" && xcodebuild build -scheme CrystallAccount -configuration Release \
        -destination 'generic/platform=iOS' "${flags[@]}" \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ONLY_ACTIVE_ARCH=NO \
        IPHONEOS_DEPLOYMENT_TARGET=15.0 SWIFT_TREAT_WARNINGS_AS_ERRORS=NO GCC_TREAT_WARNINGS_AS_ERRORS=NO \
        DEBUG_INFORMATION_FORMAT=dwarf 2>&1); then
    schemes=$(cd "$work" && xcodebuild -list 2>&1 | tail -20)
    give_up_log "CrystallAccount did not build" "$(printf '%s\n' "$out" | grep -E 'error:|warning: .*unavailable|BUILD FAILED' | head -40)
$(printf '%s\n' "$out" | tail -15)
schemes: $schemes"
fi
products="$dd/Build/Products/Release-iphoneos"
built=$(find "$products" -maxdepth 2 -type d -name CrystallAccount.framework | head -1)
[ -n "$built" ] || give_up_log "no CrystallAccount.framework after the build" "$(cd "$products" 2>/dev/null && find . -maxdepth 2 | head -60)"

mkdir -p "$fwdir"
cp -R "$built" "$fw" || give_up "could not copy CrystallAccount.framework"
rm -rf "$fw/_CodeSignature" "$fw/Headers" "$fw/Modules" "$fw/PrivateHeaders"
bin="$fw/CrystallAccount"
[ -f "$bin" ] || give_up "CrystallAccount.framework has no binary"
echo "CrystallAccount.framework/CrystallAccount" > "$list"

# What it links through @rpath must come along: frameworks built next to it, Swift back-deploy libraries
toolchain_lib=$(cd "$(dirname "$(xcrun --sdk iphoneos -f swiftc)")/../lib" 2>/dev/null && pwd)
queue=("$bin")
missing=""
while [ ${#queue[@]} -gt 0 ]; do
    current=${queue[0]}
    queue=("${queue[@]:1}")
    for dep in $(xcrun otool -L "$current" 2>/dev/null | awk 'NR>1 {print $1}' | grep '^@rpath/'); do
        rel=${dep#@rpath/}
        [ -e "$fwdir/$rel" ] && continue
        case "$rel" in
            *.framework/*)
                name=${rel%%.framework/*}
                from=$(find "$products" "$dd/SourcePackages/artifacts" -type d -name "$name.framework" -path "*ios-arm64*" 2>/dev/null | grep -v simulator | head -1)
                [ -n "$from" ] || from=$(find "$products" -maxdepth 2 -type d -name "$name.framework" | head -1)
                if [ -n "$from" ]; then
                    cp -R "$from" "$fwdir/$name.framework"
                    rm -rf "$fwdir/$name.framework/_CodeSignature" "$fwdir/$name.framework/Headers" "$fwdir/$name.framework/Modules"
                    echo "$rel" >> "$list"
                    queue+=("$fwdir/$rel")
                else
                    missing="$missing $rel"
                fi ;;
            *.dylib)
                from=$(find "$products" "$toolchain_lib" -name "$rel" -path "*iphoneos*" 2>/dev/null | head -1)
                [ -n "$from" ] || from=$(find "$products" -name "$rel" 2>/dev/null | head -1)
                if [ -n "$from" ]; then
                    cp "$from" "$fwdir/$rel"
                    echo "$rel" >> "$list"
                    queue+=("$fwdir/$rel")
                else
                    missing="$missing $rel"
                fi ;;
            *) missing="$missing $rel" ;;
        esac
    done
done
[ -z "$missing" ] || give_up "CrystallAccount needs$missing, which the build did not make: left out"

# Crystall loads it from its Frameworks folder
if ! xcrun otool -l "$bin" | grep -A2 LC_RPATH | grep -q '@executable_path/Frameworks'; then
    xcrun install_name_tool -add_rpath @executable_path/Frameworks "$bin" 2>/dev/null
fi
while read -r rel; do
    xcrun strip -x "$fwdir/$rel" 2>/dev/null
done < "$list"
xcrun otool -hv "$bin" | grep -q DYLIB || give_up "CrystallAccount is not a dynamic library"
xcrun nm -gU "$bin" 2>/dev/null | grep -q 'OBJC_CLASS_\$_CrystallAccountBridge' || give_up "CrystallAccount has no CrystallAccountBridge class"

# Licences of what is inside
notices="$fw/THIRD-PARTY-NOTICES.txt"
{
    echo "CrystallAccount.framework contains:"
    echo "- SideSign (https://github.com/SideStore/SideSign), AGPL-3.0"
    echo "- AnisetteKit, GSACryptoKit, CodeSignKit (https://github.com/mahee96), AGPL-3.0"
    echo "- libdeflate (https://github.com/SideStore/libdeflate), MIT"
    echo "- swift-crypto, swift-asn1 (https://github.com/apple), Apache-2.0"
    echo "- Unicorn (https://github.com/mahee96/unicorn), GPL-2.0, if Unicorn.framework is next to it"
    echo "at the commits in Package.resolved of Crystall's Natives/ramhelper. Licence texts below."
} > "$notices"
for dir in "$dd"/SourcePackages/checkouts/*; do
    [ -d "$dir" ] || continue
    for lic in "$dir"/LICENSE* "$dir"/COPYING*; do
        [ -f "$lic" ] || continue
        printf '\n\n===== %s: %s =====\n\n' "$(basename "$dir")" "$(basename "$lic")" >> "$notices"
        cat "$lic" >> "$notices"
    done
done

size=0
while read -r rel; do
    s=$(du -sk "$fwdir/${rel%%/*}" | cut -f1)
    size=$((size + s))
done < "$list"
minos=$(xcrun vtool -show-build "$bin" 2>/dev/null | awk '/minos/ {print $2; exit}')
note "CrystallAccount built (${size} KB with $(tr '\n' ' ' < "$list"), minos ${minos:-?}, $(( $(date +%s) - start ))s)"
# For the next build
rm -rf "$kept"
mkdir -p "$kept/Frameworks"
if while read -r rel; do cp -R "$fwdir/${rel%%/*}" "$kept/Frameworks/" || exit 1; done < "$list" && cp "$list" "$kept/account-frameworks.txt"; then
    echo "$stamp" > "$kept/stamp"
else
    rm -rf "$kept"
fi
rm -rf "$work"
exit 0
