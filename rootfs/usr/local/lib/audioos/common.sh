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

# Root u režimu samo-za-čitanje (faza 2). Bez efekta ako root nije ro.
root_rw() { if findmnt -no OPTIONS / | grep -qw ro; then mount -o remount,rw / && touch "$AUDIOOS_RUN/root-was-ro"; fi; }
root_ro() { if [ -e "$AUDIOOS_RUN/root-was-ro" ]; then sync; mount -o remount,ro / && rm -f "$AUDIOOS_RUN/root-was-ro"; fi; }
