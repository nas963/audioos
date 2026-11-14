# Audio$OS - zajedničke funkcije za audioos-* alate (source, ne izvršava se).
# shellcheck shell=bash

AUDIOOS_NAME='Audio$OS'
AUDIOOS_LIB=/usr/local/lib/audioos
AUDIOOS_CONF=/etc/audioos/audioos.conf
AUDIOOS_RUN=/run/audioos
LMS_URL_BASE=http://127.0.0.1:9000
LMS_SERVICE=lyrionmusicserver.service

# Jezik poruka: UI_LANG=en|sr (audioos.conf). M "English" "Srpski" bira tekst;
# L "English|Srpski" isto, za tekstove sa oba jezika u jednom stringu.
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

# Broj jezgara i izbor izolovanog jezgra.
# AUDIOOS_TARGET_CPUS: pri pravljenju image-a za drugu mašinu (build host != cilj).
cpu_count() { echo "${AUDIOOS_TARGET_CPUS:-$(nproc --all)}"; }

# AUDIOOS_SYSFS: zamena za /sys u testovima topologije (test/topology-test.sh).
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

# Topologija se čita iz sysfs-a samo kad sysfs opisuje ciljnu mašinu
# (ne pri pravljenju image-a na drugom računaru sa AUDIOOS_TARGET_CPUS).
topo_ok() {
    local d=$AUDIOOS_SYSFS/devices/system/cpu c=0 x
    [ -r "$d/cpu0/topology/thread_siblings_list" ] || return 1
    for x in "$d"/cpu[0-9]*; do [ -d "$x" ] && c=$((c + 1)); done
    [ "$c" = "$(cpu_count)" ]
}

# Izbor izolovanog jezgra (postavlja ISO_PRIMARY i ISO_SET):
#   ISO_PRIMARY  jezgro na kom rade squeezelite i IRQ USB kontrolera DAC-a
#   ISO_SET      sva izolovana jezgra (lista sa zarezima); sa Hyper-Threading-om i
#                "par" primarnog jezgra (ISOLATE_SMT=core), da fizičko jezgro bude samo za zvuk
# auto: poslednje fizičko jezgro; na hibridnim procesorima (Intel 12+ gen: P i E jezgra)
# poslednje P jezgro. Bar jedno jezgro uvek ostaje za ostatak sistema.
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

# Sva jezgra osim izolovanih, u formatu liste (npr. 0,1,2).
housekeeping_cpus() {
    local iso n hk="" i
    iso=" $(cpulist_expand "$1") "
    n=$(cpu_count)
    for ((i = 0; i < n; i++)); do [[ $iso == *" $i "* ]] || hk+="$i,"; done
    echo "${hk%,}"
}

# Normalizovana lista za poređenje ("2-3" i "2,3" -> "2,3").
cpulist_norm() { cpulist_expand "$1" | tr ' ' ','; }

# Stabilna MAC adresa lokalnog plejera (LMS ga pamti posle restarta). player_mac 2 = drugi DAC.
player_mac() {
    local h s=""
    [ "${1:-1}" = 1 ] || s=$1
    h=$( { cat /etc/machine-id 2>/dev/null; echo "audioos-player$s"; } | sha256sum | cut -c1-10)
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
    mount -o remount,rw "$L" || die "$(M "cannot open root for writing" "ne mogu da otvorim root za pisanje")"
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
    mount -o remount,ro "$L" 2>/dev/null || log "$(M "warning: root stays writable until reboot" "upozorenje: root ostaje otvoren za pisanje do restarta")"
    return $rc
}
