#!/bin/bash
# Audio$OS - Mac mini (2011-2014): paljenje posle nestanka struje.
# Isto što i macOS opcija "Start up automatically after a power failure": bit AFTERG3_EN
# (bit 0 registra GEN_PMCON_3, 0xA4 u LPC mostu 00:1f.0 Intel PCH-a): 0 = posle nestanka
# struje računar se sam upali, 1 = ostaje ugašen. Upisuje se pri svakom bootu (kao macOS)
# i posle promene u setup-u (audioos-apply).
# MACMINI_AUTOPOWER=yes|no u /etc/audioos/audioos.conf (setup -> Sistem i održavanje).
# Mac mini 2018 (T2) i ostale mašine se preskaču.
set -u
. /usr/local/lib/audioos/common.sh
audioos_load_config

model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
case "$model" in
    Macmini5,*|Macmini6,*|Macmini7,*) ;;
    *) exit 0 ;;
esac
dev=/sys/bus/pci/devices/0000:00:1f.0
# Mora biti Intel ISA/LPC most (klasa 0x0601).
[ "$(cat "$dev/vendor" 2>/dev/null)" = 0x8086 ] || exit 0
case "$(cat "$dev/class" 2>/dev/null)" in 0x0601*) ;; *) exit 0 ;; esac

off=164   # 0xA4
old=$(od -An -tu1 -j "$off" -N1 "$dev/config" | tr -d ' ')
[ -n "$old" ] || exit 0
if [ "${MACMINI_AUTOPOWER:-yes}" = yes ]; then new=$(( old & ~1 )); else new=$(( old | 1 )); fi
if [ "$new" -ne "$old" ]; then
    oct=$(printf "%03o" "$new")
    # shellcheck disable=SC2059
    printf "\\$oct" | dd of="$dev/config" bs=1 seek="$off" count=1 conv=notrunc status=none
fi
if [ "${MACMINI_AUTOPOWER:-yes}" = yes ]; then
    log "$model: $(M "power on after power failure: on" "paljenje posle nestanka struje: uključeno")"
else
    log "$model: $(M "power on after power failure: off" "paljenje posle nestanka struje: isključeno")"
fi
exit 0
