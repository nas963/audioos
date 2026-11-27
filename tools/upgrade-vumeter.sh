#!/bin/bash
# Audio$OS - dodaje VU metar na vec instaliran sistem (bez novog ISO-a):
#   VU_METER podesavanje i -v za squeezelite (audioos-dac-detect, audioos-apply, setup, defaults.conf),
#   servis vumeterd (vendor/vumeter) sa python3-numpy (spektar) i plugin VU Meter iz repozitorijuma; Waveform i Cast Now Playing se
#   osvezavaju na poslednju verziju iz svojih repozitorijuma. Moze da se pokrene ponovo posle novog izdanja.
#
#   scp -r <AudioOS repo> na server, pa:  sudo bash tools/upgrade-vumeter.sh
#
# Sa read-only root-om fajlovi se upisuju i u pravi root (audioos-rw), pa vaze i posle restarta; sve radi
# odmah, bez restarta. Pri tome se restartuju plejeri (squeezelite dobija -v) i LMS.
set -euo pipefail
SRC=$(cd "$(dirname "$0")/.." && pwd)
[ "$(id -u)" -eq 0 ] || { echo "Pokreni sa sudo: sudo bash $0"; exit 1; }
. /usr/local/lib/audioos/common.sh

# fajlovi idu preko /run (vidi se i u chroot-u pravog root-a)
ST=/run/audioos-vu-upgrade
rm -rf "$ST"; mkdir -p "$ST"
R=$SRC/rootfs
cp "$R/usr/local/sbin/audioos-dac-detect" "$R/usr/local/sbin/audioos-apply" "$R/usr/local/sbin/setup" \
   "$R/usr/local/sbin/audioos-lms-plugins" "$R/usr/local/lib/audioos/defaults.conf" \
   "$SRC/vendor/vumeter/system/vumeterd" "$SRC/vendor/vumeter/system/vumeterd.service" \
   "$SRC/vendor/vumeter/VERSION" "$ST/"
cat > "$ST/install.sh" <<'INST'
#!/bin/bash
set -euo pipefail
ST=/run/audioos-vu-upgrade
install -m 755 "$ST/audioos-dac-detect" "$ST/audioos-apply" "$ST/setup" "$ST/audioos-lms-plugins" /usr/local/sbin/
install -m 644 "$ST/defaults.conf" /usr/local/lib/audioos/defaults.conf
install -D -m 755 "$ST/vumeterd" /usr/local/lib/vumeter/vumeterd
install -m 644 "$ST/vumeterd.service" /etc/systemd/system/vumeterd.service
install -d /etc/systemd/system/vumeterd.service.d
cat > /etc/systemd/system/vumeterd.service.d/audioos.conf <<'UNIT'
[Unit]
After=audioos-detect.service lyrionmusicserver.service

[Service]
# VU_METER=off u audioos.conf: servis se ne pokreće (audioos-apply ga restartuje pri promeni)
ExecCondition=+/bin/sh -c '! grep -qE "^VU_METER=.?off" /etc/audioos/audioos.conf 2>/dev/null'
UNIT
install -D -m 644 "$ST/VERSION" /usr/local/share/audioos/vumeter.version
systemctl enable vumeterd.service 2>/dev/null || ln -sf /etc/systemd/system/vumeterd.service /etc/systemd/system/multi-user.target.wants/vumeterd.service
INST
chmod 755 "$ST/install.sh"

echo "== python3-numpy (analizator spektra)"
if ! python3 -c "import numpy" 2>/dev/null; then
    if overlay_active; then in_lower /bin/sh -c "apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -q python3-numpy"; fi
    apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -q python3-numpy
fi
if overlay_active; then
    echo "== pravi root (trajno)"
    in_lower /bin/bash "$ST/install.sh"
fi
echo "== sistem koji radi"
/bin/bash "$ST/install.sh"
systemctl daemon-reload

echo "== plugini: VU Meter, Waveform i Cast Now Playing (poslednja verzija)"
P=/var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins
rm -rf "$P/VUMeter" "$P/Waveform" "$P/CastNowPlaying"
/usr/local/sbin/audioos-lms-plugins VUMeter Waveform CastNowPlaying

echo "== primena (plejeri dobijaju -v, servis vumeterd)"
/usr/local/sbin/audioos-apply
sleep 5
systemctl is-active vumeterd && curl -s -m 5 http://127.0.0.1:9095/players; echo
/usr/local/sbin/audioos-lms-plugins --list | grep -E "VUMeter|Waveform|CastNowPlaying"
rm -rf "$ST"
echo "GOTOVO"
