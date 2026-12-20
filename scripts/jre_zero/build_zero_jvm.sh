#!/bin/bash
# Builds HotSpot's Zero VM for iOS arm64: its interpreter is plain C++ and makes no machine code at run
# time, so it runs without JIT. Crystall's "No JIT" setting loads it instead of Java 21's normal VM
# (lib/zero/libjvm.dylib next to lib/server/libjvm.dylib); everything else of Java 21 stays as it is.
# The JDK sources and iOS patches are the ones Crystall's Java 21 comes from (AngelAuraMC's openjdk build).
#
# Usage: build_zero_jvm.sh <output.zip>     (on macOS with Xcode; JAVA_HOME = a JDK 21 to build with)
set -euo pipefail

out=$1
buildrepo=https://github.com/AngelAuraMC/angelauramc-openjdk-build
buildrev=3f41bcabf703fc5bfd75492b0ed713a73dd86541
jdktag=jdk-21.0.8+7
ffiver=3.4.6
here=$(cd "$(dirname "$0")" && pwd)
work=$PWD/zero-work
jobs=$(sysctl -n hw.ncpu)

rm -rf "$work"
mkdir -p "$work"
cd "$work"

echo "== Sources"
git clone -q --branch duy/buildjre17-21-25-ios "$buildrepo" build
cd build
git checkout -q "$buildrev"
git clone -q --branch "$jdktag" --depth 1 https://github.com/openjdk/jdk21u openjdk-21
curl -fsSL --retry 5 -o cups.tgz https://github.com/apple/cups/releases/download/v2.2.4/cups-2.2.4-source.tar.gz
tar xf cups.tgz && rm cups.tgz
curl -fsSL --retry 5 -o ffi.tgz "https://github.com/libffi/libffi/releases/download/v$ffiver/libffi-$ffiver.tar.gz"
tar xf ffi.tgz && rm ffi.tgz

# Only the base iOS patch: the second one (mirror mapping) is for the JIT compilers, which Zero leaves out
mkdir -p ../unused-patches
mv patches/jre_21/ios/2_mirror_mapping.diff ../unused-patches/ 2>/dev/null || true

export CI=1 BUILD_IOS=1 J316SAP=1 TARGET_VERSION=21 TARGET_JDK=aarch64 TARGET=aarch64-apple-ios JVM_VARIANTS=zero
# Their scripts read variables that may be unset (they fill in defaults), so no -u from here on
set +u
. ./setdevkitpath.sh
chmod +x ios-arm64-clang ios-arm64-clang++ macos-host-cc

echo "== libffi (static: Zero calls native methods through it)"
(
    cd "libffi-$ffiver"
    ./configure --host=aarch64-apple-darwin --prefix="$work/ffi" --enable-static --disable-shared \
        --disable-docs --disable-multi-os-directory CC="$CC" CFLAGS="-O3" \
        gcc_cv_as_cfi_pseudo_op=no  # new Apple assemblers reject the CFI lines of its aarch64 code (sysv.S)
    make -j"$jobs"
    make install
)
rm -f "$work"/ffi/lib/libffi*.dylib

echo "== Configure and build HotSpot (Zero)"
# Their JDK build script, changed for Zero: the zero feature stays on, libffi is given, the build JDK is
# JAVA_HOME, and only HotSpot is built (the rest of Java 21 comes with Crystall already)
script=6_buildjdk.sh
python3 - "$script" "$work/ffi" <<'EOF'
import sys
path, ffi = sys.argv[1], sys.argv[2]
s = open(path).read()
def rep(old, new, count=1):
    global s
    if s.count(old) != count:
        sys.exit(f"6_buildjdk.sh is not as expected: {old!r} found {s.count(old)} times")
    s = s.replace(old, new)
rep("--with-jvm-features=-dtrace,-zero,-vm-structs,-epsilongc", "--with-jvm-features=-dtrace,-vm-structs,-epsilongc")
rep("--with-jvm-variants=$JVM_VARIANTS \\", f"--with-jvm-variants=$JVM_VARIANTS \\\n    --with-libffi={ffi} \\")
rep("$(/usr/libexec/java_home -v $TARGET_VERSION)", "$JAVA_HOME")
rep("make JOBS=$jobs images", "make JOBS=$jobs hotspot", 2)
# After their iOS patches: Zero makes no machine code, so it needs no W^X switch (macOS only, not on iOS)
mv_line = "  mv ${desktop_mac}_NOTIOS/native/libjsound ${desktop_mac}/native/\n"
rep(mv_line, mv_line + "  perl -pi -e 's/^(\\s*)pthread_jit_write_protect_np\\(mode == WXExec\\);/$1(void)mode;/' src/hotspot/os_cpu/bsd_zero/os_bsd_zero.cpp\n")
open(path, "w").write(s)
EOF
bash "$script"

echo "== Result"
lib=$(find openjdk-21/build -path '*support/modules_libs/java.base/zero/libjvm.dylib' | head -1)
[ -n "$lib" ] || lib=$(find openjdk-21/build -name libjvm.dylib -path '*zero*' | head -1)
if [ -z "$lib" ]; then
    echo "error: no Zero libjvm.dylib was built"
    exit 1
fi
echo "$lib"
otool -L "$lib"
if otool -L "$lib" | grep -q libffi; then
    echo "error: libjvm links libffi as a library; it has to be built in"
    exit 1
fi
mkdir -p "$work/pkg/zero"
cp "$lib" "$work/pkg/zero/libjvm.dylib"
strip -x "$work/pkg/zero/libjvm.dylib" || true
printf '%s\n' "$jdktag" > "$work/pkg/zero/VERSION"
rm -f "$out"
(cd "$work/pkg" && zip -qr "$out" zero)
ls -l "$out"
