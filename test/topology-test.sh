#!/bin/bash
# Audio$OS - test of the isolated core choice on a fake sysfs (no VM).
#   bash test/topology-test.sh
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
FAIL=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# mk <name> <hybrid: P list or ""> <thread pairs per core: "0,4 1,5 ...">
# Every argument after the second one is the set of threads of one physical core.
mk() {
    local name=$1 pcores=$2 s c; shift 2
    local d=$T/$name/devices/system/cpu
    for s in "$@"; do
        local list=${s//,/ }
        [[ $s == *-* ]] && list=$(seq "${s%-*}" "${s#*-}")
        for c in $list; do
            mkdir -p "$d/cpu$c/topology"
            echo "$s" > "$d/cpu$c/topology/thread_siblings_list"
        done
    done
    if [ -n "$pcores" ]; then mkdir -p "$T/$name/devices/cpu_core"; echo "$pcores" > "$T/$name/devices/cpu_core/cpus"; fi
}

# check <name> <CPU count> <ISOLATE_CPU> <ISOLATE_SMT> <expected primary> <expected set> <expected rest>
check() {
    local name=$1 n=$2 ic=$3 smt=$4 ep=$5 es=$6 eh=$7 got
    got=$(env -i PATH="$PATH" AUDIOOS_SYSFS="$T/$name" AUDIOOS_TARGET_CPUS="$n" \
          ISOLATE_CPU="$ic" ISOLATE_SMT="$smt" bash -c '
        . "'"$REPO"'/rootfs/usr/local/lib/audioos/common.sh"
        _isolate_calc
        echo "$ISO_PRIMARY|$ISO_SET|$(housekeeping_cpus "$ISO_SET")"')
    if [ "$got" = "$ep|$es|$eh" ]; then
        echo "  OK    $name ISOLATE_CPU=$ic SMT=$smt -> core $ep, isolated [$es], rest [$eh]"
    else
        echo "  FAIL  $name ISOLATE_CPU=$ic SMT=$smt: got '$got', expected '$ep|$es|$eh'"; FAIL=1
    fi
}

# N100: 4 E cores, no HT (not hybrid - no cpu_core)
mk n100 "" 0 1 2 3
# NUC7i5 (Kaby Lake): 2 cores / 4 threads, Linux numbering 0,2 and 1,3
mk nuc7 "" 0,2 1,3
# NUC8i5 (Coffee Lake): 4 cores / 8 threads
mk nuc8 "" 0,4 1,5 2,6 3,7
# NUC12 i5-1240P: 4 P cores with HT (0-7) + 8 E cores (8-15)
mk nuc12 "0-7" 0-1 2-3 4-5 6-7 8 9 10 11 12 13 14 15
# NUC8 with HT off in the BIOS: 4 cores
mk nuc8noht "" 0 1 2 3
# QEMU -smp 4,cores=2,threads=2 (iso-test for NUC)
mk qemu22 "" 0-1 2-3
# 1 core / 2 threads: after isolating a whole core nothing would be left -> no isolation
mk single "" 0,1

echo "Topologija:"
check n100     4  auto core 3 "3"   "0,1,2"
check nuc7     4  auto core 1 "1,3" "0,2"
check nuc7     4  auto thread 3 "3" "0,1,2"
check nuc8     8  auto core 3 "3,7" "0,1,2,4,5,6"
check nuc12    16 auto core 6 "6,7" "0,1,2,3,4,5,8,9,10,11,12,13,14,15"
check nuc8noht 4  auto core 3 "3"   "0,1,2"
check qemu22   4  auto core 2 "2,3" "0,1"
check single   2  auto core "" ""   "0,1"
check nuc8     8  2    core 2 "2,6" "0,1,3,4,5,7"
check nuc8     8  none core "" ""   "0,1,2,3,4,5,6,7"
# Image for another machine (sysfs does not match the target): no topology, the last CPU
check nuc8     4  auto core 3 "3"   "0,1,2"

echo
[ $FAIL = 0 ] && echo "TOPOLOGY OK" || echo "TOPOLOGY NOT OK"
exit $FAIL
