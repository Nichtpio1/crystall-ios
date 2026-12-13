#!/bin/bash
# Crystall's Shortcuts app actions (App Intents), built without Xcode.
#
#   app_intents.sh compile  <build dir> <iOS SDK> <Natives/intents>
#       Swift -> <build>/CrystallIntents.o (linked into Crystall by CMakeLists.txt), plus the
#       "const values" the metadata step reads. Runs before CMake configures the build.
#   app_intents.sh metadata <build dir> <iOS SDK> <Natives/intents>
#       Writes <build>/Crystall.app/Metadata.appintents: the list of actions the Shortcuts app
#       reads, which Xcode would make with appintentsmetadataprocessor. Runs after linking.
#
# Never fails the build: if something here goes wrong, Crystall is built as before, without
# Shortcuts actions, and the reason shows up as an "App Intents" annotation on the run.

mode=$1 build=$2 sdk=$3 src=$4
triple=arm64-apple-ios14.0

note() { echo "::notice title=App Intents::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
warn() { echo "::warning title=App Intents::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }

if ! command -v xcrun >/dev/null 2>&1; then
    echo "App Intents: no Xcode tools here, skipped"
    exit 0
fi

case "$mode" in
compile)
    obj="$build/CrystallIntents.o"
    consts="$build/CrystallIntents.swiftconstvalues"
    rm -f "$obj" "$consts" "$build/swift-lib-dir.txt"
    swiftc=$(xcrun --sdk iphoneos --find swiftc 2>/dev/null)
    if [ -z "$swiftc" ]; then warn "swiftc not found: no Shortcuts actions in this build"; exit 0; fi
    "$swiftc" --version 2>&1 | head -2

    # The protocols whose conforming types Xcode records for the metadata step
    protocols="$build/appintents-protocols.json"
    echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider"]' > "$protocols"

    base=(-target "$triple" -sdk "$sdk" -module-name Crystall -parse-as-library -swift-version 5 -O -wmo
          -import-objc-header "$src/CrystallIntentsBridge.h" -c "$src/CrystallIntents.swift" -o "$obj")
    if out=$("$swiftc" "${base[@]}" \
        -Xfrontend -const-gather-protocols-file -Xfrontend "$protocols" \
        -Xfrontend -emit-const-values-path -Xfrontend "$consts" 2>&1); then
        echo "$out"
        echo "App Intents: compiled, const values $(wc -c < "$consts" 2>/dev/null || echo missing) bytes"
    else
        echo "$out"
        rm -f "$obj" "$consts"
        if out2=$("$swiftc" "${base[@]}" 2>&1); then
            echo "$out2"
            warn "compiled only without const values: $(echo "$out" | grep -m2 'error:')"
        else
            echo "$out2"
            rm -f "$obj"
            warn "Swift compile failed, no Shortcuts actions in this build: $(echo "$out2" | grep -m3 'error:')"
            exit 0
        fi
    fi

    # Where the Swift back-deployment libraries are, for linking
    libdir="$(dirname "$swiftc")/../lib/swift/iphoneos"
    if [ ! -d "$libdir" ]; then
        rm -f "$obj"
        warn "no Swift library folder at $libdir: no Shortcuts actions in this build"
        exit 0
    fi
    libdir=$(cd "$libdir" && pwd)

    # Link a test program with the same linker and flags as Crystall (see CMakeLists.txt), so a
    # problem here leaves the actions out instead of failing the whole build
    cat > "$build/intents-linktest.m" <<'EOF'
#import <Foundation/Foundation.h>
NSArray *CrystallIntentInstanceNames(void) { return @[]; }
NSArray *CrystallIntentWorlds(void) { return @[]; }
void CrystallIntentPlay(NSString *instance, NSString *world) {}
int main(void) { return 0; }
EOF
    # On macOS Crystall is linked by Apple's linker (lld is only used for Linux hosts)
    test="$build/intents-linktest"
    rm -f "$build/swift-weak-concurrency.txt"
    linked=""
    errors=""
    for weakconc in 1 0; do
        extra=()
        [ "$weakconc" = 1 ] && extra=(-Wl,-weak-lswift_Concurrency)
        if out=$(xcrun --sdk iphoneos clang -target "$triple" -isysroot "$sdk" -fobjc-arc -ObjC \
            "$build/intents-linktest.m" "$obj" -o "$test" \
            -L"$libdir" -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift \
            -framework Foundation -weak_framework AppIntents "${extra[@]}" 2>&1); then
            echo "$out"
            linked=$weakconc
            break
        fi
        echo "$out"
        errors="$errors $(echo "$out" | grep -m3 -iE 'error|undefined' | tr '\n' ' ')"
    done
    if [ -n "$linked" ]; then
        loads=$(otool -l "$test" | grep -A2 -E "LC_LOAD_(WEAK_)?DYLIB|LC_RPATH" | grep -E "cmd LC|name |path " \
            | paste - - | grep -iE "swift|AppIntents|LC_RPATH" | awk '{print $2, $4}' | tr '\n' ';')
        note "test link worked (weak concurrency: $linked): $loads"
        echo "$libdir" > "$build/swift-lib-dir.txt"
        [ "$linked" = 1 ] && echo 1 > "$build/swift-weak-concurrency.txt"
    else
        rm -f "$obj"
        warn "the test link failed, no Shortcuts actions in this build:$errors"
    fi
    ;;

metadata)
    app="$build/Crystall.app"
    bin="$app/Crystall"
    if [ ! -f "$build/CrystallIntents.o" ]; then echo "App Intents: no Swift part in this build, skipped"; exit 0; fi
    if ! LC_ALL=C grep -aq 'PlayInstanceIntent' "$bin" 2>/dev/null; then
        warn "the Swift part is not in the Crystall binary: no Shortcuts actions"
        exit 0
    fi
    loads=$(otool -l "$bin" | grep -A2 -E "LC_LOAD_(WEAK_)?DYLIB|LC_RPATH" | grep -E "cmd LC|name |path " \
        | paste - - | grep -iE "swift|AppIntents|LC_RPATH" | awk '{print $2, $4}' | tr '\n' ';')
    note "Crystall binary loads: $loads"
    proc=$(xcrun --find appintentsmetadataprocessor 2>/dev/null)
    if [ -z "$proc" ]; then warn "appintentsmetadataprocessor not found: no Shortcuts actions"; exit 0; fi
    help=$("$proc" --help 2>&1)
    echo "---- appintentsmetadataprocessor --help ----"
    echo "$help" | head -120
    echo "--------------------------------------------"

    toolchain=$(cd "$(dirname "$proc")/../.." && pwd)
    xcodever=$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')
    echo "$src/CrystallIntents.swift" > "$build/intents.SwiftFileList"
    : > "$build/intents.DependencyMetadataFileList"
    : > "$build/intents.DependencyStaticMetadataFileList"
    constlist="$build/intents.SwiftConstValuesFileList"
    if [ -s "$build/CrystallIntents.swiftconstvalues" ]; then
        echo "$build/CrystallIntents.swiftconstvalues" > "$constlist"
    else
        : > "$constlist"
    fi

    # Name / value pairs as Xcode passes them; only those this processor knows are used
    pairs=(
        --toolchain-dir "$toolchain"
        --module-name Crystall
        --sdk-root "$sdk"
        --xcode-version "$xcodever"
        --platform-family iOS
        --deployment-target 14.0
        --bundle-identifier com.crystall.ios
        --output "$app"
        --target-triple "$triple"
        --binary-file "$bin"
        --dependency-file "$build/intents_dependency_info.dat"
        --stringsdata-file "$build/ExtractedAppShortcutsMetadata.stringsdata"
        --source-file-list "$build/intents.SwiftFileList"
        --metadata-file-list "$build/intents.DependencyMetadataFileList"
        --static-metadata-file-list "$build/intents.DependencyStaticMetadataFileList"
        --swift-const-vals-list "$constlist"
    )
    switches=(--deployment-aware-processing --no-app-shortcuts-localization)
    [ -s "$constlist" ] && switches=(--compile-time-extraction "${switches[@]}")

    knows() { [ -z "$help" ] || grep -qE -- "$1([^a-z-]|$)" <<<"$help"; }
    known=()
    for ((i = 0; i < ${#pairs[@]}; i += 2)); do
        [ -n "${pairs[i+1]}" ] && knows "${pairs[i]}" && known+=("${pairs[i]}" "${pairs[i+1]}")
    done
    for s in "${switches[@]}"; do knows "$s" && known+=("$s"); done
    all=()
    for ((i = 0; i < ${#pairs[@]}; i += 2)); do [ -n "${pairs[i+1]}" ] && all+=("${pairs[i]}" "${pairs[i+1]}"); done
    all+=("${switches[@]}")
    plain=()
    for a in "${known[@]}"; do [ "$a" != "--compile-time-extraction" ] && plain+=("$a"); done

    rm -rf "$app/Metadata.appintents"
    result=""
    try() {
        local name=$1; shift
        echo "App Intents: running the metadata processor ($name)"
        if out=$("$proc" "$@" 2>&1); then
            echo "$out" | tail -40
            if [ -d "$app/Metadata.appintents" ]; then result=$name; return 0; fi
            echo "App Intents: no Metadata.appintents after $name"
        else
            echo "$out" | tail -60
            lasterror=$(echo "$out" | grep -iE "error|unknown|missing|required" | head -3)
        fi
        return 1
    }
    try "known options" "${known[@]}" || try "all options" "${all[@]}" || try "without compile-time extraction" "${plain[@]}"

    if [ -z "$result" ]; then
        warn "the metadata step failed, so the Shortcuts app will not list Crystall's actions: ${lasterror:-see the Build step log}"
        exit 0
    fi
    files=$(cd "$app/Metadata.appintents" && ls | tr '\n' ' ')
    if grep -rqs "PlayInstanceIntent" "$app/Metadata.appintents"; then
        shortcuts=$(grep -rqs "CrystallAppShortcuts\|Play Instance" "$app/Metadata.appintents" && echo "with" || echo "without")
        note "Metadata.appintents written ($result): $files; actions listed, $shortcuts App Shortcuts tiles"
    else
        warn "Metadata.appintents written ($result) but without Crystall's actions: $files"
    fi
    ;;

*)
    echo "usage: $0 compile|metadata <build dir> <sdk> <intents dir>"
    ;;
esac
exit 0
