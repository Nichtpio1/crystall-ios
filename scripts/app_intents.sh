#!/bin/bash
# Crystall's Shortcuts app actions and Home Screen widget (App Intents, WidgetKit), built without Xcode.
#
#   app_intents.sh compile  <build dir> <iOS SDK> <Natives/intents>
#       Swift -> <build>/CrystallIntents.o (linked into Crystall by CMakeLists.txt), plus the
#       "const values" the metadata step reads. Runs before CMake configures the build.
#   app_intents.sh metadata <build dir> <iOS SDK> <Natives/intents>
#       Writes <build>/Crystall.app/Metadata.appintents: the list of actions the Shortcuts app
#       reads, which Xcode would make with appintentsmetadataprocessor. Runs after linking.
#   app_intents.sh widgets  <build dir> <iOS SDK> <Natives/widgets>
#       Builds the widget extension into <build>/Crystall.app/PlugIns/CrystallWidgets.appex,
#       with its own Metadata.appintents. Runs after the metadata step.
#
# Never fails the build: if something here goes wrong, Crystall is built as before, without
# Shortcuts actions or widget, and the reason shows up as an "App Intents" annotation on the run.

mode=$1 build=$2 sdk=$3 src=$4
triple=arm64-apple-ios14.0

note() { echo "::notice title=App Intents::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
warn() { echo "::warning title=App Intents::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
# What this build goes without: the release notes list it (see .github/workflows/build.yml)
left_out() { echo "$1" >> "$build/left-out.txt"; }
# Puts several lines into one annotation (GitHub reads %0A as a line break)
report() {
    local text
    text=$(printf '%s' "$2" | tail -c 3500 | sed -e 's/%/%25/g' -e 's/\r//g' | awk '{printf "%s%%0A", $0}')
    echo "::warning title=App Intents::$1%0A$text"
}

if ! command -v xcrun >/dev/null 2>&1; then
    echo "App Intents: no Xcode tools here, skipped"
    exit 0
fi

# The protocols whose conforming types Xcode records for the metadata step
write_protocols() {
    echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","WidgetConfigurationIntent","ControlConfigurationIntent"]' > "$1"
}

# swift_compile <module> <triple> <source> <object> <const values> [bridging header]
# Compiles with const values if it can, else without. Sets compile_note; returns 1 on failure.
swift_compile() {
    local module=$1 target=$2 source=$3 object=$4 consts=$5 header=$6
    local protocols="$build/$module-protocols.json"
    write_protocols "$protocols"
    rm -f "$object" "$consts"
    local base=(-target "$target" -sdk "$sdk" -module-name "$module" -parse-as-library -swift-version 5 -O -wmo
                -c "$source" -o "$object")
    [ -n "$header" ] && base+=(-import-objc-header "$header")
    # An app extension (the widget) is compiled as one, like Xcode does
    [ -n "$swift_app_extension" ] && base+=(-application-extension)
    local out out2
    if out=$("$swiftc" "${base[@]}" \
        -Xfrontend -const-gather-protocols-file -Xfrontend "$protocols" \
        -Xfrontend -emit-const-values-path -Xfrontend "$consts" 2>&1); then
        echo "$out"
        compile_note="const values $(wc -c < "$consts" 2>/dev/null | tr -d ' ') bytes"
        return 0
    fi
    echo "$out"
    rm -f "$object" "$consts"
    if out2=$("$swiftc" "${base[@]}" 2>&1); then
        echo "$out2"
        compile_note="only without const values: $(echo "$out" | grep -m2 'error:' | tr '\n' ' ')"
        return 0
    fi
    echo "$out2"
    rm -f "$object"
    compile_note=$(echo "$out2" | grep -m3 'error:' | tr '\n' ' ')
    return 1
}

# extract_metadata: writes <m_bundle>/Metadata.appintents for the binary <m_bin>, the way Xcode's
# "Extract App Intents Metadata" step does. Uses m_module, m_bundle, m_bin, m_source, m_consts,
# m_depinfo, m_object, m_deploy, m_bundleid, m_triple, m_marker. Sets m_result; returns 1 on failure.
extract_metadata() {
    m_result=""
    local proc help toolchain xcodever
    proc=$(xcrun --find appintentsmetadataprocessor 2>/dev/null)
    if [ -z "$proc" ]; then m_result="appintentsmetadataprocessor not found"; return 1; fi
    help=$("$proc" --help 2>&1)
    echo "---- appintentsmetadataprocessor --help ----"
    echo "$help" | head -120
    echo "--------------------------------------------"
    toolchain=$(cd "$(dirname "$proc")/../.." && pwd)
    xcodever=$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')

    # The linker's record of what was linked (Xcode passes it as --dependency-file): without
    # AppIntents.framework in it the processor skips the extraction without a word. Should the
    # link not have written one, a minimal record of the same kind stands in.
    local depinfo=$m_depinfo
    if [ -s "$depinfo" ] && LC_ALL=C grep -aq "AppIntents.framework" "$depinfo"; then
        echo "App Intents: linker record $(wc -c < "$depinfo") bytes, lists AppIntents.framework"
    else
        local tbd
        tbd=$(ls "$sdk"/System/Library/Frameworks/AppIntents.framework/AppIntents* 2>/dev/null | head -1)
        [ -n "$tbd" ] || tbd="$sdk/System/Library/Frameworks/AppIntents.framework/AppIntents.tbd"
        depinfo="$build/$m_module-stand-in_dependency_info.dat"
        {
            printf '\000ld64-1\000'
            printf '\020%s\000' "$tbd"
            printf '\020%s\000' "$m_object"
            printf '\100%s\000' "$m_bin"
        } > "$depinfo"
        echo "App Intents: no usable linker record, wrote a minimal one listing $tbd"
    fi

    local lists="$build/$m_module"
    echo "$m_source" > "$lists.SwiftFileList"
    : > "$lists.DependencyMetadataFileList"
    : > "$lists.DependencyStaticMetadataFileList"
    local constlist="$lists.SwiftConstValuesFileList"
    if [ -s "$m_consts" ]; then echo "$m_consts" > "$constlist"; else : > "$constlist"; fi

    # Name / value pairs as Xcode passes them; only those this processor knows are used
    local pairs=(
        --toolchain-dir "$toolchain"
        --module-name "$m_module"
        --sdk-root "$sdk"
        --xcode-version "$xcodever"
        --platform-family iOS
        --deployment-target "$m_deploy"
        --bundle-identifier "$m_bundleid"
        --output "$m_bundle"
        --target-triple "$m_triple"
        --binary-file "$m_bin"
        --dependency-file "$depinfo"
        --stringsdata-file "$lists-ExtractedAppShortcutsMetadata.stringsdata"
        --source-file-list "$lists.SwiftFileList"
        --metadata-file-list "$lists.DependencyMetadataFileList"
        --static-metadata-file-list "$lists.DependencyStaticMetadataFileList"
        --swift-const-vals-list "$constlist"
    )
    local switches=(--deployment-aware-processing --no-app-shortcuts-localization)
    [ -s "$constlist" ] && switches=(--compile-time-extraction "${switches[@]}")

    knows() { [ -z "$help" ] || grep -qE -- "$1([^a-z-]|$)" <<<"$help"; }
    local known=() all=() plain=() i s a
    for ((i = 0; i < ${#pairs[@]}; i += 2)); do
        [ -n "${pairs[i+1]}" ] && knows "${pairs[i]}" && known+=("${pairs[i]}" "${pairs[i+1]}")
    done
    for s in "${switches[@]}"; do knows "$s" && known+=("$s"); done
    for ((i = 0; i < ${#pairs[@]}; i += 2)); do [ -n "${pairs[i+1]}" ] && all+=("${pairs[i]}" "${pairs[i+1]}"); done
    all+=("${switches[@]}")
    for a in "${known[@]}"; do [ "$a" != "--compile-time-extraction" ] && plain+=("$a"); done

    rm -rf "$m_bundle/Metadata.appintents"
    touch "$build/$m_module-metadata-start"
    local outputs=""
    try() {
        local name=$1; shift
        echo "App Intents: running the metadata processor for $m_module ($name)"
        local out code elsewhere
        out=$("$proc" "$@" 2>&1)
        code=$?
        echo "$out" | tail -60
        if [ -d "$m_bundle/Metadata.appintents" ]; then m_result=$name; return 0; fi
        # Written somewhere else? Then it is moved where iOS looks for it
        elsewhere=$(find "$build" "$PWD" -maxdepth 5 -type d -name Metadata.appintents -newer "$build/$m_module-metadata-start" \
            -not -path "$m_bundle/*" -not -path "*/Crystall.app/Metadata.appintents" 2>/dev/null | head -1)
        if [ -n "$elsewhere" ]; then
            echo "App Intents: found it at $elsewhere"
            mv "$elsewhere" "$m_bundle/Metadata.appintents" && { m_result="$name, moved from $elsewhere"; return 0; }
        fi
        outputs="$outputs"$'\n'"--- $name (exit $code):"$'\n'"$(printf '%s' "$out" | tail -n 12)"
        return 1
    }
    try "known options" "${known[@]}" || try "all options" "${all[@]}" || try "without compile-time extraction" "${plain[@]}"

    if [ -z "$m_result" ]; then
        local options
        options=$(echo "$help" | grep -oE -- '--[a-z][a-z-]+' | sort -u | tr '\n' ' ')
        report "the metadata step for $m_module wrote nothing. Linker record: $depinfo. Processor options: $options" "$outputs"
        m_result="nothing written"
        return 1
    fi
    if ! grep -rqs "$m_marker" "$m_bundle/Metadata.appintents"; then
        m_result="$m_result, but without $m_marker: $(cd "$m_bundle/Metadata.appintents" && ls | tr '\n' ' ')"
        return 1
    fi
    return 0
}

swiftc=$(xcrun --sdk iphoneos --find swiftc 2>/dev/null)

case "$mode" in
compile)
    obj="$build/CrystallIntents.o"
    consts="$build/CrystallIntents.swiftconstvalues"
    rm -f "$obj" "$consts" "$build/swift-lib-dir.txt" "$build/intents-link-flags.txt"
    if [ -z "$swiftc" ]; then left_out "Shortcuts app actions"; warn "swiftc not found: no Shortcuts actions in this build"; exit 0; fi
    "$swiftc" --version 2>&1 | head -2
    if ! swift_compile Crystall "$triple" "$src/CrystallIntents.swift" "$obj" "$consts" "$src/CrystallIntentsBridge.h"; then
        left_out "Shortcuts app actions"; warn "Swift compile failed, no Shortcuts actions in this build: $compile_note"
        exit 0
    fi
    echo "App Intents: compiled, $compile_note"

    # Where the Swift back-deployment libraries are, for linking
    libdir="$(dirname "$swiftc")/../lib/swift/iphoneos"
    if [ ! -d "$libdir" ]; then
        rm -f "$obj"
        left_out "Shortcuts app actions"; warn "no Swift library folder at $libdir: no Shortcuts actions in this build"
        exit 0
    fi
    libdir=$(cd "$libdir" && pwd)

    # Link a test program with the same linker and flags as Crystall (see CMakeLists.txt), so a
    # problem here leaves the actions out instead of failing the whole build. It stands in for
    # the launcher's side (CrystallShortcuts.m): every function intents/CrystallIntentsBridge.h names.
    cat > "$build/intents-linktest.m" <<'EOF'
#import <Foundation/Foundation.h>
NSArray *CrystallIntentInstanceNames(void) { return @[]; }
NSArray *CrystallIntentWorlds(void) { return @[]; }
NSArray *CrystallIntentServers(void) { return @[]; }
void CrystallIntentPlay(NSString *instance, NSString *world) {}
void CrystallIntentJoin(NSString *instance, NSString *address) {}
NSArray *CrystallIntentDirectoryNames(void) { return @[]; }
NSArray *CrystallIntentAllInstances(void) { return @[]; }
NSArray *CrystallIntentAllWorlds(void) { return @[]; }
NSArray *CrystallIntentAllServers(void) { return @[]; }
void CrystallIntentStart(NSString *directory, NSString *instance, NSString *world, NSString *server) {}
int main(void) { return 0; }
EOF
    # On macOS Crystall is linked by Apple's linker (lld is only used for Linux hosts)
    test="$build/intents-linktest"
    flagsfile="$build/intents-link-flags.txt"
    # Extra flags, best first: weak Swift concurrency (iOS 15+), and the linker's record of what
    # it linked (-dependency_info, as Xcode does), which the metadata step reads to see that
    # Crystall uses AppIntents.framework
    variants=("weakconc depinfo" "depinfo" "weakconc" "")
    linked=""
    errors=""
    for variant in "${variants[@]}"; do
        extra=()
        flags=()
        for f in $variant; do
            case $f in
            weakconc) extra+=(-Wl,-weak-lswift_Concurrency); flags+=(-Wl,-weak-lswift_Concurrency) ;;
            depinfo) extra+=(-Wl,-dependency_info,"$build/intents-linktest_dependency_info.dat")
                     flags+=(-Wl,-dependency_info,"$build/Crystall_dependency_info.dat") ;;
            esac
        done
        if out=$(xcrun --sdk iphoneos clang -target "$triple" -isysroot "$sdk" -fobjc-arc -ObjC \
            "$build/intents-linktest.m" "$obj" -o "$test" \
            -L"$libdir" -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift \
            -framework Foundation -weak_framework AppIntents "${extra[@]}" 2>&1); then
            echo "$out"
            linked="[$variant]"
            break
        fi
        echo "$out"
        errors="$errors $(echo "$out" | grep -m3 -iE 'error|undefined' | tr '\n' ' ')"
    done
    if [ -n "$linked" ]; then
        loads=$(otool -l "$test" | grep -A2 -E "LC_LOAD_(WEAK_)?DYLIB|LC_RPATH" | grep -E "cmd LC|name |path " \
            | paste - - | grep -iE "swift|AppIntents|WidgetKit|LC_RPATH" | awk '{print $2, $4}' | tr '\n' ';')
        depnote=""
        [ -s "$build/intents-linktest_dependency_info.dat" ] && depnote=", linker record $(wc -c < "$build/intents-linktest_dependency_info.dat" | tr -d ' ') bytes"
        note "test link worked $linked$depnote: $loads"
        echo "$libdir" > "$build/swift-lib-dir.txt"
        : > "$flagsfile"
        for f in "${flags[@]}"; do echo "$f" >> "$flagsfile"; done
    else
        rm -f "$obj"
        left_out "Shortcuts app actions"; warn "the test link failed, no Shortcuts actions in this build:$errors"
    fi
    ;;

metadata)
    app="$build/Crystall.app"
    bin="$app/Crystall"
    if [ ! -f "$build/CrystallIntents.o" ]; then echo "App Intents: no Swift part in this build, skipped"; exit 0; fi
    if ! LC_ALL=C grep -aq 'PlayInstanceIntent' "$bin" 2>/dev/null; then
        left_out "Shortcuts app actions"; warn "the Swift part is not in the Crystall binary: no Shortcuts actions"
        exit 0
    fi
    m_module=Crystall m_bundle=$app m_bin=$bin m_source="$src/CrystallIntents.swift"
    m_consts="$build/CrystallIntents.swiftconstvalues" m_depinfo="$build/Crystall_dependency_info.dat"
    m_object="$build/CrystallIntents.o" m_deploy=14.0 m_bundleid=com.crystall.ios m_triple=$triple
    m_marker=PlayInstanceIntent
    if extract_metadata; then
        files=$(cd "$app/Metadata.appintents" && ls | tr '\n' ' ')
        shortcuts=$(grep -rqs "CrystallAppShortcuts\|Play Instance" "$app/Metadata.appintents" && echo "with" || echo "without")
        joins=$(grep -rqs "JoinServerIntent" "$app/Metadata.appintents" && echo "Join Server listed" || echo "no Join Server")
        note "Metadata.appintents written ($m_result): $files; actions listed ($joins), $shortcuts App Shortcuts tiles"
    else
        left_out "Shortcuts app actions"; warn "Shortcuts actions: $m_result"
    fi
    ;;

widgets)
    # The widget extension: its own small program in Crystall.app/PlugIns, for iOS 17 and newer
    app="$build/Crystall.app"
    appex="$app/PlugIns/CrystallWidgets.appex"
    wtriple=arm64-apple-ios17.0
    obj="$build/CrystallWidgets.o"
    consts="$build/CrystallWidgets.swiftconstvalues"
    depinfo="$build/CrystallWidgets_dependency_info.dat"
    rm -rf "$appex" "$depinfo"
    # Leaves no empty PlugIns folder behind either
    drop_appex() { rm -rf "$appex"; rmdir "$app/PlugIns" 2>/dev/null; }
    if [ -z "$swiftc" ]; then left_out "Home Screen widget"; warn "swiftc not found: no widget in this build"; exit 0; fi
    swift_app_extension=1
    if ! swift_compile CrystallWidgets "$wtriple" "$src/CrystallWidgets.swift" "$obj" "$consts" ""; then
        left_out "Home Screen widget"; warn "widget: Swift compile failed, no widget in this build: $compile_note"
        exit 0
    fi
    mkdir -p "$appex"
    # Linked like Crystall itself, by clang, so the binary records the SDK it was built with (swiftc
    # recorded 17.0, the deployment target, in 1.0b16); swiftc's own link stays as the fallback.
    # It starts in Foundation's NSExtensionMain, as Xcode links every app extension: started from
    # its own main (1.0b16 to 1.0b19) iOS's extension loader stopped it with a trap right away,
    # so the widget never showed up in the gallery
    libdir=$(cd "$(dirname "$swiftc")/../lib/swift/iphoneos" 2>/dev/null && pwd)
    linker=""
    if out=$(xcrun --sdk iphoneos clang -target "$wtriple" -isysroot "$sdk" -fapplication-extension \
        "$obj" -o "$appex/CrystallWidgets" ${libdir:+-L"$libdir"} -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift \
        -framework Foundation -Wl,-e,_NSExtensionMain -Wl,-dependency_info,"$depinfo" 2>&1); then
        linker=clang
    else
        echo "$out"
        clangerr=$(echo "$out" | grep -m3 -iE 'error|undefined' | tr '\n' ' ')
        if out=$("$swiftc" -target "$wtriple" -sdk "$sdk" -application-extension "$obj" -o "$appex/CrystallWidgets" \
            -framework Foundation -Xlinker -e -Xlinker _NSExtensionMain \
            -Xlinker -dependency_info -Xlinker "$depinfo" 2>&1); then
            linker="swiftc (clang failed: $clangerr)"
        fi
    fi
    echo "$out"
    if [ -z "$linker" ]; then
        drop_appex
        left_out "Home Screen widget"; warn "widget: link failed, no widget in this build: $(echo "$out" | grep -m3 -iE 'error|undefined' | tr '\n' ' ')"
        exit 0
    fi
    built=$(otool -l "$appex/CrystallWidgets" 2>/dev/null | grep -A4 LC_BUILD_VERSION | awk '/minos|sdk/ {printf "%s %s ", $1, $2}')
    if nm -u "$appex/CrystallWidgets" 2>/dev/null | grep -q '_NSExtensionMain'; then built="${built}starts in NSExtensionMain"; else built="${built}NOT started by NSExtensionMain"; fi
    # Its Info.plist, with the app's version numbers and the SDK keys Xcode adds
    cp "$src/Info.plist" "$appex/Info.plist"
    for key in CFBundleShortVersionString CFBundleVersion; do
        value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$app/Info.plist" 2>/dev/null)
        [ -n "$value" ] && plutil -replace "$key" -string "$value" "$appex/Info.plist"
    done
    sdkver=$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null)
    sdkbuild=$(xcrun --sdk iphoneos --show-sdk-build-version 2>/dev/null)
    xcodebuildver=$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')
    [ -n "$sdkver" ] && plutil -replace DTPlatformVersion -string "$sdkver" "$appex/Info.plist"
    [ -n "$sdkver" ] && plutil -replace DTSDKName -string "iphoneos$sdkver" "$appex/Info.plist"
    [ -n "$sdkbuild" ] && plutil -replace DTSDKBuild -string "$sdkbuild" "$appex/Info.plist"
    [ -n "$sdkbuild" ] && plutil -replace DTPlatformBuild -string "$sdkbuild" "$appex/Info.plist"
    [ -n "$xcodebuildver" ] && plutil -replace DTXcodeBuild -string "$xcodebuildver" "$appex/Info.plist"
    plutil -replace DTCompiler -string com.apple.compilers.llvm.clang.1_0 "$appex/Info.plist"
    if ! plutil -lint "$appex/Info.plist" >/dev/null; then
        drop_appex
        left_out "Home Screen widget"; warn "widget: its Info.plist is not valid, no widget in this build"
        exit 0
    fi
    # Without its own metadata the widget could not be set up (choosing what it plays)
    m_module=CrystallWidgets m_bundle=$appex m_bin="$appex/CrystallWidgets" m_source="$src/CrystallWidgets.swift"
    m_consts=$consts m_depinfo=$depinfo m_object=$obj m_deploy=17.0 m_bundleid=com.crystall.ios.widgets
    m_triple=$wtriple m_marker=PlayConfiguration
    if extract_metadata; then
        size=$(du -sk "$appex" | awk '{print $1}')
        note "widget built (${size} KB, linked by $linker: $built, $compile_note), Metadata.appintents: $m_result"
    else
        drop_appex
        left_out "Home Screen widget"; warn "widget: no widget in this build, its metadata step failed: $m_result"
    fi
    ;;

*)
    echo "usage: $0 compile|metadata|widgets <build dir> <sdk> <source dir>"
    ;;
esac
exit 0
