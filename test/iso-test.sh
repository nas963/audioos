#!/bin/bash
# Audio$OS - test of an install from the ISO in QEMU with UEFI (OVMF), without manual steps.
#   1. the ISO boots, the installer (automatic, profile vm-test) installs onto an empty disk
#   2. the system boots from the disk (GRUB from NVRAM)
#   3. read-only root: changes outside /data are gone after a restart, /data stays
#   4. smoke-test.sh (servisi, Samba, LMS, bit-perfect)
# Before this: make-image.sh (music.img, SSH key) and build-iso.sh.
#   PROFILE=vm-test (default)        like n100-ns: 4 cores without HT, disk by label
#   PROFILE=nuc                      general NUC profile: 2 cores / 4 threads (HT), disk automatic
#   PROFILE=vmware                   like a VMware VM: BIOS (no UEFI), SATA disk, e1000 network,
#                                    disk automatic + network folder (MUSIC_SHARE)
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PROFILE=${PROFILE:-vm-test}
if [ "$PROFILE" = nuc ]; then export SMP="4,sockets=1,cores=2,threads=2"; else export SMP=4; fi
export FIRMWARE=uefi; TDISK=/dev/vda; HOST=audioos
# Language: the nuc test in Serbian, the others in English (default).
export TLANG=en; [ "$PROFILE" = nuc ] && TLANG=sr
if [ "$PROFILE" = vmware ]; then FIRMWARE=bios; TDISK=/dev/sda; HOST=audioos-vm; fi
WORK=${WORK:-/var/tmp/audioos-test}
ISO=${ISO:-$REPO/out/$(cat "$REPO/out/LATEST" 2>/dev/null)}
[ -f "$ISO" ] || { echo "no ISO ($ISO) - run build/build-iso.sh"; exit 1; }
[ -f "$WORK/music.img" ] && [ -f "$WORK/id_test" ] || { echo "pokreni prvo test/make-image.sh"; exit 1; }
command -v mcopy >/dev/null || apt-get install -y -qq mtools dosfstools ovmf >/dev/null
[ -f /usr/share/OVMF/OVMF_CODE_4M.fd ] || apt-get install -y -qq ovmf >/dev/null
cd "$WORK" || exit 1
[ -f pid ] && kill "$(cat pid)" 2>/dev/null; sleep 1

SSH=(ssh -q -i "$WORK/id_test" -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o ConnectTimeout=5 audio@127.0.0.1)
r() { "${SSH[@]}" "$@"; }
FAIL=0
ok()  { echo "  OK    $*"; }
bad() { echo "  FAIL  $*"; FAIL=1; }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
wait_ssh() { for _ in $(seq 1 120); do r true 2>/dev/null && return 0; sleep 2; done; return 1; }

echo "ISO: $ISO   profile: $PROFILE   CPU: $SMP"
echo "=== 1. Installation ==="
cat > install.conf <<EOF
PROFILE=$PROFILE
UI_LANG=$TLANG
DISK=$TDISK
AUTO=yes
POWEROFF=yes
SERIAL_CONSOLE=yes
SSH_KEY="$(cat id_test.pub)"
EOF
rm -f seed.img; mkfs.vfat -n AUDIOOS-CFG -C seed.img 8192 >/dev/null
mcopy -i seed.img install.conf ::install.conf
rm -f target.img; truncate -s 32G target.img
cp /usr/share/OVMF/OVMF_VARS_4M.fd efivars.fd
if [ "$FIRMWARE" = bios ]; then
    fw=(-drive file=target.img,if=none,format=raw,id=sys0 -device ide-hd,drive=sys0,bus=ide.2)
else
    fw=(-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd
        -drive if=pflash,format=raw,file=efivars.fd
        -drive file=target.img,if=virtio,format=raw)
fi
start=$(date +%s)
timeout 1200 qemu-system-x86_64 -enable-kvm -cpu host -smp "$SMP" -m 2048 -machine q35 \
    "${fw[@]}" \
    -drive file=music.img,if=virtio,format=raw \
    -drive file=seed.img,if=virtio,format=raw \
    -drive file="$ISO",media=cdrom,if=none,id=cd0 -device ide-cd,drive=cd0,bootindex=0 \
    -display none -serial file:install.log -no-reboot
echo "  installation took $(( $(date +%s) - start )) s"
grep -a -E '^==>|INSTALACIJA NIJE|INSTALLATION FAILED|je instaliran|is installed on|UEFI unos|UEFI entry' install.log | sed 's/^/  | /'
if grep -aqE 'je instaliran|is installed on' install.log; then ok "installer finished"; else bad "installer did not finish"; tail -40 install.log; exit 1; fi
if [ "$FIRMWARE" = bios ]; then
    check "GRUB for BIOS written" grep -aqE "GRUB za BIOS \(legacy\) upisan|GRUB for BIOS \(legacy\) written" install.log
else
    check "UEFI boot entry written"            grep -aqE "UEFI unos 'audioos' upisan|UEFI entry 'audioos' written" install.log
fi

echo "=== 2. Boot from the disk ($FIRMWARE + GRUB) ==="
BOOT=disk bash "$REPO/test/run-vm.sh"
wait_ssh && ok "system booted, SSH works" || { bad "SSH not reachable"; tail -40 console.log; exit 1; }
if [ "$FIRMWARE" = bios ]; then
    check "boot in BIOS (legacy) mode" r 'test ! -d /sys/firmware/efi'
else
    check "GRUB in UEFI NVRAM / boot from disk" r 'test -d /sys/firmware/efi'
fi
check "root is an overlay (read-only)" r 'test "$(findmnt -no FSTYPE /)" = overlay'
check "real root mounted ro"                r 'findmnt -no OPTIONS /media/root-ro | grep -qw ro'
check "/data mounted"                         r 'findmnt /data'
check "LMS data on /data" r 'findmnt -no SOURCE /var/lib/squeezeboxserver | grep -q "data/lms\|\[/lms\]"'
check "/etc/audioos on /data" r 'findmnt /etc/audioos'
check "unique machine-id"                  r 'test -s /etc/machine-id'
check "hostname from the profile ($HOST)"          r "test \"\$(hostname)\" = $HOST"
check "live-boot removed"                     r '! dpkg -l live-boot 2>/dev/null | grep -q ^ii'

echo "=== 3. Read-only root across a restart ==="
r 'sudo touch /etc/should-vanish && echo persist | sudo tee /etc/audioos/should-persist >/dev/null'
r 'sudo audioos-rw touch /etc/written-by-rw'
r 'sudo systemctl reboot' || true
sleep 10
wait_ssh && ok "restart" || { bad "SSH does not work after the restart"; exit 1; }
check "change outside /data gone"               r 'test ! -e /etc/should-vanish'
check "change on /data kept" r 'test -e /etc/audioos/should-persist'
check "audioos-rw change persistent"               r 'test -e /etc/written-by-rw'
r 'sudo rm -f /etc/audioos/should-persist; sudo audioos-rw rm -f /etc/written-by-rw' >/dev/null 2>&1

echo "=== 4. Smoke test ==="
bash "$REPO/test/smoke-test.sh" | grep -v '^  | '
[ "${PIPESTATUS[0]}" = 0 ] || FAIL=1

echo
[ $FAIL = 0 ] && echo "ISO TEST PASSED" || echo "ISO TEST FAILED"
exit $FAIL
