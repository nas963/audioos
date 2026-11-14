#!/bin/bash
# Audio$OS - kopira Cast plugin (Cast Now Playing za Lyrion) u vendor/castnowplaying, odakle ga
# provision.sh ugrađuje u ISO. Podrazumevano se uzima poslednje izdanje (tag vX.Y.Z) plugin
# repozitorijuma; verzija iz taga se upisuje u install.xml, kao u release paketu.
#
#   bash tools/vendor-castnowplaying.sh [putanja do Cast-plugin repozitorijuma] [tag ili commit]
#
# Podrazumevano: ../Roon/Cast-plugin pored ovog repozitorijuma, poslednji tag.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/Cast-plugin}
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0)}
DST=$REPO/vendor/castnowplaying

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "nema commita $REV u $SRC"; exit 1; }
VER=$(git -C "$SRC" describe --tags --abbrev=0 "$REV")
VER=${VER#v}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" src/CastNowPlaying LICENSE | tar -x -C "$tmp"
sed -i "s:<version>[^<]*</version>:<version>$VER</version>:" "$tmp/src/CastNowPlaying/install.xml"
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/src/CastNowPlaying" "$DST/CastNowPlaying"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV")"
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$VER"
} > "$DST/VERSION"
echo "CastNowPlaying -> $DST"
cat "$DST/VERSION"
