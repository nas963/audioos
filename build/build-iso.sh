#!/bin/bash
# Audio$OS - pravi instalacioni ISO (UEFI + BIOS, USB ili DVD).
# Pokreće se u WSL2 Debian kao root:
#
#   wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/build/build-iso.sh
#
# Promenljive:
#   SSH_KEY_FILE   (opciono) javni SSH ključ koji se ugrađuje u ISO - dobija ga svako ko
#                  instalira sa tog ISO-a; bez njega: podrazumevana lozinka audio/audio
#   INSTALL_CONF   install.conf za automatsku instalaciju (samo za testiranje!)
#   OUT            izlazni folder (podrazumevano <repo>/out)
#   WORK           radni folder (podrazumevano /var/tmp/audioos-iso)
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-/var/tmp/audioos-iso}
OUT=${OUT:-$REPO/out}
MIRROR=${MIRROR:-http://deb.debian.org/debian}
VERSION="$(date +%Y%m%d)-$(git -c safe.directory='*' -C "$REPO" describe --always --dirty 2>/dev/null || echo dev)"

need=(mmdebstrap mksquashfs grub-mkrescue xorriso mformat)
for t in "${need[@]}"; do
    command -v "$t" >/dev/null || {
        apt-get install -y -qq mmdebstrap squashfs-tools grub-efi-amd64-bin grub-pc-bin \
            grub-common xorriso mtools >/dev/null; break; }
done

echo "=== Audio\$OS ISO $VERSION ==="
rm -rf "$WORK/src" "$WORK/root" "$WORK/iso"
mkdir -p "$WORK/src" "$WORK/iso/live" "$WORK/iso/audioos" "$WORK/iso/boot/grub" "$OUT"
tar -C "$REPO" --exclude=.git --exclude=out -cf - . | tar -C "$WORK/src" -xf -

echo "--- sistem (mmdebstrap + provision) ---"
mmdebstrap --variant=minbase --components="main contrib non-free-firmware" \
    --include=systemd-sysv,ca-certificates,debian-archive-keyring \
    --customize-hook="mkdir -p \"\$1/tmp/audioos\" && cp -a $WORK/src/. \"\$1/tmp/audioos/\"" \
    --customize-hook="chroot \"\$1\" env AUDIOOS_VERSION=$VERSION AUDIOOS_EXTRA_PACKAGES='live-boot live-boot-initramfs-tools' bash /tmp/audioos/scripts/provision.sh" \
    --customize-hook="rm -rf \"\$1/tmp/audioos\"" \
    --customize-hook="echo audioos-install > \"\$1/etc/hostname\"" \
    trixie "$WORK/root" "$MIRROR" > "$WORK/mmdebstrap.log" 2>&1 \
    || { tail -40 "$WORK/mmdebstrap.log"; exit 1; }
[ -x "$WORK/root/usr/local/sbin/audioos-install" ] && [ -e "$WORK/root/vmlinuz" ] \
    || { tail -40 "$WORK/mmdebstrap.log"; echo "provision nije uspeo"; exit 1; }

echo "--- squashfs ---"
cp -L "$WORK/root/vmlinuz" "$WORK/iso/live/vmlinuz"
cp -L "$WORK/root/initrd.img" "$WORK/iso/live/initrd.img"
mksquashfs "$WORK/root" "$WORK/iso/live/filesystem.squashfs" -comp zstd -Xcompression-level 15 \
    -noappend -quiet
echo "$VERSION" > "$WORK/iso/audioos/version"
if [ -n "${SSH_KEY_FILE:-}" ]; then
    cp "$SSH_KEY_FILE" "$WORK/iso/audioos/authorized_keys"
    echo "SSH ključ ugrađen: $(cut -c1-40 "$SSH_KEY_FILE")..."
fi
[ -n "${INSTALL_CONF:-}" ] && cp "$INSTALL_CONF" "$WORK/iso/audioos/install.conf"

echo "--- GRUB ---"
cat > "$WORK/iso/boot/grub/grub.cfg" <<'EOF'
set timeout=5
set default=0
serial --unit=0 --speed=115200
terminal_input console serial
terminal_output console serial

menuentry 'Install Audio$OS / Instaliraj Audio$OS' {
    linux /live/vmlinuz boot=live quiet systemd.unit=audioos-installer.target efi=runtime console=tty0 console=ttyS0,115200n8
    initrd /live/initrd.img
}
menuentry 'Install Audio$OS (verbose / dijagnostika)' {
    linux /live/vmlinuz boot=live systemd.unit=audioos-installer.target efi=runtime console=tty0 console=ttyS0,115200n8
    initrd /live/initrd.img
}
EOF

ISO="$OUT/audioos-$VERSION.iso"
grub-mkrescue -o "$WORK/audioos.iso" "$WORK/iso" -- -volid AUDIOOS >/dev/null 2>&1 \
    || grub-mkrescue -o "$WORK/audioos.iso" "$WORK/iso" -- -volid AUDIOOS
cp "$WORK/audioos.iso" "$ISO"
basename "$ISO" > "$OUT/LATEST"
echo
echo "ISO: $ISO ($(du -h "$ISO" | cut -f1))"
