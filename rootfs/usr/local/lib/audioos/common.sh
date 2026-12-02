# Audio$OS - shared functions for the audioos-* tools (sourced, not executed).
# shellcheck shell=bash

AUDIOOS_NAME='Audio$OS'
AUDIOOS_LIB=/usr/local/lib/audioos
AUDIOOS_CONF=/etc/audioos/audioos.conf
AUDIOOS_RUN=/run/audioos
LMS_URL_BASE=http://127.0.0.1:9000
LMS_SERVICE=lyrionmusicserver.service

# Message language: UI_LANG=en|sr (audioos.conf). M "English" "Srpski" picks the text;
# L "English|Srpski" does the same, for texts with both languages in one string.
UI_LANG=${UI_LANG:-$(sed -n -E "s/^UI_LANG=['\"]?([a-z]+).*/\1/p" "$AUDIOOS_CONF" 2>/dev/null | tail -1)}
M() { if [ "${UI_LANG:-en}" = sr ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
L() { if [ "${UI_LANG:-en}" = sr ]; then printf '%s' "${1#*|}"; else printf '%s' "${1%%|*}"; fi; }

log()  { echo "audioos: $*" >&2; }
die()  { log "$(M ERROR GREŠKA): $*"; exit 1; }
need_root() { [ "$(id -u)" -eq 0 ] || die "$(M "run with sudo" "pokreni sa sudo")"; }

audioos_load_config() {
    # shellcheck source=/dev/null
    . "$AUDIOOS_LIB/defaults.conf"
    # shellcheck source=/dev/null
    [ -r "$AUDIOOS_CONF" ] && . "$AUDIOOS_CONF"
    # shellcheck source=/dev/null
    [ -r "$AUDIOOS_RUN/hw.env" ] && . "$AUDIOOS_RUN/hw.env"
    return 0
}

# Number of cores and choice of the isolated core.
# AUDIOOS_TARGET_CPUS: when building an image for another machine (build host != target).
cpu_count() { echo "${AUDIOOS_TARGET_CPUS:-$(nproc --all)}"; }

# AUDIOOS_SYSFS: stands in for /sys in the topology tests (test/topology-test.sh).
AUDIOOS_SYSFS=${AUDIOOS_SYSFS:-/sys}

# "0-2,5" -> "0 1 2 5"
cpulist_expand() {
    local part a b i out=() parts
    IFS=, read -ra parts <<< "$1"
    for part in "${parts[@]}"; do
        [ -n "$part" ] || continue
        if [[ $part == *-* ]]; then
            a=${part%-*}; b=${part#*-}
            for ((i = a; i <= b; i++)); do out+=("$i"); done
        else
            out+=("$part")
        fi
    done
    echo "${out[*]}"
}

# The topology is read from sysfs only when sysfs describes the target machine
# (not when building an image on another computer with AUDIOOS_TARGET_CPUS).
topo_ok() {
    local d=$AUDIOOS_SYSFS/devices/system/cpu c=0 x
    [ -r "$d/cpu0/topology/thread_siblings_list" ] || return 1
    for x in "$d"/cpu[0-9]*; do [ -d "$x" ] && c=$((c + 1)); done
    [ "$c" = "$(cpu_count)" ]
}

# Choice of the isolated core (sets ISO_PRIMARY and ISO_SET):
#   ISO_PRIMARY  the core that runs squeezelite and the IRQ of the DAC's USB controller
#   ISO_SET      all isolated cores (comma separated list); with Hyper-Threading and
#                the sibling of the primary core (ISOLATE_SMT=core), so the physical core is for sound only
# auto: the last physical core; on hybrid processors (Intel 12th gen and newer: P and E cores)
# the last P core. At least one core always stays for the rest of the system.
_isolate_calc() {
    ISO_PRIMARY=""; ISO_SET=""
    local n pick sib cands
    n=$(cpu_count)
    [ "$n" -ge 2 ] || return 0
    case "${ISOLATE_CPU:-auto}" in
        none) return 0 ;;
        auto)
            cands=$(seq 0 $((n - 1)))
            if topo_ok && [ -r "$AUDIOOS_SYSFS/devices/cpu_core/cpus" ]; then
                cands=$(cpulist_expand "$(cat "$AUDIOOS_SYSFS/devices/cpu_core/cpus")")
            fi
            pick=$(printf '%s\n' $cands | sort -n | tail -1)
            ;;
        *)
            [ "$ISOLATE_CPU" -ge 0 ] 2>/dev/null && [ "$ISOLATE_CPU" -lt "$n" ] || return 0
            pick=$ISOLATE_CPU
            ;;
    esac
    sib=$pick
    if [ "${ISOLATE_SMT:-core}" = core ] && topo_ok \
        && [ -r "$AUDIOOS_SYSFS/devices/system/cpu/cpu$pick/topology/thread_siblings_list" ]; then
        sib=$(cpulist_expand "$(cat "$AUDIOOS_SYSFS/devices/system/cpu/cpu$pick/topology/thread_siblings_list")")
    fi
    sib=$(printf '%s\n' $sib | sort -n | tr '\n' ' ')
    [ "$(wc -w <<< "$sib")" -lt "$n" ] || return 0
    if [ "${ISOLATE_CPU:-auto}" = auto ]; then ISO_PRIMARY=${sib%% *}; else ISO_PRIMARY=$pick; fi
    ISO_SET=$(echo $sib | tr ' ' ',')
}
resolve_isolate_cpu()  { _isolate_calc; echo "$ISO_PRIMARY"; }
resolve_isolate_cpus() { _isolate_calc; echo "$ISO_SET"; }

