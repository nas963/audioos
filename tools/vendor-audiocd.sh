#!/bin/bash
# Audio$OS - kopira CD plugin (AudioCD za Lyrion) u vendor/audiocd, odakle ga
# provision.sh ugrađuje u ISO. Podrazumevano se uzima poslednje izdanje (tag vX.Y.Z)
# plugin repozitorijuma; verzija iz taga se upisuje u install.xml i Plugin.pm
# ($VERSION), kao u release paketu. Necommitovane izmene se ne prenose.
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
if [ -n "$(git -C "$SRC" status --porcelain -- src system)" ]; then
    echo "Napomena: $SRC ima necommitovane izmene - ne prenose se (uzima se $REV)."
fi
VER=$(git -C "$SRC" describe --tags --abbrev=0 "$REV")
VER=${VER#v}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive "$REV" src/AudioCD system LICENSE | tar -x -C "$tmp"
sed -i "s:<version>[^<]*</version>:<version>$VER</version>:" "$tmp/src/AudioCD/install.xml"
sed -i "s:^our \$VERSION = '[^']*';:our \$VERSION = '$VER';:" "$tmp/src/AudioCD/Plugin.pm"
grep -q "<version>$VER</version>" "$tmp/src/AudioCD/install.xml" || { echo "install.xml: verzija nije upisana"; exit 1; }
grep -q "^our \$VERSION = '$VER';" "$tmp/src/AudioCD/Plugin.pm" || { echo "Plugin.pm: verzija nije upisana"; exit 1; }
rm -rf "$DST"; mkdir -p "$DST"
mv "$tmp/src/AudioCD" "$DST/AudioCD"
mv "$tmp/system" "$DST/system"
mv "$tmp/LICENSE" "$DST/LICENSE"
{
    echo "commit=$(git -C "$SRC" rev-parse --short "$REV^{commit}")"    # ^{commit}: anotiran tag -> commit, ne objekat taga
    echo "date=$(git -C "$SRC" log -1 --format=%cs "$REV")"
    echo "subject=$(git -C "$SRC" log -1 --format=%s "$REV")"
    echo "plugin_version=$VER"
} > "$DST/VERSION"
echo "AudioCD -> $DST"
cat "$DST/VERSION"
