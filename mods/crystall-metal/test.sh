#!/bin/bash
# Used by .github/workflows/metal.yml: builds the engine and plays the scenes.
# test.sh <folder for the results> metal|opengl|shaders|compare
set -e
R="$1"
PART="${2%%-*}"
# shaders-1.21.10: the same with an older Minecraft
OLDER=
case "$2" in *-1.21.*) OLDER="${2#*-}" ;; esac
cd "$(dirname "$0")"
uname -a
if [ "$PART" = opengl ] || [ "$PART" = iris ]; then
  sudo apt-get update -q >/dev/null
  sudo apt-get install -y -q --no-install-recommends xvfb xauth libgl1-mesa-dri libglx-mesa0 imagemagick >/dev/null
else
sw_vers
bash test-tools.sh "$HOME/metal-tools"
B="$HOME/metal-tools"
ls "$B"/lib | grep -iE "shaderc|spirv-cross" || true
mkdir -p build/native
clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  native/crystall_metal.mm native/translate.cpp -o build/native/libcrystallmetal.dylib \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
fi
LIB="$PWD/build/native/libcrystallmetal.dylib"
VERSION=
if [ -n "$OLDER" ]; then
  python3 older.py "$PWD/build/older" "$OLDER"
  VERSION="-Pmc=$OLDER -Psources=$PWD/build/older"
fi

if [ "$PART" = metal ]; then
  mkdir -p build/ios
  (bash ../../scripts/metal_engine.sh "$PWD/build/ios" "$(xcrun --sdk iphoneos --show-sdk-path)" && echo "the iOS engine builds" || echo "THE IOS ENGINE DOES NOT BUILD") > "$R/ios.txt" 2>&1
  tail -1 "$R/ios.txt"
fi

DISPLAY_RUN=
LIMIT=540
# A command that hangs is stopped after some seconds
bounded() { perl -e 'alarm shift; exec @ARGV' "$@"; }
if [ "$PART" = opengl ] || [ "$PART" = iris ]; then
  DISPLAY_RUN="xvfb-run -a"
  # Drawn by the CPU: only the pictures count
  export CRYSTALL_NO_TIMES=1
  LIMIT=900
  [ "$PART" = iris ] && LIMIT=4800 # waits for a hundred frames in each picture
fi
picture() {
  if [ -x /usr/bin/sips ]; then sips -s format jpeg -s formatOptions 80 "$1" --out "$2" >/dev/null; else convert "$1" -quality 80 "$2"; fi
}

