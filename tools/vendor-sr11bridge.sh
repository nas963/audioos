#!/bin/bash
# Audio$OS - kopira izmenjeni UPnP/DLNA bridge za FiiO SR11 (squeeze2upnp + sr11_bridge.patch)
# u vendor/sr11bridge, odakle ga provision.sh ugrađuje u ISO (/usr/local/share/audioos/sr11bridge).
# Na sistemu ga postavlja audioos-sr11-bridge (SR11_BRIDGE=on), samo uz UPnPBridge plugin iste
# verzije na kojoj je bridge izgrađen.
#
#   bash tools/vendor-sr11bridge.sh [folder sa bridge-om]
#
# Podrazumevano: ../Roon/sr11-bridge pored ovog repozitorijuma.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/sr11-bridge}
DST=$REPO/vendor/sr11bridge
BIN=squeeze2upnp-linux-x86_64-static

for f in "$BIN" SHA256SUMS sr11_xml.py UPSTREAM_COMMIT sr11_bridge.patch README.md; do
    [ -f "$SRC/$f" ] || { echo "nema $SRC/$f"; exit 1; }
done
(cd "$SRC" && sha256sum -c --status SHA256SUMS) || { echo "SHA256 provera nije uspela u $SRC"; exit 1; }
# Verzija plugina na kojoj je bridge izgrađen (README: "... (v3.4.10)").
UPNP_VER=$(grep -oE '\(v[0-9]+(\.[0-9]+)+\)' "$SRC/README.md" | head -1 | tr -d '()v')
[ -n "$UPNP_VER" ] || { echo "ne mogu da pročitam verziju plugina iz $SRC/README.md"; exit 1; }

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
