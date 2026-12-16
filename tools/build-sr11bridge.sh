#!/bin/bash
# Audio$OS - builds the modified UPnP/DLNA bridge for the FiiO SR11 on a new upstream version
# (philippe44/LMS-uPnP + sr11_bridge.patch), on Linux x86_64 (e.g. WSL Debian: apt install build-essential git).
#
#   bash tools/build-sr11bridge.sh <plugin version, e.g. 3.4.13> [upstream commit] [folder with the bridge]
#
# Upstream has no version tags: without a commit, the commit whose message is the version ("3.4.13") is used.
# The folder with the bridge (default ../Roon/sr11-bridge) gets the new squeeze2upnp-linux-x86_64-static,
# SHA256SUMS, UPSTREAM_COMMIT and sr11_bridge.patch (regenerated against the new version), and the version
# in its README.md; the previous build is moved to v<old version>/ first. Then:
#   bash tools/vendor-sr11bridge.sh
# The patch must apply without conflicts; if not, it has to be ported by hand.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
VER=${1:?usage: build-sr11bridge.sh <plugin version> [upstream commit] [folder]}
REV=${2:-}
SRC=${3:-$REPO/../Roon/sr11-bridge}
SRC=$(cd "$SRC" && pwd)
BIN=squeeze2upnp-linux-x86_64-static
command -v x86_64-linux-gnu-gcc >/dev/null || { echo "x86_64-linux-gnu-gcc is missing (apt install build-essential)"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git clone -q --filter=blob:none https://github.com/philippe44/LMS-uPnP.git "$work/u"
cd "$work/u"
if [ -z "$REV" ]; then
    REV=$(git log --format='%H %s' origin/HEAD | awk -v v="$VER" '$2 == v && NF == 2 {print $1; exit}')
    [ -n "$REV" ] || { echo "no upstream commit named $VER - give the commit"; exit 1; }
fi
git checkout -q "$REV"
REV=$(git rev-parse HEAD)
git submodule update -q --init --depth 1 application/crosstools application/libcodecs application/libpupnp application/libopenssl
git apply "$SRC/sr11_bridge.patch"
(cd application && CFLAGS=-fno-fast-math make CC=x86_64-linux-gnu-gcc HOST=linux PLATFORM=x86_64 -j"$(nproc)" >"$work/build.log" 2>&1) \
    || { tail -30 "$work/build.log"; echo "build failed"; exit 1; }
out=application/bin/$BIN
("./$out" -? 2>&1 || true) | head -1    # the program exits with an error after the usage text
[ "$(strings "$out" | grep -cx sr11_track_overflow)" -gt 0 ] || { echo "the built program has no SR11 options"; exit 1; }

old=$(grep -oE '\(v[0-9]+(\.[0-9]+)+\)' "$SRC/README.md" | head -1 | tr -d '()v')
if [ -n "$old" ] && [ "$old" != "$VER" ]; then
    mkdir -p "$SRC/v$old"
    cp -p "$SRC/$BIN" "$SRC/SHA256SUMS" "$SRC/UPSTREAM_COMMIT" "$SRC/sr11_bridge.patch" "$SRC/README.md" "$SRC/v$old/"
    sed -i "s/(v$old)/(v$VER)/" "$SRC/README.md"
fi
cp "$out" "$SRC/$BIN"
git diff > "$SRC/sr11_bridge.patch"
echo "$REV" > "$SRC/UPSTREAM_COMMIT"
(cd "$SRC" && sha256sum "$BIN" | sed 's/ \*/  /' > SHA256SUMS)
echo "SR11 bridge for UPnPBridge $VER ($REV) -> $SRC"
[ -z "$old" ] || [ "$old" = "$VER" ] || echo "previous build ($old) -> $SRC/v$old"
