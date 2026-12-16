#!/bin/bash
# Audio$OS - automatic phase 1 test in a VM.
# Checks: RT kernel, services, DAC detection, LMS, playback and bit-perfect output.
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

# Expectations per profile (PROFILE from iso-test.sh).
PROFILE=${PROFILE:-vm-test}
if [ "$PROFILE" = vmware ]; then
    # 4 cores without HT, disk automatic on /music (like nuc), network folder at the end
    MUSIC=/music; ISO_KERNEL=3; SQ_CPU=3
    SHARES="Muzika CD-Rips AudioIn-Rips"; SMB_SHARE=Muzika; SMB_PATH=Svasta/smbtest.txt; LMS_DIR=/music
elif [ "$PROFILE" = nuc ]; then
    # QEMU 2 cores / 4 threads: a whole core isolated (CPU 2+3), disk automatic on /music
    MUSIC=/music; ISO_KERNEL=2-3; SQ_CPU=2
    SHARES="Muzika CD-Rips AudioIn-Rips"; SMB_SHARE=Muzika; SMB_PATH=Svasta/smbtest.txt; LMS_DIR=/music
else
    MUSIC=/mnt/wd16tb; ISO_KERNEL=3; SQ_CPU=3
    SHARES="Muzika Svasta playlists CD-Rips AudioIn-Rips"; SMB_SHARE=Svasta; SMB_PATH=smbtest.txt; LMS_DIR=/mnt/wd16tb/Muzika/CD
fi
SMB_FILE=$MUSIC/Svasta/smbtest.txt
TRACK="$MUSIC/Muzika/CD/Audio\$OS Test/01 Noise 48k16.flac"

echo "Waiting for SSH..."
for _ in $(seq 1 90); do r true 2>/dev/null && break; sleep 2; done
r true || { echo "SSH not reachable"; tail -30 "$WORK/console.log"; exit 1; }

echo "System:"
check "RT kernel (PREEMPT_RT)"            r 'test "$(cat /sys/kernel/realtime)" = 1'
check "threadirqs and isolcpus on cmdline"  r 'grep -q threadirqs /proc/cmdline && grep -q isolcpus /proc/cmdline'
check "isolated core $ISO_KERNEL" r "test \"\$(cat /sys/devices/system/cpu/isolated)\" = $ISO_KERNEL"
check "$MUSIC mounted" r "findmnt $MUSIC"
check "profile $PROFILE" r "grep -qx $PROFILE /etc/audioos/profile"
check "setup (settings menu)"          r 'command -v whiptail && sudo setup --list | grep -q "^DSD_MODE " && test "$(sudo setup --get MUSIC_DIR)" = '"$MUSIC"
if [ "$PROFILE" = nuc ]; then
    check "music disk found automatically" r 'grep -q MUSIC_AUTO=yes /etc/audioos/audioos.conf && test "$(findmnt -no LABEL /music)" = audioos-music'
    check "NUC modules off (iwlwifi, mei)" r 'grep -q iwlwifi /etc/modprobe.d/audioos-nuc.conf && ! lsmod | grep -q "^mei_me "'
    check "audioos-status: HT and isolated pair" r 'grep -q "HW_ISO_CPUS=2,3" /run/audioos/hw.env && grep -q HW_SMT=1 /run/audioos/hw.env'
fi
if [ "$PROFILE" = vmware ]; then
    check "music disk found automatically" r 'grep -q MUSIC_AUTO=yes /etc/audioos/audioos.conf && test "$(findmnt -no LABEL /music)" = audioos-music'
    check "open-vm-tools (does not start outside VMware)" r 'dpkg -s open-vm-tools >/dev/null && ! systemctl is-active --quiet open-vm-tools'
    check "cifs-utils (network folder)" r 'dpkg -s cifs-utils && test -x /usr/sbin/mount.cifs'
fi
check "tools: nano btop mc"               r 'command -v nano && command -v btop && command -v mc'
check "locale en_US.UTF-8 (no perl warnings)" r 'test -z "$(LANG=en_US.UTF-8 perl -e 1 2>&1)"'
for s in audioos-detect audioos-tune audioos-pmqos audioos-squeezelite lyrionmusicserver ssh systemd-networkd smbd wsdd2; do
    check "service $s active" r "systemctl is-active --quiet $s"
