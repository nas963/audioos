#!/bin/bash
# Audio$OS - copies the modified UPnP/DLNA bridge for the FiiO SR11 (squeeze2upnp + sr11_bridge.patch)
# to vendor/sr11bridge, from where provision.sh builds it into the ISO (/usr/local/share/audioos/sr11bridge).
# On the system it is put in place by audioos-sr11-bridge (SR11_BRIDGE=on), only with the UPnPBridge plugin of the
# version the bridge was built for.
#
#   bash tools/vendor-sr11bridge.sh [folder with the bridge]
#
# Default: ../Roon/sr11-bridge next to this repository.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/sr11-bridge}
DST=$REPO/vendor/sr11bridge
BIN=squeeze2upnp-linux-x86_64-static

for f in "$BIN" SHA256SUMS sr11_xml.py UPSTREAM_COMMIT sr11_bridge.patch README.md; do
    [ -f "$SRC/$f" ] || { echo "missing $SRC/$f"; exit 1; }
done
(cd "$SRC" && sha256sum -c --status SHA256SUMS) || { echo "SHA256 check failed in $SRC"; exit 1; }
# The plugin version the bridge was built for (README: "... (v3.4.10)").
UPNP_VER=$(grep -oE '\(v[0-9]+(\.[0-9]+)+\)' "$SRC/README.md" | head -1 | tr -d '()v')
[ -n "$UPNP_VER" ] || { echo "cannot read the plugin version from $SRC/README.md"; exit 1; }

rm -rf "$DST"; mkdir -p "$DST"
cp "$SRC/$BIN" "$SRC/SHA256SUMS" "$SRC/sr11_xml.py" "$SRC/UPSTREAM_COMMIT" "$SRC/sr11_bridge.patch" "$SRC/README.md" "$DST/"
chmod 755 "$DST/$BIN" "$DST/sr11_xml.py"
{
    echo "upnp_version=$UPNP_VER"
    echo "upstream_commit=$(cat "$SRC/UPSTREAM_COMMIT")"
    echo "sha256=$(sha256sum "$SRC/$BIN" | cut -d' ' -f1)"
    echo "date=$(date -r "$SRC/$BIN" +%Y-%m-%d)"
} > "$DST/VERSION"
echo "SR11 bridge -> $DST"
cat "$DST/VERSION"