# A game that hangs shows where it hangs, and does not take the other results with it
play() {
  # The same message about Metal is kept three times, not once per frame
  ( set -o pipefail; $DISPLAY_RUN gradle runPictures --console=plain -PmetalLib="$2" -PrunDir="run-$1" -Ptimes="$R/times-$1.txt" $VERSION $3 2>&1 \
    | awk '/World loading finished/ {next} {k = $0; gsub(/0x[0-9a-f]+|[0-9]+/, "#", k)} !/MTL|Metal|validat/ || ++seen[k] <= 3 {print; fflush()}' > "$R/game-$1.txt" ) &
  local p=$! t=0 profiled=
  while kill -0 $p 2>/dev/null; do
    sleep 5; t=$((t + 5))
    if [ $t = 120 ] && [ -x /usr/bin/sample ] && ! ls run-$1/screenshots/*.png >/dev/null 2>&1; then
      echo "$1: no picture after $t s"
      for j in $(pgrep -f devlaunchinjector.Main); do bounded 40 sample $j 2 -file "$R/sample-$1-$j.txt" >/dev/null 2>&1 || true; done
    fi
    if [ -z "$profiled" ] && [ -x /usr/bin/sample ] && ls run-$1/screenshots/*title.png >/dev/null 2>&1; then
      profiled=1
      for j in $(pgrep -f devlaunchinjector.Main); do bounded 40 sample $j 3 -file "$R/profile-$1-$j.txt" >/dev/null 2>&1 || true; done
    fi
    if [ $t -ge $LIMIT ]; then
      echo "$1: still running after $t s"
      for j in $(pgrep -f devlaunchinjector.Main); do
        [ -x /usr/bin/sample ] && bounded 30 sample $j 2 -file "$R/sample-$1-$j.txt" >/dev/null 2>&1
        bounded 20 jstack $j > "$R/stack-$1-$j.txt" 2>/dev/null || true
      done
      pkill -9 -f devlaunchinjector.Main || true
      sleep 5; pkill -9 -f gradle; kill $p 2>/dev/null || true
      break
    fi
  done
  wait $p; local e=$?
  mkdir -p "$R/$1"
  for f in run-$1/screenshots/*.png; do [ -f "$f" ] && picture "$f" "$R/$1/$(basename "$f" .png).jpg"; done
  cp run-$1/crash-reports/* "$R/" 2>/dev/null || true
  cp ~/Library/Logs/DiagnosticReports/java* "$R/" 2>/dev/null || true
  cp hs_err* run-$1/hs_err* "$R/" 2>/dev/null || true
  echo "$1 ended with $e"
  return $e
}
set +e
E=0
# Metal's own checks: every mistake is written to the log, and the game goes on
# Not where the speed is measured: the checks cost time
[ "$PART" = shaders ] && export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
case "$PART" in
metal) play metal "$LIB" || E=1 ;;
opengl) play opengl off || E=1 ;;
compare)
# This version and an older one (OLD, a commit), in turns on the same computer: other computers have other speeds
export CRYSTALL_COMPARE=1
HERE="$PWD"
( cd ../.. && git fetch -q --depth 1 origin "$OLD" && git worktree add -q "$HERE/../../../old-version" "$OLD" )
THERE="$(cd ../../../old-version/mods/crystall-metal && pwd)"
rm -rf "$THERE/src/gametest"; cp -R src/gametest "$THERE/src/"; cp build.gradle.kts "$THERE/"
clang++ -std=c++17 -O2 -fobjc-arc -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  "$THERE/native/crystall_metal.mm" "$THERE/native/translate.cpp" -o "$THERE/old.dylib" \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit 2>/dev/null
mkdir -p packs
for slug in bsl-shaders complementary-reimagined makeup-ultra-fast-shaders; do
  url=$(curl -s -A crystall-test "https://api.modrinth.com/v2/project/$slug/version" | python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(f["url"] for x in v if x["version_type"]=="release" for f in x["files"] if f["primary"]))')
  curl -sL -A crystall-test "$url" -o "packs/$slug.zip" || true
done
for n in 1 2; do
  for v in old new; do
    [ $v = old ] && { cd "$THERE"; L="$THERE/old.dylib"; } || { cd "$HERE"; L="$LIB"; }
    mkdir -p run-$v$n/shaderpacks; cp "$HERE"/packs/*.zip run-$v$n/shaderpacks/
    play $v$n "$L" "-Pw=1920 -Ph=1080" || E=1
  done
done
cd "$HERE"
for f in "$R"/times-*.txt; do echo "== $(basename $f .txt)"; cat $f; done > "$R/compare.txt"
;;
shaders|iris)
# Shader packs come straight from where their authors publish them and are not kept
mkdir -p run-shaders/shaderpacks
for slug in ${PACKS:-makeup-ultra-fast-shaders bsl-shaders complementary-reimagined complementary-unbound photon-shader bliss-shader solas-shader}; do
  url=$(curl -s -A crystall-test "https://api.modrinth.com/v2/project/$slug/version" | python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(f["url"] for x in v if x["version_type"]=="release" for f in x["files"] if f["primary"]))')
  echo "$slug: $url"
  curl -sL -A crystall-test "$url" -o "run-shaders/shaderpacks/$slug.zip" || true
done
if [ "$PART" = shaders ]; then
  ( cd run-shaders/shaderpacks && python3 - <<'PY'
import zipfile,re
src='photon-shader.zip'
z=zipfile.ZipFile(src); files={n:z.read(n) for n in z.namelist() if not n.endswith('/')}
def variant(name,**ch):
    out=dict(files)
    for path,fn in ch['edits']:
        k=[n for n in files if n.endswith(path)]; assert k,path
        s=out[k[0]].decode(); r=fn(s); assert r!=s,(name,path); out[k[0]]=r.encode()
    with zipfile.ZipFile('photon-'+name+'.zip','w',zipfile.ZIP_DEFLATED) as o:
        for n,d in out.items(): o.writestr(n,d)
S='shaders/settings.glsl'; F='shaders/program/gbuffers_all_solid.fsh'; V='shaders/program/gbuffers_all_solid.vsh'; E='shaders/program/final.fsh'
view=lambda s: s.replace('#define DEBUG_VIEW DEBUG_VIEW_NONE','#define DEBUG_VIEW DEBUG_VIEW_SAMPLER')
variant('a-gbuffer',edits=[(S,view)])
variant('b-depth',edits=[(S,lambda s: view(s).replace('#define DEBUG_SAMPLER colortex1','#define DEBUG_SAMPLER depthtex1')),(E,lambda s: s.replace('fragment_color = texelFetch(DEBUG_SAMPLER, texel, 0).rgb;','fragment_color = vec3(fract(1.0 / (1.00005 - texelFetch(DEBUG_SAMPLER, texel, 0).r) * 0.02));'))])
variant('c-nodiscard',edits=[(F,lambda s: s.replace('#elif !defined PROGRAM_GBUFFERS_TERRAIN_SOLID','#elif 0'))])
variant('d-notaa',edits=[(S,lambda s: re.sub(r'(?m)^(\s*)#define TAA\b(?!U)',r'\1//#define TAA',s))])
variant('e-plain',edits=[(V,lambda s: s.replace('tbn = get_tbn_matrix();','tbn = mat3(1.0);'))])
PY
  ) || echo "error: variants"
  play shaders "$LIB" -Ppacks=true || E=1
else
  # Iris itself, for pictures to compare with. The Metal mod stays out of the way.
  mkdir -p run-iris/mods
  mv run-shaders/shaderpacks run-iris/
  for slug in sodium iris; do
    url=$(curl -s -A crystall-test -G "https://api.modrinth.com/v2/project/$slug/version" --data-urlencode 'loaders=["fabric"]' --data-urlencode 'game_versions=["1.21.11"]' | python3 -c 'import json,sys; print(next(f["url"] for f in json.load(sys.stdin)[0]["files"] if f["primary"]))')
    echo "$slug: $url"
    curl -sL -A crystall-test "$url" -o "run-iris/mods/$slug.jar"
  done
  python3 - <<'PY'
import json
for f, change in (("fabric.mod.json", lambda d: d.pop("breaks")), ("crystall-metal.mixins.json", lambda d: d.update(client=[], mixins=[]))):
    p = "src/main/resources/" + f
    d = json.load(open(p)); change(d); json.dump(d, open(p, "w"))
PY
  export CRYSTALL_IRIS=1
  play iris off -Ppacks=true || E=1
fi
;;
esac
cat "$R"/times-*.txt 2>/dev/null
exit $E
# tried again
