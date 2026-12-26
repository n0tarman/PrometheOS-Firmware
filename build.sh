#!/bin/bash
# Builds the PrometheOS Xenium flash images and the PrometheOS Tools XBE from WSL.
# Uses the VC7.1 compiler and libraries from the classic RXDK; VS2003 is not needed.
#
#   ./build.sh            build both
#   ./build.sh xenium     prometheos-xenium.bin and prometheos-xenium-4mb.bin
#   ./build.sh tools      prometheos-tools.xbe
#
# Output: PrometheOSUtility/Build
# Needs:  Input/prometheos-xenium.bin (the bootloader is taken from it) for xenium
# Env:    JOBS (parallel compiles, default 8), RXDK (xbox folder), DOTNET (dotnet.exe)
set -euo pipefail
export LC_ALL=C

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC=$ROOT/PrometheOSXbe/PrometheOSXbe
UTIL=$ROOT/PrometheOSUtility
RXDK=${RXDK:-/mnt/c/Program Files (x86)/RXDK/xbox}
DOTNET=${DOTNET:-/mnt/c/Program Files/dotnet/dotnet.exe}
JOBS=${JOBS:-8}

die() { echo "error: $*" >&2; exit 1; }

# Going through /init works even when WSL's .exe association is missing.
win() { /init "$1" "$@" </dev/null; }

case ${1:-all} in
    all)          targets=(Xenium Tools) ;;
    xenium)       targets=(Xenium) ;;
    tools)        targets=(Tools) ;;
    *)            sed -n '2,12s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 1 ;;
esac

for f in "$RXDK/bin/vc71/CL.Exe" "$RXDK/bin/vc71/Link.Exe" "$RXDK/bin/imagebld.exe" "$DOTNET"; do
    [ -f "$f" ] || die "not found: $f"
done
if [[ " ${targets[*]} " == *" Xenium "* ]]; then
    [ -f "$ROOT/Input/prometheos-xenium.bin" ] || die "Input/prometheos-xenium.bin is missing"
fi

INCLUDE=$(wslpath -w "$RXDK/include")
LIB=$(wslpath -w "$RXDK/lib")
export INCLUDE LIB WSLENV="INCLUDE:LIB${WSLENV:+:$WSLENV}"

CFLAGS="/nologo /c /O1 /Os /Oy /G6 /GF /MT /GS /Gy /arch:SSE /W3 /EHsc /DNDEBUG /D_XBOX"
LIBS="dsound.lib xapilib.lib d3d8.lib d3dx8.lib xgraphics.lib dmusic.lib xacteng.lib xsndtrk.lib xvoice.lib xonline.lib xboxkrnl.lib xmv.lib"

compile_one() {
    local rel=${1#.\\} name log
    name=${rel%.*}; name=${name//\\/_}
    log=$OBJ/$name.log
    # shellcheck disable=SC2086
    if ! win "$RXDK/bin/vc71/CL.Exe" $CFLAGS "/D$DEFINE" "/Fo$WOBJ\\$name.obj" "$rel" >"$log" 2>&1; then
        echo "FAILED: $rel"
        grep -E 'error' "$log" || cat "$log"
        return 1
    fi
}
export -f compile_one win
export RXDK CFLAGS

build_xbe() {
    local target=$1 name title extra=() files
    case $target in
        Xenium) name=PrometheOS;       title="PrometheOS" ;;
        Tools)  name=PrometheOS-Tools; title="PrometheOS Tools"; extra=(/TITLEIMAGE:titleimage.xpr) ;;
    esac
    local out=$SRC/Release-$target
    export OBJ=$out/obj DEFINE=${target^^}
    rm -rf "$OBJ"
    mkdir -p "$OBJ"
    WOBJ=$(wslpath -w "$OBJ"); export WOBJ

    mapfile -t files < <(grep -oiE 'RelativePath="[^"]+\.(cpp|c)"' "$SRC/PrometheOSXbe.vcproj" | cut -d'"' -f2)
    [ ${#files[@]} -gt 0 ] || die "no source files found in PrometheOSXbe.vcproj"
    echo "== $target: compiling ${#files[@]} files"
    cd "$SRC"
    printf '%s\0' "${files[@]}" | xargs -0 -n1 -P "$JOBS" bash -c 'compile_one "$1"' _ ||
        die "$target: compile failed"

    echo "== $target: linking"
    cp "$SRC/titleimage.xpr" "$OBJ/"
    cd "$OBJ"
    # shellcheck disable=SC2086
    win "$RXDK/bin/vc71/Link.Exe" /nologo /subsystem:xbox /fixed:no /incremental:no /machine:I386 \
        /OPT:REF /OPT:ICF "/out:$name.exe" *.obj $LIBS || die "$target: link failed"
    win "$RXDK/bin/imagebld.exe" /NOLOGO /NOLIBWARN /STACK:0x20000 /DONTMODIFYHD /DONTMOUNTUD /TESTXBEVERSION:1 \
        "/IN:$name.exe" "/OUT:$name.xbe" "/TESTNAME:$title" "${extra[@]}" || die "$target: imagebld failed"
    [ -s "$name.xbe" ] || die "$target: no XBE was produced"
    cp "$name.xbe" "$out/"
}

build_packer() {
    echo "== Building packer"
    # LZXToolkit 1.0.2 ships without its native library, so use 1.0.1 for this build only.
    local props=$UTIL/PrometheOSPacker/obj/lzx-version.targets
    mkdir -p "${props%/*}"
    echo '<Project><ItemGroup><PackageReference Update="LZXToolkit" Version="1.0.1" /></ItemGroup></Project>' >"$props"
    cd "$UTIL/PrometheOSPacker"
    win "$DOTNET" build -c Release -v quiet -nologo -clp:ErrorsOnly \
        "-p:CustomAfterMicrosoftCommonTargets=$(wslpath -w "$props")" || die "packer build failed"
}

package() {
    local target=$1 f
    shift
    echo "== $target: packaging"
    mkdir -p "$UTIL/Build"
    # The packer exits 0 on some errors, so check that it really wrote the files.
    rm -f "${@/#/$UTIL/Build/}"
    win "$DOTNET" "$(wslpath -w "$UTIL/PrometheOSPacker/bin/Release/net6.0/PrometheOSPacker.dll")" \
        --package-only "$target" || die "$target: packaging failed"
    for f in "$@"; do [ -s "$UTIL/Build/$f" ] || die "$target: $f was not produced"; done
}

for t in "${targets[@]}"; do build_xbe "$t"; done
build_packer
outputs=()
for t in "${targets[@]}"; do
    case $t in
        Xenium) files=(prometheos-xenium.bin prometheos-xenium-4mb.bin) ;;
        Tools)  files=(prometheos-tools.xbe) ;;
    esac
    package "$t" "${files[@]}"
    outputs+=("${files[@]}")
done

echo "== Done"
cd "$UTIL/Build"
ls -l "${outputs[@]}"
