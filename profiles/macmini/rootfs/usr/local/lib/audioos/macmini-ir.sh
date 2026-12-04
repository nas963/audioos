#!/bin/bash
# Audio$OS - Mac mini 2011-2014: Apple Remote through the built-in IR receiver (MACMINI_IR).
#   off       the receiver is turned off (USB device "authorized=0": no interrupts, no driver)
#   <MAC>     the remote controls this LMS player, local or on the network (chosen in setup)
#   1 | 2     local player 1 or 2 (older setting)
#   auto      the local player that is playing, otherwise player 1 (older setting)
# The keys are read by macmini-ir.py (driver hid-appleir) and sent to LMS. Mac mini 2018 has no IR.
set -u
. /usr/local/lib/audioos/common.sh
audioos_load_config

model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
case "$model" in Macmini5,*|Macmini6,*|Macmini7,*) ;; *) exit 0 ;; esac

mode=${MACMINI_IR:-off}; mode=${mode,,}
case "$mode" in off|1|2|auto) ;; [0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]) ;; *) log "MACMINI_IR=$mode: $(M "unknown value, using off" "nepoznata vrednost, koristi se off")"; mode=off ;; esac

# IR receiver: USB 05ac:8240-8243 or 05ac:1440 (on the internal USB 2.0 controller).
ir_authorize() {
    local d
    for d in /sys/bus/usb/devices/*; do
        [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] || continue
        case "$(cat "$d/idProduct" 2>/dev/null)" in 8240|8241|8242|8243|1440) ;; *) continue ;; esac
        [ "$(cat "$d/authorized" 2>/dev/null)" = "$1" ] || echo "$1" > "$d/authorized" 2>/dev/null || true
    done
}

if [ "$mode" = off ]; then
    ir_authorize 0
    exit 0
fi
ir_authorize 1
exec python3 -u /usr/local/lib/audioos/macmini-ir.py "$mode" "$(player_mac 1)" "$(player_mac 2)" "${UI_LANG:-en}"
