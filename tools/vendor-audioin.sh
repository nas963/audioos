#!/bin/bash
# Audio$OS - kopira plugin AudioIn u vendor/audioin, odakle ga provision.sh
# ugrađuje u ISO (u /var/lib/squeezeboxserver/Plugins, na /data - ne u /usr/share, koji je
# na Audio$OS-u samo za čitanje). Uzima se poslednji tag (vX.Y.Z) ako postoji, inače HEAD;
# verzija je ona iz install.xml. Uz plugin ide i system/ (tmpfiles za /run/audioin).
#
#   bash tools/vendor-audioin.sh [putanja do repozitorijuma] [tag ili commit]
#
# Podrazumevano: ../Roon/AudioIn-plugin pored ovog repozitorijuma.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/AudioIn-plugin}
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0 2>/dev/null || echo HEAD)}
DST=$REPO/vendor/audioin

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "nema commita $REV u $SRC"; exit 1; }
if [ "$REV" = HEAD ] && [ -n "$(git -C "$SRC" status --porcelain -- src/AudioIn)" ]; then
    echo "UPOZORENJE: $SRC ima necommitovane izmene u src/AudioIn - one NISU uključene"
fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" src/AudioIn system LICENSE | tar -x -C "$tmp"
VER=$(sed -n 's:.*<version>\([^<]*\)</version>.*:\1:p' "$tmp/src/AudioIn/install.xml" | head -1)
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/src/AudioIn" "$DST/AudioIn"
mv "$tmp/system" "$DST/system"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV")"
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$VER"
} > "$DST/VERSION"
echo "AudioIn -> $DST"
cat "$DST/VERSION"
