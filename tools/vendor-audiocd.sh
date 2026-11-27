#!/bin/bash
# Audio$OS - kopira sistemski deo CD plugina (AudioCD za Lyrion: udev pravilo, audiocd-notify servis,
# tmpfiles) u vendor/audiocd, odakle ga provision.sh ugrađuje u ISO. Sam plugin se ne kopira: ugrađuje
# se iz njegovog LMS repozitorijuma (LMS_PLUGINS + LMS_EXTRA_REPOS), pa ga LMS posle sam ažurira.
# Podrazumevano se uzima poslednje izdanje (tag vX.Y.Z); necommitovane izmene se ne prenose.
#
#   bash tools/vendor-audiocd.sh [putanja do CD-plugin repozitorijuma] [tag ili commit]
#
# Podrazumevano: ../Roon/CD-plugin pored ovog repozitorijuma, poslednji tag.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/CD-plugin}
git -C "$SRC" fetch -q --tags 2>/dev/null || true    # tagove pravi gh release na GitHub-u
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0 origin/main 2>/dev/null || git -C "$SRC" describe --tags --abbrev=0)}
DST=$REPO/vendor/audiocd

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "nema commita $REV u $SRC"; exit 1; }
if [ -n "$(git -C "$SRC" status --porcelain -- system)" ]; then
    echo "Napomena: $SRC ima necommitovane izmene - ne prenose se (uzima se $REV)."
fi
VER=$(git -C "$SRC" describe --tags --abbrev=0 "$REV")
VER=${VER#v}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" system LICENSE | tar -x -C "$tmp"
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/system" "$DST/system"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV^{commit}")"    # ^{commit}: anotiran tag -> commit, ne objekat taga
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$VER"
} > "$DST/VERSION"
echo "AudioCD (sistemski deo) -> $DST"
cat "$DST/VERSION"
