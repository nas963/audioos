#!/bin/bash
# Audio$OS - automatski test faze 1 u VM-u.
# Proverava: RT kernel, servise, detekciju DAC-a, LMS, reprodukciju i bit-perfect izlaz.
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-/var/tmp/audioos-test}
SSH=(ssh -q -i "$WORK/id_test" -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o ConnectTimeout=5 audio@127.0.0.1)
FAIL=0
ok()   { echo "  OK    $*"; }
bad()  { echo "  FAIL  $*"; FAIL=1; }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
r() { "${SSH[@]}" "$@"; }
rpc() { curl -s -m 10 -H 'Content-Type: application/json' \
          -d "{\"id\":1,\"method\":\"slim.request\",\"params\":[\"$1\",$2]}" http://127.0.0.1:9000/jsonrpc.js; }

echo "Čekam SSH..."
for _ in $(seq 1 90); do r true 2>/dev/null && break; sleep 2; done
r true || { echo "SSH nije dostupan"; tail -30 "$WORK/console.log"; exit 1; }

echo "Sistem:"
check "RT kernel (PREEMPT_RT)"            r 'test "$(cat /sys/kernel/realtime)" = 1'
check "threadirqs i isolcpus na cmdline"  r 'grep -q threadirqs /proc/cmdline && grep -q isolcpus /proc/cmdline'
check "izolovano jezgro 3"                r 'test "$(cat /sys/devices/system/cpu/isolated)" = 3'
check "/mnt/wd16tb montiran"              r 'findmnt /mnt/wd16tb'
check "profil vm-test"                    r 'grep -qx vm-test /etc/audioos/profile'
check "alati: nano btop mc"               r 'command -v nano && command -v btop && command -v mc'
check "locale en_US.UTF-8 (bez perl upozorenja)" r 'test -z "$(LANG=en_US.UTF-8 perl -e 1 2>&1)"'
for s in audioos-detect audioos-tune audioos-pmqos audioos-squeezelite lyrionmusicserver ssh systemd-networkd smbd wsdd2; do
    check "servis $s aktivan" r "systemctl is-active --quiet $s"
done
check "nema neuspelih servisa"            r '! systemctl --failed --no-legend | grep -q .'

echo "DAC:"
check "USB DAC detektovan"                r 'grep -q DAC_PRESENT=yes /run/audioos/dac.env'
check "squeezelite na izolovanom jezgru"  r 'test "$(taskset -pc $(systemctl show -p MainPID --value audioos-squeezelite) | awk -F": " "{print \$2}")" = 3'
# Izlazna nit nastaje tek kad se plejer poveže sa LMS-om - čekaj do 30 s.
check "squeezelite ima RT nit"            r 'for i in $(seq 1 15); do ps -L -o rtprio= -p $(systemctl show -p MainPID --value audioos-squeezelite) | grep -qE "[0-9]" && exit 0; sleep 2; done; exit 1'

echo "Samba:"
check "nmbd isključen"                    r '! systemctl is-active --quiet nmbd'
shares=$(smbclient -N -p 4450 -L //127.0.0.1 2>/dev/null)
check "folder CD-Rips (squeezeboxserver)"  r 'test "$(stat -c %U /data/CD-Rips)" = squeezeboxserver'
for s in Muzika Svasta playlists CD-Rips; do
    check "deljenje $s vidljivo"          grep -qw "$s" <<< "$shares"
done
echo "audioos samba test" > "$WORK/smbtest.txt"
check "guest upis u Svasta"               smbclient -N -p 4450 //127.0.0.1/Svasta -c "put $WORK/smbtest.txt smbtest.txt"
check "fajl na disku (nobody)"            r 'test "$(stat -c %U /mnt/wd16tb/Svasta/smbtest.txt)" = nobody'
check "smbd na niskom prioritetu"         r 'test "$(ps -o ni= -C smbd | head -1 | tr -d " ")" = 10'

echo "LMS:"
check "LMS folderi iz profila"            r 'sudo grep -q "/mnt/wd16tb/Muzika/CD" /var/lib/squeezeboxserver/prefs/server.prefs'
for _ in $(seq 1 90); do curl -s -m 3 -o /dev/null http://127.0.0.1:9000/ && break; sleep 2; done
check "LMS web odgovara"                  curl -sf -m 5 -o /dev/null http://127.0.0.1:9000/
for _ in $(seq 1 60); do
    [ "$(rpc "" '["rescan","?"]' | jq -r .result._rescan)" = 0 ] && \
    [ "$(rpc "" '["info","total","songs","?"]' | jq -r .result._songs)" -ge 1 ] 2>/dev/null && break
    rpc "" '["rescan"]' >/dev/null; sleep 3
done
check "biblioteka skenirana (>=1 pesma)"  test "$(rpc "" '["info","total","songs","?"]' | jq -r .result._songs)" -ge 1
mac=$(r '. /usr/local/lib/audioos/common.sh; player_mac')
for _ in $(seq 1 30); do
    rpc "" '["players",0,99]' | jq -e --arg m "$mac" '.result.players_loop[]? | select(.playerid==$m)' >/dev/null && break
    sleep 2
done
rpc "" '["players",0,99]' | jq -e --arg m "$mac" '.result.players_loop[]? | select(.playerid==$m)' >/dev/null \
    && ok "lokalni plejer povezan" || bad "lokalni plejer nije povezan"
sleep 5
check "fiksna jačina 100% (bit-perfect)"  test "$(rpc "$mac" '["playerpref","digitalVolumeControl","?"]' | jq -r .result._p2)" = 0

echo "Reprodukcija:"
rpc "$mac" '["playlist","play","/mnt/wd16tb/Muzika/CD/Audio$OS Test/01 Noise 48k16.flac"]' >/dev/null
sleep 3
check "plejer svira"                      test "$(rpc "$mac" '["mode","?"]' | jq -r .result._mode)" = play
r 'cat /proc/asound/card*/pcm0p/sub0/hw_params' | sed 's/^/        /'
sleep 22
rpc "$mac" '["stop"]' >/dev/null

echo
r '/usr/local/sbin/audioos-status' | sed 's/^/  | /'

echo
echo "Gašenje VM-a (da bi se zatvorio dac-out.wav)..."
vmpid=$(cat "$WORK/pid" 2>/dev/null)
r 'sudo systemctl poweroff' || true
for _ in $(seq 1 60); do kill -0 "$vmpid" 2>/dev/null || break; sleep 1; done

echo "Bit-perfect:"
if python3 "$REPO/test/bitcompare.py" "$WORK/noise48.wav" "$WORK/dac-out.wav"; then
    ok "izlaz na DAC je bit-identičan izvoru"
else
    bad "izlaz se razlikuje od izvora"
fi

echo
[ $FAIL = 0 ] && echo "SVI TESTOVI PROŠLI" || echo "NEKI TESTOVI NISU PROŠLI"
exit $FAIL