# All cores except the isolated ones, as a list (e.g. 0,1,2).
housekeeping_cpus() {
    local iso n hk="" i
    iso=" $(cpulist_expand "$1") "
    n=$(cpu_count)
    for ((i = 0; i < n; i++)); do [[ $iso == *" $i "* ]] || hk+="$i,"; done
    echo "${hk%,}"
}

# Normalized list for comparing ("2-3" and "2,3" -> "2,3").
cpulist_norm() { cpulist_expand "$1" | tr ' ' ','; }

# Stable MAC address of a local player (LMS remembers it after a restart). player_mac 2 = the second DAC.
player_mac() {
    local h s=""
    [ "${1:-1}" = 1 ] || s=$1
    h=$( { cat /etc/machine-id 2>/dev/null; echo "audioos-player$s"; } | sha256sum | cut -c1-10)
    echo "02:${h:0:2}:${h:2:2}:${h:4:2}:${h:6:2}:${h:8:2}"
}

# LMS JSON-RPC: lms_rpc <player-id or ""> '<json array of the command>'
lms_rpc() {
    curl -s -m 10 -H 'Content-Type: application/json' \
        -d "{\"id\":1,\"method\":\"slim.request\",\"params\":[\"$1\",$2]}" \
        "$LMS_URL_BASE/jsonrpc.js"
}

lms_up() { curl -s -m 3 -o /dev/null "$LMS_URL_BASE/" ; }

# --- Read-only root (overlay) ---
# The system runs on an overlay in RAM; the real root is on /media/root-ro (read-only).
AUDIOOS_LOWER=/media/root-ro
overlay_active() { [ -z "${AUDIOOS_IN_LOWER:-}" ] && findmnt -n "$AUDIOOS_LOWER" >/dev/null 2>&1; }

# Run a command in the real root (changes are persistent, active after a restart).
# Without an overlay the command is just run.
in_lower() {
    if ! overlay_active; then "$@"; return; fi
    local L=$AUDIOOS_LOWER m sub path rc mounted=()
    mount -o remount,rw "$L" || die "$(M "cannot open root for writing" "ne mogu da otvorim root za pisanje")"
    for m in /proc /sys /dev /dev/pts /run /data /boot/efi; do
        mountpoint -q "$m" || continue
        mount --bind "$m" "$L$m" && mounted=("$L$m" "${mounted[@]}")
    done
    # Persistent data (e.g. /etc/audioos) points to /data in the chroot too.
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
    mount -o remount,ro "$L" 2>/dev/null || log "$(M "warning: root stays writable until reboot" "upozorenje: root ostaje otvoren za pisanje do restarta")"
    return $rc
}
