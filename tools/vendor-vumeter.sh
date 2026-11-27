#!/bin/bash
# Audio$OS - kopira sistemski deo plugina VUMeter (servis vumeterd: VU nivoi iz squeezelite-a, talasi
# strimova) u vendor/vumeter, odakle ga provision.sh ugrađuje u ISO. Sam plugin se ne kopira: ugrađuje se iz njegovog LMS repozitorijuma
# (LMS_PLUGINS + LMS_EXTRA_REPOS), pa ga LMS posle sam ažurira. Uzima se poslednji tag (vX.Y.Z)
# ako postoji, inače HEAD.
#
#   bash tools/vendor-vumeter.sh [putanja do repozitorijuma] [tag ili commit]
#
# Podrazumevano: ../Roon/VUMeter-plugin pored ovog repozitorijuma.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/VUMeter-plugin}
git -C "$SRC" fetch -q --tags 2>/dev/null || true    # tagove pravi gh release na GitHub-u
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0 2>/dev/null || echo HEAD)}
DST=$REPO/vendor/vumeter

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "nema commita $REV u $SRC"; exit 1; }
if [ "$REV" = HEAD ] && [ -n "$(git -C "$SRC" status --porcelain -- system)" ]; then
    echo "UPOZORENJE: $SRC ima necommitovane izmene u system - one NISU uključene"
fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" system LICENSE src/VUMeter/install.xml | tar -x -C "$tmp"
VER=$(git -C "$SRC" describe --tags --abbrev=0 "$REV" 2>/dev/null | sed 's/^v//' || true)
[ -n "$VER" ] || VER=$(sed -n 's:.*<version>\([^<]*\)</version>.*:\1:p' "$tmp/src/VUMeter/install.xml" | head -1)
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/system" "$DST/system"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV^{commit}")"
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$VER"
} > "$DST/VERSION"
echo "VUMeter (sistemski deo) -> $DST"
cat "$DST/VERSION"
