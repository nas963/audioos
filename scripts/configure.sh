#!/bin/bash
# Audio$OS - applies a machine profile. Works without a network (the installer runs it in the chroot
# of the target system; provision.sh calls it when an image is built with a profile).
#
#   AUDIOOS_PROFILE=n100-ns ./scripts/configure.sh
#
# Environment variables (they win over the profile):
#   AUDIOOS_PROFILE, AUDIOOS_SSH_KEY, AUDIOOS_PASSWORD, AUDIOOS_MUSIC_SPEC,
#   AUDIOOS_HOSTNAME, AUDIOOS_TARGET_CPUS, AUDIOOS_UI_LANG (en|sr),
#   AUDIOOS_DEFAULT_PASSWORD=yes (the password is the default "audio")
set -euo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "run as root"

# --- Profil ---
P_NAME=""; P_HOSTNAME=""; P_TARGET_CPUS=""; P_MUSIC_SPEC=""; P_MUSIC_MOUNT=""
P_LMS_MEDIADIRS=""; P_LMS_PLAYLISTDIR=""; P_NET_ADDRESS=""; P_NET_GATEWAY=""; P_NET_DNS=""
PROFILE_DIRS=()
load_profile() {
    local d=$HERE/profiles/$1 base
    [ -f "$d/profile.env" ] || die "profile '$1' does not exist ($d/profile.env)"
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
echo "Profile: ${P_NAME:-generic}  hostname: $HOSTNAME_NEW  music: $MUSIC_DIR"

# --- Profile files (e.g. smb.conf) ---
for d in "${PROFILE_DIRS[@]}"; do
    [ -d "$d/rootfs" ] || continue
    cp -a "$d/rootfs/." /
    # systemd services of the profile (e.g. audioos-macmini-autopower) are enabled.
    for u in "$d"/rootfs/etc/systemd/system/*.service; do
        [ -f "$u" ] || continue
        systemctl enable "$(basename "$u")" >/dev/null 2>&1 || echo "WARNING: cannot enable $(basename "$u")" >&2
    done
done
mkdir -p /etc/audioos
echo "${P_NAME:-generic}" > /etc/audioos/profile
if ! grep -q '^MUSIC_DIR=' /etc/audioos/audioos.conf 2>/dev/null; then
    printf '\n# from profile %s\nMUSIC_DIR=%s\n' "${P_NAME:-generic}" "$MUSIC_DIR" >> /etc/audioos/audioos.conf
fi
# The profile does not name a music disk: it is found automatically at every boot (audioos-music-mount).
if [ -z "$MUSIC_SPEC" ] && ! grep -q '^MUSIC_AUTO=' /etc/audioos/audioos.conf 2>/dev/null; then
    printf 'MUSIC_AUTO=yes          # largest non-system ext4/xfs/btrfs/exFAT/NTFS disk\n' >> /etc/audioos/audioos.conf
fi
# Language of menus and messages (installer: Language / Jezik).
if [ "${AUDIOOS_UI_LANG:-}" = sr ] && ! grep -q '^UI_LANG=' /etc/audioos/audioos.conf 2>/dev/null; then
    echo 'UI_LANG=sr' >> /etc/audioos/audioos.conf
fi
# Paths that must survive a restart (read-only root): <subfolder on /data> <path>
cat > /etc/audioos/persist.list <<EOF
lms        /var/lib/squeezeboxserver
audioos    /etc/audioos
home       /home
samba      /var/lib/samba
playlists  $PLAYLIST_DIR
EOF

# --- Sistem ---
echo "$HOSTNAME_NEW" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
127.0.1.1   $HOSTNAME_NEW
::1         localhost ip6-localhost ip6-loopback
EOF

if [ -n "$P_NET_ADDRESS" ]; then
    {
        echo "# Audio\$OS - static address (profile $P_NAME)"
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

# --- Korisnik ---
if [ -n "${AUDIOOS_SSH_KEY:-}" ]; then
    install -d -m 700 -o audio -g audio /home/audio/.ssh
    printf '%s\n' "$AUDIOOS_SSH_KEY" > /home/audio/.ssh/authorized_keys
    chown audio:audio /home/audio/.ssh/authorized_keys
    chmod 600 /home/audio/.ssh/authorized_keys
fi
rm -f /etc/sudoers.d/audioos-nopasswd
if [ -n "${AUDIOOS_PASSWORD:-}" ]; then
    echo "audio:$AUDIOOS_PASSWORD" | chpasswd
    # Default password (audio): a marker for the warning (motd, setup) until it is changed.
    rm -f /etc/audioos/default-password
    if [ "${AUDIOOS_DEFAULT_PASSWORD:-}" = yes ]; then touch /etc/audioos/default-password; fi
else
    # SSH key only: password locked, sudo without a password.
    passwd -l audio >/dev/null
    echo 'audio ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/audioos-nopasswd
    chmod 440 /etc/sudoers.d/audioos-nopasswd
fi

# --- Music and playlists ---
mkdir -p "$MUSIC_DIR"
if [ -n "$MUSIC_SPEC" ] && ! grep -q "[[:space:]]${MUSIC_DIR}[[:space:]]" /etc/fstab 2>/dev/null; then
    echo "$MUSIC_SPEC $MUSIC_DIR ext4 defaults,noatime,nofail,x-systemd.device-timeout=10s 0 2" >> /etc/fstab
fi
mkdir -p "$PLAYLIST_DIR"
chmod 0777 "$PLAYLIST_DIR"

# --- LMS ---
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
        # Material Skin (built into the ISO, audioos-lms-plugins) as the default web skin.
        if [ -f /var/lib/squeezeboxserver/cache/InstalledPlugins/Plugins/MaterialSkin/install.xml ]; then
            echo "skin: material"
        fi
    } > "$LMS_PREFS/server.prefs"
fi
chown -R squeezeboxserver:nogroup /var/lib/squeezeboxserver 2>/dev/null || true
# The LMS drop-in (dependency on the music disk) is made by audioos-apply below.

testparm -s /etc/samba/smb.conf >/dev/null 2>&1 || die "smb.conf is not valid (testparm)"
/usr/local/sbin/audioos-apply --offline
echo "Audio\$OS configuration applied (profile: ${P_NAME:-generic}). Kernel: $(cat /etc/audioos/cmdline)"