done
check "no failed services" r '! systemctl --failed --no-legend | grep -q .'
if [ "$PROFILE" = nuc ]; then
    check "language: Serbian (UI_LANG=sr from the installer)" r 'grep -q "^UI_LANG=sr" /etc/audioos/audioos.conf && /usr/local/sbin/audioos-status | grep -q "Izolovano jezgro"'
else
    check "language: English (default)"  r '! grep -q "^UI_LANG=" /etc/audioos/audioos.conf && /usr/local/sbin/audioos-status | grep -q "Isolated core"'
fi

echo "DAC:"
check "USB DAC detected"                r 'grep -q DAC_PRESENT=yes /run/audioos/dac.env'
check "squeezelite on the isolated core"  r 'test "$(taskset -pc $(systemctl show -p MainPID --value audioos-squeezelite) | awk -F": " "{print \$2}")" = '"$SQ_CPU"
# The output thread appears only when the player connects to LMS - wait up to 30 s.
check "squeezelite has an RT thread"            r 'for i in $(seq 1 15); do ps -L -o rtprio= -p $(systemctl show -p MainPID --value audioos-squeezelite) | grep -qE "[0-9]" && exit 0; sleep 2; done; exit 1'
check "second DAC off (DAC2_CARD=off)" r '! systemctl is-active --quiet audioos-squeezelite2 && grep -q DAC_PRESENT=no /run/audioos/dac2.env'

