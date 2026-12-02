#!/bin/bash
# Audio$OS - Mac mini Late 2012 (Macmini6,x): external USB ports on the old USB 2.0 controller.
# At boot Linux switches all 4 external ports to the USB 3.0 controller (xHCI, 00:14.0), so the
# DACs and the CD drive share one controller and one interrupt (IRQ on the isolated core). Ports in
# MACMINI_USB2_PORTS (e.g. "4" for the CD drive) go back to the EHCI controller (00:1d.0, USB 2.0 - the CD
# loses nothing), whose interrupts are handled on the other cores.
# Register XUSB2PR (0xD0 in the xHCI, Intel 7 series): bit N-1 = port N (1 = xHCI, 0 = EHCI);
# XUSB2PRM (0xD4) says which ports may be switched. Valid until a restart; written at
# every boot and after a change in setup. Empty = all ports on USB 3.0 (as without this).
set -u
. /usr/local/lib/audioos/common.sh
audioos_load_config

model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
case "$model" in Macmini6,*) ;; *) exit 0 ;; esac
dev=/sys/bus/pci/devices/0000:00:14.0
# Intel 7 series (Panther Point) xHCI only.
[ "$(cat "$dev/vendor" 2>/dev/null)" = 0x8086 ] && [ "$(cat "$dev/device" 2>/dev/null)" = 0x1e31 ] || exit 0

mask=0
for p in ${MACMINI_USB2_PORTS:-}; do
    case "$p" in [1-4]) mask=$(( mask | 1 << (p - 1) )) ;; *) log "MACMINI_USB2_PORTS: $(M "ignored" "preskočeno"): $p" ;; esac
done
python3 - "$dev/config" "$mask" <<'PY'
import sys
path, mask = sys.argv[1], int(sys.argv[2])
with open(path, 'r+b', buffering=0) as f:
    f.seek(0xd4); prm = f.read(1)[0]
    f.seek(0xd0); old = f.read(1)[0]
    new = (old & ~prm & 0xff) | (prm & ~mask & 0xff)
    if new != old:
        f.seek(0xd0); f.write(bytes([new]))
    ehci = [str(i + 1) for i in range(8) if prm & (1 << i) and not new & (1 << i)]
    print('XUSB2PR 0x%02x -> 0x%02x (USB 2.0: %s)' % (old, new, ' '.join(ehci) or '-'))
PY
