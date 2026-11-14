#!/bin/bash
# Audio$OS - pokreće test VM u pozadini.
#   BOOT=kernel (podrazumevano)  root.img iz make-image.sh, kernel direktno
#   BOOT=disk                    target.img instaliran iz ISO-a, UEFI (OVMF) + GRUB
#   SSH:  ssh -i $WORK/id_test -p 2222 audio@127.0.0.1
#   LMS:  http://127.0.0.1:9000
# USB DAC je emuliran (QEMU usb-audio, 48 kHz/16 bit); sve što "svira" upisuje se u
# $WORK/dac-out.wav, bez mešanja i promene jačine (mixing-engine=off). Drugi DAC (DAC2_CARD):
# $WORK/dac2-out.wav.
set -euo pipefail
WORK=${WORK:-/var/tmp/audioos-test}
BOOT=${BOOT:-kernel}
SMP=${SMP:-4}   # npr. 4,sockets=1,cores=2,threads=2 = procesor sa Hyper-Threading-om
# FIRMWARE=bios: boot sa diska bez UEFI-ja, SATA disk i e1000 mreža (kao VMware VM)
FIRMWARE=${FIRMWARE:-uefi}
NIC=virtio-net-pci; [ "$FIRMWARE" = bios ] && NIC=e1000
cd "$WORK"
[ -f pid ] && kill -0 "$(cat pid)" 2>/dev/null && { echo "VM već radi (pid $(cat pid))"; exit 0; }
rm -f dac-out.wav dac2-out.wav console.log

if [ "$BOOT" = disk ] && [ "$FIRMWARE" = bios ]; then
    boot=(-drive file=target.img,if=none,format=raw,id=sys0 -device ide-hd,drive=sys0,bus=ide.2,bootindex=0)
elif [ "$BOOT" = disk ]; then
    boot=(-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd
          -drive if=pflash,format=raw,file="$WORK/efivars.fd"
          -drive file=target.img,if=none,format=raw,id=sys0
          -device virtio-blk-pci,drive=sys0,bootindex=0)
else
    boot=(-kernel vmlinuz -initrd initrd.img
          -append "root=LABEL=audioos-root rw console=ttyS0 $(sed 's/audioos.overlay=1/audioos.overlay=0/' cmdline)"
          -drive file=root.img,if=virtio,format=raw)
fi

qemu-system-x86_64 \
    -enable-kvm -cpu host -smp "$SMP" -m 2048 -machine q35 \
    "${boot[@]}" \
    -drive file=music.img,if=virtio,format=raw \
    -drive if=none,id=cd1,media=cdrom -device ide-cd,drive=cd1 \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:9000-:9000,hostfwd=tcp:127.0.0.1:4450-:445 \
    -device "$NIC",netdev=n0 \
    -audiodev wav,id=snd0,path="$WORK/dac-out.wav",out.mixing-engine=off \
    -device qemu-xhci,id=xhci -device usb-audio,audiodev=snd0,bus=xhci.0 \
    -audiodev wav,id=snd1,path="$WORK/dac2-out.wav",out.mixing-engine=off \
    -device usb-audio,audiodev=snd1,bus=xhci.0 \
    -display none -serial file:console.log \
    -daemonize -pidfile pid
echo "VM pokrenut (pid $(cat pid), boot=$BOOT). Konzola: $WORK/console.log"
