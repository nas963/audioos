#!/bin/bash
# Audio$OS - pokreće test VM u pozadini.
#   SSH:  ssh -i $WORK/id_test -p 2222 audio@127.0.0.1
#   LMS:  http://127.0.0.1:9000
# USB DAC je emuliran (QEMU usb-audio, 48 kHz/16 bit); sve što "svira" upisuje se u
# $WORK/dac-out.wav, bez mešanja i promene jačine (mixing-engine=off).
set -euo pipefail
WORK=${WORK:-/var/tmp/audioos-test}
cd "$WORK"
[ -f pid ] && kill -0 "$(cat pid)" 2>/dev/null && { echo "VM već radi (pid $(cat pid))"; exit 0; }
rm -f dac-out.wav console.log
qemu-system-x86_64 \
    -enable-kvm -cpu host -smp 4 -m 2048 -machine q35 \
    -kernel vmlinuz -initrd initrd.img \
    -append "root=LABEL=audioos-root rw console=ttyS0 $(cat cmdline)" \
    -drive file=root.img,if=virtio,format=raw \
    -drive file=music.img,if=virtio,format=raw \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:9000-:9000,hostfwd=tcp:127.0.0.1:4450-:445 \
    -device virtio-net-pci,netdev=n0 \
    -audiodev wav,id=snd0,path="$WORK/dac-out.wav",out.mixing-engine=off \
    -device qemu-xhci,id=xhci -device usb-audio,audiodev=snd0,bus=xhci.0 \
    -display none -serial file:console.log \
    -daemonize -pidfile pid
echo "VM pokrenut (pid $(cat pid)). Konzola: $WORK/console.log"
