#!/bin/bash
# Audio$OS - turns a Debian 13 system into Audio$OS (packages, LMS, services).
# Needs the internet. Works on a live system and in a chroot (image / ISO).
#
#   sudo ./scripts/provision.sh                      generic system (for the ISO)
#   sudo AUDIOOS_PROFILE=n100-ns ./scripts/provision.sh   + applies the profile
#
# Profile (profiles/<name>/) and the other variables: see scripts/configure.sh.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
SHARE=/usr/local/share/audioos
export DEBIAN_FRONTEND=noninteractive

say() { echo; echo "=== $* ==="; }
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "run as root"
grep -q '^VERSION_CODENAME=trixie' /etc/os-release || die "Debian 13 (trixie) is required"

IN_CHROOT=no
if systemd-detect-virt --chroot 2>/dev/null || [ "$(stat -c %d:%i /)" != "$(stat -c %d:%i /proc/1/root/. 2>/dev/null)" ]; then
    IN_CHROOT=yes
fi
if [ "$IN_CHROOT" = yes ]; then
    # No services start during an install in a chroot.
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
    chmod +x /usr/sbin/policy-rc.d
    trap 'rm -f /usr/sbin/policy-rc.d' EXIT
fi

say "APT sources"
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

say "Packages"
# GRUB must not write to the EFI NVRAM by itself during the build (the installer does that).
echo "grub-efi-amd64 grub2/update_nvram boolean false" | debconf-set-selections 2>/dev/null || true
# Locale: en_US.UTF-8 (SSH clients send it in LANG), system default C.UTF-8.
echo "locales locales/locales_to_be_generated multiselect en_US.UTF-8 UTF-8" | debconf-set-selections 2>/dev/null || true
echo "locales locales/default_environment_locale select C.UTF-8" | debconf-set-selections 2>/dev/null || true
apt-get update
mapfile -t PKGS < <(sed -e 's/#.*//' -e '/^\s*$/d' "$REPO/config/packages.list")
# AUDIOOS_EXTRA_PACKAGES: extra packages (e.g. live-boot for the ISO).
# shellcheck disable=SC2206
[ -n "${AUDIOOS_EXTRA_PACKAGES:-}" ] && PKGS+=(${AUDIOOS_EXTRA_PACKAGES})
apt-get install -y "${PKGS[@]}"
# The debconf preseed does not apply if locales was already installed - so also explicitly.
sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
grep -q '^en_US.UTF-8 UTF-8' /etc/locale.gen || echo 'en_US.UTF-8 UTF-8' >> /etc/locale.gen
locale-gen >/dev/null
echo 'LANG=C.UTF-8' > /etc/default/locale
apt-mark hold linux-image-rt-amd64 $(dpkg-query -W -f='${Package}\n' 'linux-image-*-rt-amd64' 2>/dev/null | grep -v '^linux-image-rt-amd64$') >/dev/null

say "Audio\$OS files"
# User settings are not overwritten when this runs again.
[ -f /etc/audioos/audioos.conf ] && cp -a /etc/audioos/audioos.conf /tmp/audioos.conf.keep
cp -a "$REPO/rootfs/." /
[ -f /tmp/audioos.conf.keep ] && mv /tmp/audioos.conf.keep /etc/audioos/audioos.conf
chmod 755 /usr/local/sbin/audioos-* /usr/local/sbin/setup /etc/update-motd.d/10-audioos \
    /etc/initramfs-tools/hooks/audioos-overlay /etc/initramfs-tools/scripts/init-bottom/audioos-overlay
