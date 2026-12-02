#!/bin/bash
# Audio$OS - copies the system part of the VUMeter plugin (the vumeterd service: VU levels from squeezelite, waveforms
# of streams) to vendor/vumeter, from where provision.sh builds it into the ISO. The plugin itself is not copied: it is built in from its LMS repository
# (LMS_PLUGINS + LMS_EXTRA_REPOS), so LMS then updates it itself. The latest tag (vX.Y.Z) is taken
# if there is one, otherwise HEAD.
#
#   bash tools/vendor-vumeter.sh [path to the repository] [tag or commit]
#
# Default: ../Roon/VUMeter-plugin next to this repository.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/VUMeter-plugin}
git -C "$SRC" fetch -q --tags 2>/dev/null || true    # the tags are made by gh release on GitHub
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0 2>/dev/null || echo HEAD)}
DST=$REPO/vendor/vumeter

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "no commit $REV in $SRC"; exit 1; }
if [ "$REV" = HEAD ] && [ -n "$(git -C "$SRC" status --porcelain -- system)" ]; then
    echo "WARNING: $SRC has uncommitted changes in system - they are NOT included"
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
echo "VUMeter (system part) -> $DST"
cat "$DST/VERSION"
