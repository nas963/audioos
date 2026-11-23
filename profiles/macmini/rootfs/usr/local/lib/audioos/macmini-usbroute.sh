#!/bin/bash
# Audio$OS - Mac mini Late 2012 (Macmini6,x): spoljni USB portovi na stari USB 2.0 kontroler.
# Linux pri bootu prebacuje sva 4 spoljna porta na USB 3.0 kontroler (xHCI, 00:14.0), pa su
# DAC-ovi i CD na istom kontroleru i istom prekidu (IRQ na izolovanom jezgru). Portovi iz
# MACMINI_USB2_PORTS (npr. "4" za CD) vraćaju se na EHCI kontroler (00:1d.0, USB 2.0 - CD
# ništa ne gubi), čiji se prekidi obrađuju na ostalim jezgrima.
# Registar XUSB2PR (0xD0 u xHCI-ju, Intel 7-serija): bit N-1 = port N (1 = xHCI, 0 = EHCI);
# XUSB2PRM (0xD4) kaže koji portovi smeju da se prebacuju. Važi do restarta; upisuje se pri
# svakom bootu i posle promene u setup-u. Prazno = svi portovi na USB 3.0 (kao bez ovoga).
set -u
. /usr/local/lib/audioos/common.sh
audioos_load_config

model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
case "$model" in Macmini6,*) ;; *) exit 0 ;; esac
dev=/sys/bus/pci/devices/0000:00:14.0
# Samo Intel 7-serija (Panther Point) xHCI.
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
