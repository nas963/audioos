#!/bin/bash
# Audio$OS - pretvara Debian 13 sistem u Audio$OS.
# Radi i na živom sistemu i u chroot-u (pravljenje image-a / ISO-a).
#
#   sudo AUDIOOS_PROFILE=n100-ns ./scripts/provision.sh
#
# Profil (profiles/<ime>/) nosi sve što je specifično za jednu mašinu: disk sa
# muzikom, mrežu, LMS foldere, Samba deljenja. Bez profila: generičke vrednosti.
#
# Promenljive okruženja (opciono, imaju prednost nad profilom):
#   AUDIOOS_PROFILE       ime profila u profiles/
#   AUDIOOS_SSH_KEY       javni SSH ključ za korisnika "audio"
#   AUDIOOS_PASSWORD      početna lozinka (mora se promeniti pri prvoj prijavi)
#   AUDIOOS_MUSIC_SPEC    disk sa muzikom za fstab, npr. UUID=... ili LABEL=...
#   AUDIOOS_HOSTNAME      podrazumevano: audioos
#   AUDIOOS_TARGET_CPUS   broj jezgara ciljne mašine (kad se pravi image na drugoj)
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
export DEBIAN_FRONTEND=noninteractive

say() { echo; echo "=== $* ==="; }
die() { echo "GREŠKA: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "pokreni kao root"
grep -q '^VERSION_CODENAME=trixie' /etc/os-release || die "potreban je Debian 13 (trixie)"

# --- Profil ---
P_NAME=""; P_HOSTNAME=""; P_TARGET_CPUS=""; P_MUSIC_SPEC=""; P_MUSIC_MOUNT=""
P_LMS_MEDIADIRS=""; P_LMS_PLAYLISTDIR=""; P_NET_ADDRESS=""; P_NET_GATEWAY=""; P_NET_DNS=""
PROFILE_DIRS=()
load_profile() {
    local d=$REPO/profiles/$1
    [ -f "$d/profile.env" ] || die "profil '$1' ne postoji ($d/profile.env)"
    local base
    base=$(sed -n 's/^P_BASE=//p' "$d/profile.env" | tr -d '"'"'")
    [ -n "$base" ] && load_profile "$base"
    # shellcheck source=/dev/null
    . "$d/profile.env"
    PROFILE_DIRS+=("$d")
}
if [ -n "${AUDIOOS_PROFILE:-}" ]; then
    load_profile "$AUDIOOS_PROFILE"
    P_NAME=$AUDIOOS_PROFILE
fi
HOSTNAME_NEW=${AUDIOOS_HOSTNAME:-${P_HOSTNAME:-audioos}}
MUSIC_SPEC=${AUDIOOS_MUSIC_SPEC:-$P_MUSIC_SPEC}
MUSIC_DIR=${P_MUSIC_MOUNT:-/music}
PLAYLIST_DIR=${P_LMS_PLAYLISTDIR:-/srv/playlists}
LMS_MEDIADIRS=${P_LMS_MEDIADIRS:-$MUSIC_DIR}
export AUDIOOS_TARGET_CPUS=${AUDIOOS_TARGET_CPUS:-$P_TARGET_CPUS}
[ -n "$AUDIOOS_TARGET_CPUS" ] || unset AUDIOOS_TARGET_CPUS
echo "Profil: ${P_NAME:-(nema)}  hostname: $HOSTNAME_NEW  muzika: $MUSIC_DIR"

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
apt-get update
mapfile -t PKGS < <(sed -e 's/#.*//' -e '/^\s*$/d' "$REPO/config/packages.list")
apt-get install -y "${PKGS[@]}"
apt-mark hold linux-image-rt-amd64 $(dpkg-query -W -f='${Package}\n' 'linux-image-*-rt-amd64' 2>/dev/null | grep -v '^linux-image-rt-amd64$') >/dev/null

say "Audio\$OS fajlovi"
# Korisnička podešavanja se ne gaze pri ponovnom pokretanju.
[ -f /etc/audioos/audioos.conf ] && cp -a /etc/audioos/audioos.conf /tmp/audioos.conf.keep
cp -a "$REPO/rootfs/." /
for d in "${PROFILE_DIRS[@]}"; do
    [ -d "$d/rootfs" ] && cp -a "$d/rootfs/." /
done
[ -f /tmp/audioos.conf.keep ] && mv /tmp/audioos.conf.keep /etc/audioos/audioos.conf
chmod 755 /usr/local/sbin/audioos-* /etc/update-motd.d/10-audioos
chmod 644 /usr/local/lib/audioos/*
rm -f /etc/motd
echo "${P_NAME:-generic}" > /etc/audioos/profile
if ! grep -q '^MUSIC_DIR=' /etc/audioos/audioos.conf; then
    printf '\n# iz profila %s\nMUSIC_DIR=%s\n' "${P_NAME:-generic}" "$MUSIC_DIR" >> /etc/audioos/audioos.conf
fi

say "Sistem"
echo "$HOSTNAME_NEW" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
127.0.1.1   $HOSTNAME_NEW
::1         localhost ip6-localhost ip6-loopback
EOF
ln -sf /usr/share/zoneinfo/Europe/Belgrade /etc/localtime
echo Europe/Belgrade > /etc/timezone

# Mreža: statička adresa iz profila, inače DHCP (20-wired.network iz rootfs-a).
if [ -n "$P_NET_ADDRESS" ]; then
    {
        echo "# Audio\$OS - statička adresa (profil $P_NAME)"
        echo "[Match]"
        echo "Name=en* eth*"
        echo
        echo "[Network]"
        echo "Address=$P_NET_ADDRESS"
        [ -n "$P_NET_GATEWAY" ] && echo "Gateway=$P_NET_GATEWAY"
        for dns in $P_NET_DNS; do echo "DNS=$dns"; done
        echo "LinkLocalAddressing=no"
        echo "IPv6AcceptRA=no"
    } > /etc/systemd/network/20-wired.network
fi

if ! id audio >/dev/null 2>&1; then
    # Grupa "audio" već postoji (ALSA) - koristi se kao primarna.
    useradd -m -s /bin/bash -g audio -G sudo audio
fi
if [ -n "${AUDIOOS_SSH_KEY:-}" ]; then
    install -d -m 700 -o audio -g audio /home/audio/.ssh
    echo "$AUDIOOS_SSH_KEY" > /home/audio/.ssh/authorized_keys
    chown audio:audio /home/audio/.ssh/authorized_keys
    chmod 600 /home/audio/.ssh/authorized_keys
fi
if [ -n "${AUDIOOS_PASSWORD:-}" ]; then
    echo "audio:$AUDIOOS_PASSWORD" | chpasswd
    passwd -e audio >/dev/null
fi
# Sistemski korisnik za plejer (Debianov paket ga ne pravi).
id squeezelite >/dev/null 2>&1 || useradd -r -g audio -d /nonexistent -s /usr/sbin/nologin squeezelite
# /usr/local/sbin u PATH i za običnog korisnika
echo 'case ":$PATH:" in *:/usr/local/sbin:*) ;; *) PATH="$PATH:/usr/local/sbin:/usr/sbin" ;; esac' > /etc/profile.d/audioos.sh
# Ako nema lozinke (samo SSH ključ), sudo bez lozinke; inače sudo traži lozinku.
if [ -z "${AUDIOOS_PASSWORD:-}" ]; then
    echo 'audio ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/audioos-nopasswd
    chmod 440 /etc/sudoers.d/audioos-nopasswd
fi

say "Muzika i plejliste"
mkdir -p "$MUSIC_DIR"
if [ -n "$MUSIC_SPEC" ] && ! grep -q "[[:space:]]${MUSIC_DIR}[[:space:]]" /etc/fstab 2>/dev/null; then
    echo "$MUSIC_SPEC $MUSIC_DIR ext4 defaults,noatime,nofail,x-systemd.device-timeout=10s 0 2" >> /etc/fstab
fi
# Plejliste na sistemskom disku (HDD ne mora da se vrti zbog njih).
mkdir -p "$PLAYLIST_DIR"
chmod 0777 "$PLAYLIST_DIR"

say "Lyrion Music Server"
/usr/local/sbin/audioos-update lms
LMS_PREFS=/var/lib/squeezeboxserver/prefs
mkdir -p "$LMS_PREFS"
if [ ! -s "$LMS_PREFS/server.prefs" ]; then
    {
        echo "---"
        echo "mediadirs:"
        IFS='|' read -ra dirs <<< "$LMS_MEDIADIRS"
        for d in "${dirs[@]}"; do echo "  - '$d'"; done
        echo "playlistdir: '$PLAYLIST_DIR'"
        echo "wizardDone: 1"
        echo "language: EN"
    } > "$LMS_PREFS/server.prefs"
    chown -R squeezeboxserver:nogroup /var/lib/squeezeboxserver 2>/dev/null || true
fi
# LMS na jezgrima za održavanje (system.slice), niži prioritet od plejera.
mkdir -p /etc/systemd/system/lyrionmusicserver.service.d
cat > /etc/systemd/system/lyrionmusicserver.service.d/audioos.conf <<EOF
[Unit]
After=audioos-detect.service
RequiresMountsFor=$MUSIC_DIR

[Service]
Nice=5
IOSchedulingClass=best-effort
IOSchedulingPriority=6
Restart=always
RestartSec=5
EOF

say "Servisi"
# Debianov squeezelite servis zamenjuje audioos-squeezelite.
systemctl mask squeezelite.service
# Samba: samo smbd; NetBIOS (nmbd) isključen, Windows vidi server preko wsdd2.
systemctl disable nmbd.service samba-ad-dc.service 2>/dev/null || true
systemctl mask nmbd.service samba-ad-dc.service
systemctl enable systemd-networkd.service ssh.service chrony.service smbd.service wsdd2.service \
    audioos-pmqos.service audioos-detect.service audioos-tune.service \
    audioos-squeezelite.service audioos-lms-init.service lyrionmusicserver.service
systemctl enable systemd-networkd-wait-online.service 2>/dev/null || true
# Hardverski watchdog: restart ako se sistem zamrzne.
mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/audioos.conf <<'EOF'
[Manager]
RuntimeWatchdogSec=60s
RebootWatchdogSec=5min
EOF

testparm -s /etc/samba/smb.conf >/dev/null 2>&1 || die "smb.conf nije ispravan (testparm)"
/usr/local/sbin/audioos-apply --offline

say "DNS (systemd-resolved)"
# Poslednje, jer menja /etc/resolv.conf.
apt-get install -y systemd-resolved
systemctl enable systemd-resolved.service

say "Čišćenje"
apt-get -y autoremove --purge
apt-get clean
rm -rf /var/lib/apt/lists/*

echo
echo "Audio\$OS provision završen (profil: ${P_NAME:-generic}). Kernel parametri: $(cat /etc/audioos/cmdline)"
