#!/bin/bash
# Audio$OS - Mac mini 2011-2014: Apple Remote preko ugrađenog IR prijemnika (MACMINI_IR).
#   off       prijemnik se isključuje (USB uređaj "authorized=0": bez prekida i drajvera)
#   1 | 2     daljinski upravlja lokalnim plejerom 1 ili 2
#   auto      plejer koji svira, inače plejer 1
# Tastere čita macmini-ir.py (drajver hid-appleir) i šalje ih LMS-u. Mac mini 2018 nema IR.
set -u
. /usr/local/lib/audioos/common.sh
audioos_load_config

model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
case "$model" in Macmini5,*|Macmini6,*|Macmini7,*) ;; *) exit 0 ;; esac

mode=${MACMINI_IR:-off}
case "$mode" in off|1|2|auto) ;; *) log "MACMINI_IR=$mode: $(M "unknown value, using off" "nepoznata vrednost, koristi se off")"; mode=off ;; esac

# IR prijemnik: USB 05ac:8240-8243 ili 05ac:1440 (na unutrašnjem USB 2.0 kontroleru).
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
