#!/bin/bash
# Audio$OS - syntax check of the scripts (and shellcheck if it is installed).
cd "$(dirname "$0")/.." || exit 1
rc=0
files=(rootfs/usr/local/sbin/* tools/*.sh profiles/*/rootfs/usr/local/lib/audioos/*.sh rootfs/usr/local/lib/audioos/common.sh scripts/*.sh test/*.sh build/*.sh
       rootfs/etc/initramfs-tools/hooks/audioos-overlay rootfs/etc/initramfs-tools/scripts/init-bottom/audioos-overlay)
for f in "${files[@]}"; do bash -n "$f" || { echo "SINTAKSA: $f"; rc=1; }; done
if grep -rlI $'\r' --exclude-dir=.git . ; then echo "CRLF u gornjim fajlovima"; rc=1; fi
if command -v shellcheck >/dev/null; then
    shellcheck -S warning -e SC2034,SC2046,SC2054 -x "${files[@]}" || rc=1
fi
[ $rc = 0 ] && echo "lint OK"
exit $rc
