# Audio$OS - zajedničke funkcije za audioos-* alate (source, ne izvršava se).
# shellcheck shell=bash

AUDIOOS_NAME='Audio$OS'
AUDIOOS_LIB=/usr/local/lib/audioos
AUDIOOS_CONF=/etc/audioos/audioos.conf
AUDIOOS_RUN=/run/audioos
LMS_URL_BASE=http://127.0.0.1:9000
LMS_SERVICE=lyrionmusicserver.service

log()  { echo "audioos: $*" >&2; }
die()  { log "GREŠKA: $*"; exit 1; }
need_root() { [ "$(id -u)" -eq 0 ] || die "pokreni sa sudo"; }

audioos_load_config() {
    # shellcheck source=/dev/null
    . "$AUDIOOS_LIB/defaults.conf"
    # shellcheck source=/dev/null
    [ -r "$AUDIOOS_CONF" ] && . "$AUDIOOS_CONF"
    # shellcheck source=/dev/null
    [ -r "$AUDIOOS_RUN/hw.env" ] && . "$AUDIOOS_RUN/hw.env"
    return 0
}

# Broj jezgara i izbor izolovanog jezgra.
# AUDIOOS_TARGET_CPUS: pri pravljenju image-a za drugu mašinu (build host != cilj).
cpu_count() { echo "${AUDIOOS_TARGET_CPUS:-$(nproc --all)}"; }

resolve_isolate_cpu() {
    local n; n=$(cpu_count)
    case "$ISOLATE_CPU" in
        none) echo "" ;;
        auto) [ "$n" -ge 2 ] && echo $((n - 1)) || echo "" ;;
        *)    [ "$ISOLATE_CPU" -lt "$n" ] 2>/dev/null && echo "$ISOLATE_CPU" || echo "" ;;
    esac
}

# Sva jezgra osim izolovanog, u formatu liste (npr. 0-2).
housekeeping_cpus() {
    local iso=$1 n; n=$(cpu_count)
    if [ -z "$iso" ]; then echo "0-$((n - 1))"; return; fi
    local out="" i
    for ((i = 0; i < n; i++)); do [ "$i" -ne "$iso" ] && out+="$i,"; done
    echo "${out%,}"
}

# Stabilna MAC adresa lokalnog plejera (LMS ga pamti posle restarta).
player_mac() {
    local h
    h=$( { cat /etc/machine-id 2>/dev/null; echo audioos-player; } | sha256sum | cut -c1-10)
    echo "02:${h:0:2}:${h:2:2}:${h:4:2}:${h:6:2}:${h:8:2}"
}

# LMS JSON-RPC: lms_rpc <player-id ili ""> '<json niz komande>'
lms_rpc() {
    curl -s -m 10 -H 'Content-Type: application/json' \
        -d "{\"id\":1,\"method\":\"slim.request\",\"params\":[\"$1\",$2]}" \
        "$LMS_URL_BASE/jsonrpc.js"
}

lms_up() { curl -s -m 3 -o /dev/null "$LMS_URL_BASE/" ; }

# --- Read-only root (overlay) ---
# Sistem radi na overlay-u u RAM-u; pravi root je na /media/root-ro (samo čitanje).
AUDIOOS_LOWER=/media/root-ro
overlay_active() { [ -z "${AUDIOOS_IN_LOWER:-}" ] && findmnt -n "$AUDIOOS_LOWER" >/dev/null 2>&1; }

# Izvrši komandu u pravom root-u (izmene su trajne, aktivne posle restarta).
# Bez overlay-a komanda se samo izvrši.
in_lower() {
    if ! overlay_active; then "$@"; return; fi
    local L=$AUDIOOS_LOWER m sub path rc mounted=()
    mount -o remount,rw "$L" || die "ne mogu da otvorim root za pisanje"
    for m in /proc /sys /dev /dev/pts /run /data /boot/efi; do
        mountpoint -q "$m" || continue
        mount --bind "$m" "$L$m" && mounted=("$L$m" "${mounted[@]}")
    done
    # Trajni podaci (npr. /etc/audioos) i u chroot-u pokazuju na /data.
    if [ -r /etc/audioos/persist.list ] && mountpoint -q /data; then
        while read -r sub path; do
            [ -n "$sub" ] && [ -d "/data/$sub" ] && [ -d "$L$path" ] || continue
            mount --bind "/data/$sub" "$L$path" && mounted=("$L$path" "${mounted[@]}")
        done < /etc/audioos/persist.list
    fi
    rc=0
    chroot "$L" /usr/bin/env AUDIOOS_IN_LOWER=1 "$@" || rc=$?
    for m in "${mounted[@]}"; do umount "$m" 2>/dev/null || umount -l "$m"; done
    sync
    mount -o remount,ro "$L" 2>/dev/null || log "upozorenje: root ostaje otvoren za pisanje do restarta"
    return $rc
}
