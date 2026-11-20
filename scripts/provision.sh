#!/bin/bash
# Audio$OS - pretvara Debian 13 sistem u Audio$OS (paketi, LMS, servisi).
# Treba mu internet. Radi i na živom sistemu i u chroot-u (image / ISO).
#
#   sudo ./scripts/provision.sh                      generički sistem (za ISO)
#   sudo AUDIOOS_PROFILE=n100-ns ./scripts/provision.sh   + primena profila
#
# Profil (profiles/<ime>/) i ostale promenljive: vidi scripts/configure.sh.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
SHARE=/usr/local/share/audioos
export DEBIAN_FRONTEND=noninteractive

say() { echo; echo "=== $* ==="; }
die() { echo "GREŠKA: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "pokreni kao root"
grep -q '^VERSION_CODENAME=trixie' /etc/os-release || die "potreban je Debian 13 (trixie)"

IN_CHROOT=no
if systemd-detect-virt --chroot 2>/dev/null || [ "$(stat -c %d:%i /)" != "$(stat -c %d:%i /proc/1/root/. 2>/dev/null)" ]; then
    IN_CHROOT=yes
fi
if [ "$IN_CHROOT" = yes ]; then
    # Bez pokretanja servisa tokom instalacije u chroot-u.
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
    chmod +x /usr/sbin/policy-rc.d
    trap 'rm -f /usr/sbin/policy-rc.d' EXIT
fi

say "APT izvori"
rm -f /etc/apt/sources.list
cat > /etc/apt/sources.list.d/debian.sources <<'EOF'
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie trixie-updates
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security
Suites: trixie-security
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
cat > /etc/apt/apt.conf.d/90audioos <<'EOF'
APT::Install-Recommends "false";
APT::Install-Suggests "false";
EOF

say "Paketi"
# GRUB ne sme sam da piše u EFI NVRAM tokom build-a (radi to instaler).
echo "grub-efi-amd64 grub2/update_nvram boolean false" | debconf-set-selections 2>/dev/null || true
# Locale: en_US.UTF-8 (SSH klijenti ga šalju u LANG), sistemski podrazumevano C.UTF-8.
echo "locales locales/locales_to_be_generated multiselect en_US.UTF-8 UTF-8" | debconf-set-selections 2>/dev/null || true
echo "locales locales/default_environment_locale select C.UTF-8" | debconf-set-selections 2>/dev/null || true
apt-get update
mapfile -t PKGS < <(sed -e 's/#.*//' -e '/^\s*$/d' "$REPO/config/packages.list")
# AUDIOOS_EXTRA_PACKAGES: dodatni paketi (npr. live-boot za ISO).
# shellcheck disable=SC2206
[ -n "${AUDIOOS_EXTRA_PACKAGES:-}" ] && PKGS+=(${AUDIOOS_EXTRA_PACKAGES})
apt-get install -y "${PKGS[@]}"
# debconf preseed ne važi ako je locales već bio instaliran - zato i eksplicitno.
sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
grep -q '^en_US.UTF-8 UTF-8' /etc/locale.gen || echo 'en_US.UTF-8 UTF-8' >> /etc/locale.gen
locale-gen >/dev/null
echo 'LANG=C.UTF-8' > /etc/default/locale
apt-mark hold linux-image-rt-amd64 $(dpkg-query -W -f='${Package}\n' 'linux-image-*-rt-amd64' 2>/dev/null | grep -v '^linux-image-rt-amd64$') >/dev/null

say "Audio\$OS fajlovi"
# Korisnička podešavanja se ne gaze pri ponovnom pokretanju.
[ -f /etc/audioos/audioos.conf ] && cp -a /etc/audioos/audioos.conf /tmp/audioos.conf.keep
cp -a "$REPO/rootfs/." /
[ -f /tmp/audioos.conf.keep ] && mv /tmp/audioos.conf.keep /etc/audioos/audioos.conf
chmod 755 /usr/local/sbin/audioos-* /usr/local/sbin/setup /etc/update-motd.d/10-audioos \
    /etc/initramfs-tools/hooks/audioos-overlay /etc/initramfs-tools/scripts/init-bottom/audioos-overlay
chmod 644 /usr/local/lib/audioos/*
rm -f /etc/motd
# Profili i configure.sh na sistemu (instaler i kasnija promena profila).
rm -rf "$SHARE"; mkdir -p "$SHARE/scripts"
cp -a "$REPO/profiles" "$SHARE/"
cp -a "$REPO/scripts/configure.sh" "$SHARE/scripts/"
chmod 755 "$SHARE/scripts/configure.sh"
echo "${AUDIOOS_VERSION:-$(date +%Y%m%d)}" > "$SHARE/version"
# Tačke montiranja za read-only root (overlay) i trajne podatke.
mkdir -p /media/root-ro /media/root-rw /data

say "Sistem"
ln -sf /usr/share/zoneinfo/Europe/Belgrade /etc/localtime
echo Europe/Belgrade > /etc/timezone
if ! id audio >/dev/null 2>&1; then
    # Grupa "audio" već postoji (ALSA) - koristi se kao primarna.
    useradd -m -s /bin/bash -g audio -G sudo audio
fi
# Sistemski korisnik za plejer (Debianov paket ga ne pravi).
id squeezelite >/dev/null 2>&1 || useradd -r -g audio -d /nonexistent -s /usr/sbin/nologin squeezelite
# /usr/local/sbin u PATH i za običnog korisnika
echo 'case ":$PATH:" in *:/usr/local/sbin:*) ;; *) PATH="$PATH:/usr/local/sbin:/usr/sbin" ;; esac' > /etc/profile.d/audioos.sh

say "Lyrion Music Server"
/usr/local/sbin/audioos-update lms

say "CD plugin (AudioCD)"
# vendor/audiocd: tools/vendor-audiocd.sh. Plugin ide u /var/lib/squeezeboxserver/Plugins
# (pri instalaciji prelazi na /data, kao i ostali LMS podaci).
AUDIOCD=$REPO/vendor/audiocd
PLUGINS=/var/lib/squeezeboxserver/Plugins
[ -f "$AUDIOCD/AudioCD/install.xml" ] || die "nema $AUDIOCD (pokreni tools/vendor-audiocd.sh)"
mkdir -p "$PLUGINS"
rm -rf "$PLUGINS/AudioCD"
cp -r "$AUDIOCD/AudioCD" "$PLUGINS/AudioCD"
chown -R squeezeboxserver:nogroup "$PLUGINS"
find "$PLUGINS/AudioCD" -type d -exec chmod 755 {} +
find "$PLUGINS/AudioCD" -type f -exec chmod 644 {} +
install -m 644 "$AUDIOCD/system/99-audiocd.rules" /etc/udev/rules.d/99-audiocd.rules
install -m 644 "$AUDIOCD/system/audiocd-notify@.service" /etc/systemd/system/audiocd-notify@.service
install -m 755 "$AUDIOCD/system/audiocd-notify" /usr/local/lib/audioos/audiocd-notify
install -m 644 "$AUDIOCD/system/tmpfiles-audiocd.conf" /etc/tmpfiles.d/audiocd.conf
install -m 644 "$AUDIOCD/VERSION" "$SHARE/audiocd.version"
usermod -aG cdrom squeezeboxserver

say "Unified Music plugin"
# vendor/unifiedmusic: tools/vendor-unifiedmusic.sh. Ide u Plugins na /data (njegov install.sh
# ga stavlja u /usr/share, koji je na Audio$OS-u samo za čitanje). Treba mu Material Skin.
UNIFIED=$REPO/vendor/unifiedmusic
[ -f "$UNIFIED/UnifiedMusic/install.xml" ] || die "nema $UNIFIED (pokreni tools/vendor-unifiedmusic.sh)"
rm -rf "$PLUGINS/UnifiedMusic"
cp -r "$UNIFIED/UnifiedMusic" "$PLUGINS/UnifiedMusic"
chown -R squeezeboxserver:nogroup "$PLUGINS/UnifiedMusic"
find "$PLUGINS/UnifiedMusic" -type d -exec chmod 755 {} +
find "$PLUGINS/UnifiedMusic" -type f -exec chmod 644 {} +
install -m 644 "$UNIFIED/VERSION" "$SHARE/unifiedmusic.version"

say "Analogni ulaz (AudioIn)"
# vendor/audioin: tools/vendor-audioin.sh. Slušanje i snimanje analognog izvora sa zvučne kartice
# (arecord, flac). Snimci idu u AUDIOIN_RIPS_DIR (/data/AudioIn-Rips, Samba deljenje AudioIn-Rips).
AUDIOIN=$REPO/vendor/audioin
[ -f "$AUDIOIN/AudioIn/install.xml" ] || die "nema $AUDIOIN (pokreni tools/vendor-audioin.sh)"
rm -rf "$PLUGINS/AudioIn"
cp -r "$AUDIOIN/AudioIn" "$PLUGINS/AudioIn"
chown -R squeezeboxserver:nogroup "$PLUGINS/AudioIn"
find "$PLUGINS/AudioIn" -type d -exec chmod 755 {} +
find "$PLUGINS/AudioIn" -type f -exec chmod 644 {} +
chmod 755 "$PLUGINS/AudioIn/Bin/audioin-tap"
install -m 644 "$AUDIOIN/system/tmpfiles-audioin.conf" /etc/tmpfiles.d/audioin.conf
install -m 644 "$AUDIOIN/VERSION" "$SHARE/audioin.version"
usermod -aG audio squeezeboxserver

say "LMS plugini iz repozitorijuma (LMS_PLUGINS)"
# Material Skin, Music & Artist Information, Qobuz, TIDAL, UPnP/DLNA i Chromecast bridge,
# Radio Paradise i Cast Now Playing (iz LMS_EXTRA_REPOS): kao iz LMS plugin managera
# (cache/InstalledPlugins + extensions.prefs, i dodatni repozitorijum), pa ih LMS posle sam
# ažurira. Prijave (Qobuz, TIDAL) se unose posle instalacije.
/usr/local/sbin/audioos-lms-plugins

say "SR11 UPnP bridge"
# vendor/sr11bridge: tools/vendor-sr11bridge.sh. Izmenjeni squeeze2upnp za FiiO SR11; postavlja ga
# audioos-sr11-bridge (SR11_BRIDGE=on) pri svakom startu LMS-a, uz UPnPBridge plugin iste verzije.
SR11=$REPO/vendor/sr11bridge
[ -f "$SR11/VERSION" ] || die "nema $SR11 (pokreni tools/vendor-sr11bridge.sh)"
(cd "$SR11" && sha256sum -c --status SHA256SUMS) || die "SR11 bridge: SHA256 se ne poklapa"
install -d "$SHARE/sr11bridge"
install -m 755 "$SR11/squeeze2upnp-linux-x86_64-static" "$SR11/sr11_xml.py" "$SHARE/sr11bridge/"
install -m 644 "$SR11/VERSION" "$SR11/README.md" "$SR11/UPSTREAM_COMMIT" "$SHARE/sr11bridge/"
/usr/local/sbin/audioos-sr11-bridge check

say "Servisi"
# Debianov squeezelite servis zamenjuje audioos-squeezelite.
systemctl mask squeezelite.service
# Samba: samo smbd; NetBIOS (nmbd) isključen, Windows vidi server preko wsdd2.
systemctl disable nmbd.service samba-ad-dc.service 2>/dev/null || true
systemctl mask nmbd.service samba-ad-dc.service
systemctl enable systemd-networkd.service ssh.service chrony.service smbd.service wsdd2.service \
    audioos-pmqos.service audioos-detect.service audioos-tune.service audioos-music.service \
    audioos-squeezelite.service audioos-squeezelite2.service audioos-lms-init.service lyrionmusicserver.service
systemctl enable systemd-networkd-wait-online.service 2>/dev/null || true
# Hardverski watchdog: restart ako se sistem zamrzne.
mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/audioos.conf <<'EOF'
[Manager]
RuntimeWatchdogSec=60s
RebootWatchdogSec=5min
EOF

if [ -n "${AUDIOOS_PROFILE:-}" ]; then
    say "Profil $AUDIOOS_PROFILE"
    "$SHARE/scripts/configure.sh"
else
    /usr/local/sbin/audioos-apply --offline
fi

say "DNS (systemd-resolved)"
# Poslednje, jer menja /etc/resolv.conf.
apt-get install -y systemd-resolved
systemctl enable systemd-resolved.service

say "Čišćenje"
apt-get -y autoremove --purge
apt-get clean
rm -rf /var/lib/apt/lists/*

echo
echo "Audio\$OS provision završen (profil: ${AUDIOOS_PROFILE:-generic})."