echo "Samba:"
check "nmbd off"                    r '! systemctl is-active --quiet nmbd'
shares=$(smbclient -N -p 4450 -L //127.0.0.1 2>/dev/null)
check "folder CD-Rips (squeezeboxserver)"  r 'test "$(stat -c %U /data/CD-Rips)" = squeezeboxserver'
check "folder AudioIn-Rips (squeezeboxserver)" r 'test "$(stat -c %U /data/AudioIn-Rips)" = squeezeboxserver'
for s in $SHARES; do
    check "share $s visible"          grep -qw "$s" <<< "$shares"
done
echo "audioos samba test" > "$WORK/smbtest.txt"
check "guest write to $SMB_SHARE"           smbclient -N -p 4450 "//127.0.0.1/$SMB_SHARE" -c "put $WORK/smbtest.txt $SMB_PATH"
check "file on the disk (nobody)"            r "test \"\$(stat -c %U '$SMB_FILE')\" = nobody"
check "smbd at low priority"         r 'test "$(ps -o ni= -C smbd | head -1 | tr -d " ")" = 10'

echo "LMS:"
check "LMS folders from the profile"            r "sudo grep -qE \"^ *- '?$LMS_DIR'?\\\$\" /var/lib/squeezeboxserver/prefs/server.prefs"
for _ in $(seq 1 90); do curl -s -m 3 -o /dev/null http://127.0.0.1:9000/ && break; sleep 2; done
check "LMS web answers"                  curl -sf -m 5 -o /dev/null http://127.0.0.1:9000/

echo "CD plugin (AudioCD):"
check "plugin from the repository (/data)"  r 'test -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/AudioCD/install.xml && test "$(stat -c %U /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/AudioCD)" = squeezeboxserver && ! test -e /var/lib/squeezeboxserver/Plugins/AudioCD'
check "tools: cyanrip cd-paranoia cd-info eject flac curl" r 'for t in cyanrip cd-paranoia cd-info eject flac curl; do command -v $t || exit 1; done'
check "squeezeboxserver in group cdrom"    r 'id -nG squeezeboxserver | grep -qw cdrom'
check "udev rule, service, notify"      r 'test -f /etc/udev/rules.d/99-audiocd.rules && test -x /usr/local/lib/audioos/audiocd-notify && systemctl cat audiocd-notify@sr0.service'
check "CD drive /dev/cdrom (empty, QEMU)" r 'test -b /dev/cdrom && test "$(stat -Lc %G /dev/cdrom)" = cdrom'
check "/run/audiocd (cache for Play)"        r 'test "$(stat -c %U /run/audiocd)" = squeezeboxserver'
for _ in $(seq 1 30); do rpc "" '["audiocd","status"]' | jq -e '.result' >/dev/null 2>&1 && break; sleep 2; done
check "plugin loaded (audiocd status)"    bash -c "curl -s -m 10 -d '{\"id\":1,\"method\":\"slim.request\",\"params\":[\"\",[\"audiocd\",\"status\"]]}' http://127.0.0.1:9000/jsonrpc.js | jq -e .result"
rpc "" '["audiocd","status"]' | head -c 300 | sed 's/^/        /'; echo

echo "Analog input (AudioIn):"
check "plugin from the repository, audioin-tap executable" r 'test -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/AudioIn/install.xml && test -x /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/AudioIn/Bin/audioin-tap'
check "tools: arecord flac metaflac"       r 'for t in arecord flac metaflac; do command -v $t || exit 1; done'
check "squeezeboxserver in group audio"     r 'id -nG squeezeboxserver | grep -qw audio'
check "/run/audioin (tmpfiles)"            r 'test "$(stat -c %U /run/audioin)" = squeezeboxserver'
for _ in $(seq 1 30); do rpc "" '["audioin","status"]' | jq -e '.result' >/dev/null 2>&1 && break; sleep 2; done
check "plugin loaded (audioin status)"     bash -c "curl -s -m 10 -d '{\"id\":1,\"method\":\"slim.request\",\"params\":[\"\",[\"audioin\",\"status\"]]}' http://127.0.0.1:9000/jsonrpc.js | jq -e .result"
rpc "" '["audioin","status"]' | head -c 300 | sed 's/^/        /'; echo

echo "LMS plugins and SR11 bridge:"
check "plugins from LMS_PLUGINS installed" r '! /usr/local/sbin/audioos-lms-plugins --list | grep -qE "not installed|nije instaliran"'
check "Unified Music from the repository"    r 'test -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/UnifiedMusic/install.xml'
check "repositories and auto update"   r 'for r in cast-nowplaying cd-plugin audioin-plugin unified-music waveform material-routing vumeter roomeq-plugin; do sudo grep -q "nas963.github.io/lyrion-$r/repo.xml" /var/lib/squeezeboxserver/prefs/plugin/extensions.prefs || exit 1; done; sudo grep -qE "^auto: .?1" /var/lib/squeezeboxserver/prefs/plugin/extensions.prefs'
check "Waveform loaded (waveform status)"  bash -c "curl -s -m 10 -d '{\"id\":1,\"method\":\"slim.request\",\"params\":[\"\",[\"waveform\",\"status\"]]}' http://127.0.0.1:9000/jsonrpc.js | jq -e .result.total"
check "Material Routing block in custom.js"   r 'sudo grep -q "^// MaterialRouting start" /var/lib/squeezeboxserver/prefs/material-skin/custom.js'
check "VU Meter loaded, block in custom.js"   r 'curl -s -m 10 -d "{\"id\":1,\"method\":\"slim.request\",\"params\":[\"\",[\"vumeter\",\"config\"]]}" http://127.0.0.1:9000/jsonrpc.js | jq -e ".result.material" && sudo grep -q "^// VUMeter start" /var/lib/squeezeboxserver/prefs/material-skin/custom.js'
check "VU service runs, sees the player (-v)"   r 'systemctl is-active -q vumeterd && test "$(curl -s -m 5 http://127.0.0.1:9095/players | jq length)" -ge 1 && grep -q " -v" /run/audioos/squeezelite.args'
check "Room EQ loaded (roomeq status)"    bash -c "curl -s -m 10 -d '{\"id\":1,\"method\":\"slim.request\",\"params\":[\"\",[\"roomeq\",\"status\"]]}' http://127.0.0.1:9000/jsonrpc.js | jq -e .result"
check "SqueezeDSP from the repository"      r 'test -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/SqueezeDSP/install.xml'
check "Material is the default skin"     bash -c 'curl -s -m 10 http://127.0.0.1:9000/ | grep -q "material/"'
check "Material: technical details by default" r 'sudo grep -q techInfo..true /var/lib/squeezeboxserver/prefs/plugin/material-skin.prefs'
check "YouTube plugin loaded"              curl -sf -m 10 -o /dev/null http://127.0.0.1:9000/plugins/YouTube/settings/basic.html
check "no programs for other platforms"     r '! ls /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/{UPnPBridge,CastBridge,YouTube}/Bin | grep -qE ".exe$|macos|aarch64"'
check "SR11 bridge in place (both programs)" r 'test "$(sudo /usr/local/sbin/audioos-sr11-bridge status | grep -c ": SR11$")" = 2'
check "SR11 legacy build in the ISO"         r 'test -x /usr/local/share/audioos/sr11bridge/legacy/squeeze2upnp-linux-x86_64-static'
check "SR11 check at LMS start"      r 'systemctl cat lyrionmusicserver | grep -q "audioos-sr11-bridge check"'
check "dsdplay works (DSD for SR11)"        r '/var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/DSDPlayer/Bin/x86_64-linux/dsdplay -h 2>&1 | grep -q "^Usage:"'

echo "Cast plugin (CastNowPlaying):"
check "plugin from the repository (InstalledPlugins)" r 'test -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/CastNowPlaying/install.xml && test ! -e /var/lib/squeezeboxserver/Plugins/CastNowPlaying'
check "Cast repository in LMS (updates)" r 'sudo grep -q "lyrion-cast-nowplaying/repo.xml" /var/lib/squeezeboxserver/prefs/plugin/extensions.prefs'
check "IO::Socket::SSL for Cast"           r 'perl -MIO::Socket::SSL -e 1'
check "plugin loaded (settings page)" curl -sf -m 10 -o /dev/null http://127.0.0.1:9000/plugins/CastNowPlaying/settings/basic.html
check "mDNS: LMS holds UDP 5353"           r 'sudo ss -ulpn "sport = :5353" | grep -q squeezebox'
for _ in $(seq 1 60); do
    [ "$(rpc "" '["rescan","?"]' | jq -r .result._rescan)" = 0 ] && \
    [ "$(rpc "" '["info","total","songs","?"]' | jq -r .result._songs)" -ge 1 ] 2>/dev/null && break
    rpc "" '["rescan"]' >/dev/null; sleep 3
done
check "library scanned (>=1 track)"  test "$(rpc "" '["info","total","songs","?"]' | jq -r .result._songs)" -ge 1
mac=$(r '. /usr/local/lib/audioos/common.sh; player_mac')
for _ in $(seq 1 30); do
    rpc "" '["players",0,99]' | jq -e --arg m "$mac" '.result.players_loop[]? | select(.playerid==$m)' >/dev/null && break
    sleep 2
done
rpc "" '["players",0,99]' | jq -e --arg m "$mac" '.result.players_loop[]? | select(.playerid==$m)' >/dev/null \
    && ok "local player connected" || bad "local player not connected"
sleep 5
check "fixed volume 100% (bit-perfect)"  test "$(rpc "$mac" '["playerpref","digitalVolumeControl","?"]' | jq -r .result._p2)" = 0

echo "Second DAC (DAC2_CARD, player 2):"
check "setup: DAC2_CARD=auto, player 2 runs" r 'sudo setup --set DAC2_CARD=auto PLAYER2_NAME=Test2 --apply >/dev/null 2>&1; for i in $(seq 1 15); do systemctl is-active --quiet audioos-squeezelite2 && grep -q DAC_PRESENT=yes /run/audioos/dac2.env && exit 0; sleep 2; done; exit 1'
check "players on different DACs"   r 'test "$(. /run/audioos/dac.env; echo $DAC_ID)" != "$(. /run/audioos/dac2.env; echo $DAC_ID)"'
check "player 2 on the isolated core"     r 'test "$(taskset -pc $(systemctl show -p MainPID --value audioos-squeezelite2) | awk -F": " "{print \$2}")" = '"$SQ_CPU"
mac2=$(r '. /usr/local/lib/audioos/common.sh; player_mac 2')
for _ in $(seq 1 30); do
    rpc "" '["players",0,99]' | jq -e --arg m "$mac2" '.result.players_loop[]? | select(.playerid==$m and .name=="Test2")' >/dev/null && break
    sleep 2
done
rpc "" '["players",0,99]' | jq -e --arg m "$mac2" '.result.players_loop[]? | select(.playerid==$m and .name=="Test2")' >/dev/null \
    && ok "player 2 (Test2) connected to LMS" || bad "player 2 not connected"
for _ in $(seq 1 30); do [ "$(rpc "$mac2" '["playerpref","digitalVolumeControl","?"]' | jq -r .result._p2)" = 0 ] && break; sleep 2; done
check "player 2: fixed volume 100%"      test "$(rpc "$mac2" '["playerpref","digitalVolumeControl","?"]' | jq -r .result._p2)" = 0

# Player 1 restarts when the second DAC is plugged in (the buffer is split between two players) -
# wait until it reports to LMS again.
for _ in $(seq 1 30); do
    rpc "" '["players",0,99]' | jq -e --arg m "$mac" '.result.players_loop[]? | select(.playerid==$m and .connected==1)' >/dev/null && break
    sleep 2
done
sleep 5

echo "Playback (both players):"
rpc "$mac" "[\"playlist\",\"play\",\"$TRACK\"]" >/dev/null
rpc "$mac2" "[\"playlist\",\"play\",\"$TRACK\"]" >/dev/null
sleep 3
check "player 1 plays"                    test "$(rpc "$mac" '["mode","?"]' | jq -r .result._mode)" = play
check "player 2 plays"                    test "$(rpc "$mac2" '["mode","?"]' | jq -r .result._mode)" = play
check "VU levels of player 1 while playing"      r "curl -s -m 5 'http://127.0.0.1:9095/levels?player=$mac' | jq -e '.frames[-1].on == 1 and .frames[-1].p[0] > 0.1'"
check "VU levels of player 2 while playing"      r "curl -s -m 5 'http://127.0.0.1:9095/levels?player=$mac2' | jq -e '.frames[-1].on == 1 and .frames[-1].p[0] > 0.1'"
check "VU spectrum (numpy) while playing"       r "curl -s -m 5 'http://127.0.0.1:9095/levels?player=$mac&mode=spectrum' >/dev/null; sleep 1; curl -s -m 5 'http://127.0.0.1:9095/levels?player=$mac&mode=spectrum' | jq -e '(.frames[-1].sp | length) == 48 and (.frames[-1].sp | max) > -60'"
r 'cat /proc/asound/card*/pcm0p/sub0/hw_params' | sed 's/^/        /'
sleep 22
rpc "$mac" '["stop"]' >/dev/null
rpc "$mac2" '["stop"]' >/dev/null

if [ "$PROFILE" = vmware ]; then
    echo "Network folder (MUSIC_SHARE):"
    check "setup: network folder //127.0.0.1/CD-Rips on /music" r 'sudo touch /data/CD-Rips/.audioos-share-test; sudo setup --set MUSIC_SHARE=//127.0.0.1/CD-Rips --apply >/dev/null 2>&1; test "$(findmnt -no FSTYPE /music)" = cifs && test -f /music/.audioos-share-test'
    check "LMS runs after the change"     r 'systemctl is-active --quiet lyrionmusicserver'
    check "network folder: read-only" r 'test "$(findmnt -no OPTIONS /music | cut -d, -f1)" = ro && ! sudo -u squeezeboxserver touch /music/.audioos-rw-test 2>/dev/null'
    check "setup: MUSIC_SHARE_WRITE=yes -> pisanje" r 'sudo setup --set MUSIC_SHARE_WRITE=yes --apply >/dev/null 2>&1; test "$(findmnt -no OPTIONS /music | cut -d, -f1)" = rw && sudo -u squeezeboxserver touch /music/.audioos-rw-test && test -f /data/CD-Rips/.audioos-rw-test; sudo rm -f /data/CD-Rips/.audioos-rw-test'
    check "setup: MUSIC_SHARE_WRITE=no -> nazad ro" r 'sudo setup --set MUSIC_SHARE_WRITE=no --apply >/dev/null 2>&1; test "$(findmnt -no OPTIONS /music | cut -d, -f1)" = ro'
    check "setup: back to the disk"       r 'sudo setup --set MUSIC_SHARE= --apply >/dev/null 2>&1; test "$(findmnt -no LABEL /music)" = audioos-music'
fi

echo
r '/usr/local/sbin/audioos-status' | sed 's/^/  | /'

echo
echo "Shutting down the VM (to close dac-out.wav)..."
vmpid=$(cat "$WORK/pid" 2>/dev/null)
r 'sudo systemctl poweroff' || true
for _ in $(seq 1 60); do kill -0 "$vmpid" 2>/dev/null || break; sleep 1; done

echo "Bit-perfect:"
if python3 "$REPO/test/bitcompare.py" "$WORK/noise48.wav" "$WORK/dac-out.wav"; then
    ok "output on DAC 1 is bit-identical to the source"
else
    bad "output on DAC 1 differs from the source"
fi
if python3 "$REPO/test/bitcompare.py" "$WORK/noise48.wav" "$WORK/dac2-out.wav"; then
    ok "output on DAC 2 is bit-identical to the source"
else
    bad "output on DAC 2 differs from the source"
fi

echo
[ $FAIL = 0 ] && echo "ALL TESTS PASSED" || echo "SOME TESTS FAILED"
exit $FAIL
