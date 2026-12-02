#!/bin/bash
# Audio$OS - builds the test image for QEMU (phase 1): Debian 13 + provision.sh.
# Runs in WSL2 Debian as root:  sudo test/make-image.sh
#
# Output (in $WORK, default /var/tmp/audioos-test):
#   root.img     system disk (ext4, LABEL=audioos-root)
#   music.img    disk with test music (ext4, LABEL=audioos-music)
#   vmlinuz, initrd.img, cmdline
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-/var/tmp/audioos-test}
MIRROR=${MIRROR:-http://deb.debian.org/debian}
mkdir -p "$WORK"

# Tools on the build machine
need=(mmdebstrap sox flac ssh-keygen mkfs.ext4 qemu-system-x86_64 python3 jq curl smbclient)
missing=()
for t in "${need[@]}"; do command -v "$t" >/dev/null || missing+=("$t"); done
if [ ${#missing[@]} -gt 0 ]; then
    apt-get install -y -qq mmdebstrap sox flac openssh-client e2fsprogs qemu-system-x86 python3-minimal jq curl smbclient >/dev/null
fi

# SSH key for the test
KEY=$WORK/id_test
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N '' -C audioos-test -f "$KEY"

# Copy of the repo for the chroot (without .git)
rm -rf "$WORK/src"; mkdir -p "$WORK/src"
tar -C "$REPO" --exclude=.git --exclude=out -cf - . | tar -C "$WORK/src" -xf -

echo "=== mmdebstrap + provision ==="
rm -rf "$WORK/root"
mmdebstrap --variant=minbase --components="main contrib non-free-firmware" \
    --include=systemd-sysv,ca-certificates,debian-archive-keyring \
    --customize-hook="mkdir -p \"\$1/tmp/audioos\" && cp -a $WORK/src/. \"\$1/tmp/audioos/\"" \
    --customize-hook="chroot \"\$1\" env AUDIOOS_PROFILE=${PROFILE:-vm-test} AUDIOOS_SSH_KEY=\"$(cat "$KEY.pub")\" bash /tmp/audioos/scripts/provision.sh" \
    --customize-hook="rm -rf \"\$1/tmp/audioos\"" \
    trixie "$WORK/root" "$MIRROR"
[ -x "$WORK/root/usr/local/sbin/audioos-status" ] && [ -e "$WORK/root/vmlinuz" ] \
    || { echo "provision failed"; exit 1; }

echo "LABEL=audioos-root / ext4 noatime,errors=remount-ro 0 1" >> "$WORK/root/etc/fstab"

cp -L "$WORK/root/vmlinuz" "$WORK/vmlinuz"
cp -L "$WORK/root/initrd.img" "$WORK/initrd.img"
cp "$WORK/root/etc/audioos/cmdline" "$WORK/cmdline"

echo "=== root.img ==="
rm -f "$WORK/root.img"
truncate -s 6G "$WORK/root.img"
mkfs.ext4 -q -L audioos-root -d "$WORK/root" "$WORK/root.img"

echo "=== music.img (test signal) ==="
# The same layout as the 16 TB disk: Muzika/CD/..., Svasta (owner nobody, as on the server)
M=$WORK/music/Muzika/CD/Audio\$OS\ Test
rm -rf "$WORK/music"; mkdir -p "$M" "$WORK/music/Svasta"
# Noise (not a tone) so the bit-for-bit comparison is unambiguous; 48 kHz/16 bit like QEMU usb-audio.
sox -n -r 48000 -b 16 -c 2 "$WORK/noise48.wav" synth 20 whitenoise vol 0.5
flac -s -f --tag=ARTIST="Audio\$OS" --tag=ALBUM="Audio\$OS Test" --tag=TITLE="Noise 48k16" \
    --tag=TRACKNUMBER=1 -o "$M/01 Noise 48k16.flac" "$WORK/noise48.wav"
chown -R 65534:65534 "$WORK/music/Muzika" "$WORK/music/Svasta"
chmod 0777 "$WORK/music/Muzika" "$WORK/music/Svasta"
rm -f "$WORK/music.img"
truncate -s 512M "$WORK/music.img"
mkfs.ext4 -q -L audioos-music -d "$WORK/music" "$WORK/music.img"

echo
echo "Gotovo. Pokretanje: test/run-vm.sh"