chmod 644 /usr/local/lib/audioos/*
rm -f /etc/motd
# Profiles and configure.sh on the system (installer and a later profile change).
rm -rf "$SHARE"; mkdir -p "$SHARE/scripts"
cp -a "$REPO/profiles" "$SHARE/"
cp -a "$REPO/scripts/configure.sh" "$SHARE/scripts/"
chmod 755 "$SHARE/scripts/configure.sh"
echo "${AUDIOOS_VERSION:-$(date +%Y%m%d)}" > "$SHARE/version"
# Mount points for the read-only root (overlay) and the persistent data.
mkdir -p /media/root-ro /media/root-rw /data

say "System"
ln -sf /usr/share/zoneinfo/Europe/Belgrade /etc/localtime
echo Europe/Belgrade > /etc/timezone
if ! id audio >/dev/null 2>&1; then
    # The group "audio" already exists (ALSA) - it is used as the primary one.
    useradd -m -s /bin/bash -g audio -G sudo audio
fi
# System user for the player (the Debian package does not create it).
id squeezelite >/dev/null 2>&1 || useradd -r -g audio -d /nonexistent -s /usr/sbin/nologin squeezelite
# /usr/local/sbin in PATH for a normal user too
echo 'case ":$PATH:" in *:/usr/local/sbin:*) ;; *) PATH="$PATH:/usr/local/sbin:/usr/sbin" ;; esac' > /etc/profile.d/audioos.sh

say "Lyrion Music Server"
/usr/local/sbin/audioos-update lms

say "CD plugin (AudioCD): system part"
# vendor/audiocd: tools/vendor-audiocd.sh (udev rule, audiocd-notify, tmpfiles). The plugin itself is
# installed from its LMS repository (LMS_PLUGINS, below), so LMS then updates it itself.
AUDIOCD=$REPO/vendor/audiocd
[ -f "$AUDIOCD/system/99-audiocd.rules" ] || die "$AUDIOCD is missing (run tools/vendor-audiocd.sh)"
install -m 644 "$AUDIOCD/system/99-audiocd.rules" /etc/udev/rules.d/99-audiocd.rules
install -m 644 "$AUDIOCD/system/audiocd-notify@.service" /etc/systemd/system/audiocd-notify@.service
install -m 755 "$AUDIOCD/system/audiocd-notify" /usr/local/lib/audioos/audiocd-notify
install -m 644 "$AUDIOCD/system/tmpfiles-audiocd.conf" /etc/tmpfiles.d/audiocd.conf
install -m 644 "$AUDIOCD/VERSION" "$SHARE/audiocd.version"
usermod -aG cdrom squeezeboxserver

say "Analog input (AudioIn): system part"
# vendor/audioin: tools/vendor-audioin.sh (tmpfiles for /run/audioin). Listening to and recording an analog
# source from a sound card (arecord, flac); the recordings go to AUDIOIN_RIPS_DIR (/data/AudioIn-Rips, Samba
# share AudioIn-Rips). The plugin itself is installed from its LMS repository (LMS_PLUGINS, below).
AUDIOIN=$REPO/vendor/audioin
[ -f "$AUDIOIN/system/tmpfiles-audioin.conf" ] || die "$AUDIOIN is missing (run tools/vendor-audioin.sh)"
install -m 644 "$AUDIOIN/system/tmpfiles-audioin.conf" /etc/tmpfiles.d/audioin.conf
install -m 644 "$AUDIOIN/VERSION" "$SHARE/audioin.version"
usermod -aG audio squeezeboxserver

say "VU meter (VUMeter): the vumeterd service"
# vendor/vumeter: tools/vendor-vumeter.sh. The service reads the levels from squeezelite's shared memory (-v, when
# VU_METER=on) and gives them to Material and the Cast plugin; it also records the waveforms of stream tracks for Waveform.
# The plugin itself is installed from its LMS repository (LMS_PLUGINS, below).
VUM=$REPO/vendor/vumeter
[ -f "$VUM/system/vumeterd" ] || die "$VUM is missing (run tools/vendor-vumeter.sh)"
install -D -m 755 "$VUM/system/vumeterd" /usr/local/lib/vumeter/vumeterd
install -m 644 "$VUM/system/vumeterd.service" /etc/systemd/system/vumeterd.service
install -d /etc/systemd/system/vumeterd.service.d
cat > /etc/systemd/system/vumeterd.service.d/audioos.conf <<'UNIT'
[Unit]
After=audioos-detect.service lyrionmusicserver.service

[Service]
# VU_METER=off in audioos.conf: the service does not start (audioos-apply restarts it on a change)
ExecCondition=+/bin/sh -c '! grep -qE "^VU_METER=.?off" /etc/audioos/audioos.conf 2>/dev/null'
UNIT
install -m 644 "$VUM/VERSION" "$SHARE/vumeter.version"
systemctl enable vumeterd.service

say "LMS plugins from repositories (LMS_PLUGINS)"
# Material Skin, Music & Artist Information, Qobuz, TIDAL, UPnP/DLNA and Chromecast bridge,
# Radio Paradise, DSDPlayer, SqueezeDSP, and from LMS_EXTRA_REPOS Cast Now Playing, AudioCD, AudioIn,
# Unified Music, Waveform, Material Routing, VU Meter and Room EQ:
# as from the LMS plugin manager (cache/InstalledPlugins + extensions.prefs, and extra repositories),
# so LMS then updates them itself. Logins (Qobuz, TIDAL) are entered after the install.
/usr/local/sbin/audioos-lms-plugins

say "SR11 UPnP bridge"
# vendor/sr11bridge: tools/vendor-sr11bridge.sh. Modified squeeze2upnp for the FiiO SR11; it is put in place by
# audioos-sr11-bridge at every LMS start: SR11_BRIDGE=on the current build with the UPnPBridge plugin of the same
# version, SR11_BRIDGE=legacy the older build (legacy/, made on 3.4.10) with any plugin version.
SR11=$REPO/vendor/sr11bridge
[ -f "$SR11/VERSION" ] || die "$SR11 is missing (run tools/vendor-sr11bridge.sh)"
(cd "$SR11" && sha256sum -c --status SHA256SUMS) || die "SR11 bridge: SHA256 does not match"
(cd "$SR11/legacy" && sha256sum -c --status SHA256SUMS) || die "SR11 bridge (legacy): SHA256 does not match"
install -d "$SHARE/sr11bridge" "$SHARE/sr11bridge/legacy"
install -m 755 "$SR11/squeeze2upnp-linux-x86_64-static" "$SR11/sr11_xml.py" "$SHARE/sr11bridge/"
install -m 644 "$SR11/VERSION" "$SR11/README.md" "$SR11/UPSTREAM_COMMIT" "$SHARE/sr11bridge/"
install -m 755 "$SR11/legacy/squeeze2upnp-linux-x86_64-static" "$SHARE/sr11bridge/legacy/"
install -m 644 "$SR11/legacy/VERSION" "$SR11/legacy/UPSTREAM_COMMIT" "$SHARE/sr11bridge/legacy/"
/usr/local/sbin/audioos-sr11-bridge check

say "Services"
# The Debian squeezelite service is replaced by audioos-squeezelite.
systemctl mask squeezelite.service
# Samba: smbd only; NetBIOS (nmbd) off, Windows sees the server through wsdd2.
systemctl disable nmbd.service samba-ad-dc.service 2>/dev/null || true
systemctl mask nmbd.service samba-ad-dc.service
systemctl enable systemd-networkd.service ssh.service chrony.service smbd.service wsdd2.service \
    audioos-pmqos.service audioos-detect.service audioos-tune.service audioos-music.service \
    audioos-squeezelite.service audioos-squeezelite2.service audioos-lms-init.service lyrionmusicserver.service
systemctl enable systemd-networkd-wait-online.service 2>/dev/null || true
# Hardware watchdog: restart if the system freezes.
mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/audioos.conf <<'EOF'
[Manager]
RuntimeWatchdogSec=60s
RebootWatchdogSec=5min
EOF

if [ -n "${AUDIOOS_PROFILE:-}" ]; then
    say "Profile $AUDIOOS_PROFILE"
    "$SHARE/scripts/configure.sh"
else
    /usr/local/sbin/audioos-apply --offline
fi

say "DNS (systemd-resolved)"
# Last, because it changes /etc/resolv.conf.
apt-get install -y systemd-resolved
systemctl enable systemd-resolved.service

say "Cleanup"
apt-get -y autoremove --purge
apt-get clean
rm -rf /var/lib/apt/lists/*

echo
echo "Audio\$OS provision done (profile: ${AUDIOOS_PROFILE:-generic})."
