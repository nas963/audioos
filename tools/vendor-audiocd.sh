#!/bin/bash
# Audio$OS - kopira CD plugin (AudioCD za Lyrion) u vendor/audiocd, odakle ga
# provision.sh ugrađuje u ISO. Uzima se poslednji commit plugin repozitorijuma
# (necommitovane izmene se ne prenose).
#
#   bash tools/vendor-audiocd.sh [putanja do CD-plugin repozitorijuma] [commit]
#
# Podrazumevano: ../Roon/CD-plugin pored ovog repozitorijuma, HEAD.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/CD-plugin}
REV=${2:-HEAD}
DST=$REPO/vendor/audiocd

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "nema commita $REV u $SRC"; exit 1; }
if [ -n "$(git -C "$SRC" status --porcelain -- src system)" ]; then
    echo "Napomena: $SRC ima necommitovane izmene - ne prenose se (uzima se $REV)."
fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" src/AudioCD system LICENSE | tar -x -C "$tmp"
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/src/AudioCD" "$DST/AudioCD"
mv "$tmp/system" "$DST/system"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV")"
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$(sed -n 's:.*<version>\(.*\)</version>.*:\1:p' "$DST/AudioCD/install.xml")"
} > "$DST/VERSION"
echo "AudioCD -> $DST"
cat "$DST/VERSION"
