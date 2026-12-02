#!/bin/bash
# Audio$OS - copies the system part of the CD plugin (AudioCD for Lyrion: udev rule, audiocd-notify service,
# tmpfiles) to vendor/audiocd, from where provision.sh builds it into the ISO. The plugin itself is not copied: it is
# built in from its LMS repository (LMS_PLUGINS + LMS_EXTRA_REPOS), so LMS then updates it itself.
# By default the latest release is taken (tag vX.Y.Z); uncommitted changes are not carried over.
#
#   bash tools/vendor-audiocd.sh [path to the CD-plugin repository] [tag or commit]
#
# Default: ../Roon/CD-plugin next to this repository, latest tag.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=${1:-$REPO/../Roon/CD-plugin}
git -C "$SRC" fetch -q --tags 2>/dev/null || true    # the tags are made by gh release on GitHub
REV=${2:-$(git -C "$SRC" describe --tags --abbrev=0 origin/main 2>/dev/null || git -C "$SRC" describe --tags --abbrev=0)}
DST=$REPO/vendor/audiocd

git -C "$SRC" rev-parse --verify "$REV^{commit}" >/dev/null || { echo "no commit $REV in $SRC"; exit 1; }
if [ -n "$(git -C "$SRC" status --porcelain -- system)" ]; then
    echo "Note: $SRC has uncommitted changes - they are not carried over ($REV is used)."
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
echo "AudioCD (system part) -> $DST"
cat "$DST/VERSION"
