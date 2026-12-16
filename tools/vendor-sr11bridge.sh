#!/bin/bash
# Audio$OS - copies the modified UPnP/DLNA bridge for the FiiO SR11 (squeeze2upnp + sr11_bridge.patch)
# to vendor/sr11bridge, from where provision.sh builds it into the ISO (/usr/local/share/audioos/sr11bridge).
# On the system it is put in place by audioos-sr11-bridge:
#   SR11_BRIDGE=on      the current build, only with the UPnPBridge plugin of the version it was built for;
#   SR11_BRIDGE=legacy  the older, tested build (vendor/sr11bridge/legacy) with any plugin version.
#
#   bash tools/vendor-sr11bridge.sh [folder with the bridge] [folder with the legacy build]
#
# Default: ../Roon/sr11-bridge next to this repository, legacy build in its v3.4.10 subfolder.
# The bridge is built with tools/build-sr11bridge.sh. vendor/sr11bridge/README.md and sr11_xml.py are
# kept (they are maintained in this repository, in English; sr11_xml.py is taken from the source folder
# only if it is missing here); the plugin version is read from the source folder's README.md.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/sr11-bridge}
LEGACY=${2:-$SRC/v3.4.10}
DST=$REPO/vendor/sr11bridge
BIN=squeeze2upnp-linux-x86_64-static

# copy_build <source folder> <destination folder>: binary, checksum, patch, upstream commit, VERSION
copy_build() {
    local src=$1 dst=$2 f ver
    for f in "$BIN" SHA256SUMS UPSTREAM_COMMIT sr11_bridge.patch README.md; do
        [ -f "$src/$f" ] || { echo "missing $src/$f"; exit 1; }
    done
    (cd "$src" && sha256sum -c --status SHA256SUMS) || { echo "SHA256 check failed in $src"; exit 1; }
    # The plugin version the bridge was built for (README: "... (v3.4.12)").
    ver=$(grep -oE '\(v[0-9]+(\.[0-9]+)+\)' "$src/README.md" | head -1 | tr -d '()v')
    [ -n "$ver" ] || { echo "cannot read the plugin version from $src/README.md"; exit 1; }
    mkdir -p "$dst"
    cp "$src/$BIN" "$src/SHA256SUMS" "$src/UPSTREAM_COMMIT" "$src/sr11_bridge.patch" "$dst/"
    chmod 755 "$dst/$BIN"
    {
        echo "upnp_version=$ver"
        echo "upstream_commit=$(cat "$src/UPSTREAM_COMMIT")"
        echo "sha256=$(sha256sum "$src/$BIN" | cut -d' ' -f1)"
        echo "date=$(date -r "$src/$BIN" +%Y-%m-%d)"
    } > "$dst/VERSION"
}

[ -d "$LEGACY" ] || { echo "missing the legacy build: $LEGACY"; exit 1; }
keep=$(mktemp -d)
for f in README.md sr11_xml.py; do [ -f "$DST/$f" ] && cp "$DST/$f" "$keep/"; done
[ -f "$keep/sr11_xml.py" ] || cp "$SRC/sr11_xml.py" "$keep/" 2>/dev/null || { echo "missing $SRC/sr11_xml.py"; exit 1; }
rm -rf "$DST"; mkdir -p "$DST"
cp "$keep"/* "$DST/"; rm -rf "$keep"
copy_build "$SRC" "$DST"
copy_build "$LEGACY" "$DST/legacy"
chmod 755 "$DST/sr11_xml.py"
echo "SR11 bridge -> $DST"
cat "$DST/VERSION"
echo "legacy:"
cat "$DST/legacy/VERSION"
