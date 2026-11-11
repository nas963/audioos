# Audio$OS

Minimalni Linux za muzički server: **Lyrion Music Server** + lokalni **USB DAC**
(bit-perfect, DSD native/DoP) + CD ripovanje, na **Debian 13 sa PREEMPT_RT kernelom**.
Optimizovan za reprodukciju od prvog boota, a hardver se detektuje sam.

Dizajn: [docs/DIZAJN.md](docs/DIZAJN.md)

## Status

| Faza | Stanje |
|---|---|
| 1. Recept + skripte, test u VM-u | gotovo – svi testovi u VM-u prolaze (vidi ispod) |
| 2. ISO + instaler, read-only root | gotovo – instalacija iz ISO-a testirana u VM-u (UEFI) |
| 3. Tuning na N100 + DAC-ovi | – |
| 4. CD ripovanje | – |
| 5. Uglačavanje, migracija LMS-a | – |

## Struktura

```
config/packages.list        paketi
rootfs/                     fajlovi koji se kopiraju u sistem (/etc, /usr/local)
  usr/local/sbin/audioos-*  alati
  usr/local/lib/audioos/    defaults.conf + zajedničke funkcije
profiles/<ime>/             sve specifično za jednu mašinu (disk, mreža, LMS folderi, Samba)
  n100-ns/                  kućni server: WD 16 TB na /mnt/wd16tb, 192.168.1.201, Samba deljenja
  vm-test/                  isto kao n100-ns, ali test disk i DHCP (za QEMU)
scripts/provision.sh        Debian 13 -> Audio$OS: paketi, LMS, servisi (treba internet)
scripts/configure.sh        primena profila, bez interneta (koristi i instaler)
build/build-iso.sh          instalacioni ISO
test/                       test image, VM, automatski testovi
```

## ISO i instalacija

Pravljenje (WSL2 Debian, ~5 min), sa tvojim javnim SSH ključem ugrađenim u ISO:

```bash
wsl -d Debian -u root -- env SSH_KEY_FILE=/mnt/c/Users/nenad/.ssh/lyrion_ed25519.pub bash /mnt/c/AI/AudioOS/build/build-iso.sh
```

Rezultat: `out/audioos-<datum>-<verzija>.iso`. Na USB se upisuje sa Rufus-om (DD režim)
ili balenaEtcher-om. U BIOS-u: UEFI boot sa USB-a.

Instaler (na ekranu, tastatura):
1. profil mašine (`n100-ns` za kućni server),
2. disk za sistem – diskovi veći od 2 TB (muzika) se **ne prikazuju**, a izbor se
   potvrđuje kucanjem imena diska,
3. lozinka za korisnika `audio` (prazno = samo SSH ključ).

Raspored diska: EFI 512 MB | root 16 GB | `/data` (ostatak). Disk sa muzikom se ne dira.

### Read-only root

Sistem radi u RAM-u preko overlay-a; disk sa sistemom se ne menja, pa nestanak struje
ne može da ga ošteti. Posle restarta je sve kao pri instalaciji, osim trajnih podataka
na `/data`: LMS (baza, podešavanja, plugin-i), `/etc/audioos`, `/home`, plejliste, Samba.

| Potrebno | Kako |
|---|---|
| promena Audio$OS podešavanja | `nano /etc/audioos/audioos.conf` → `sudo audioos-apply` (trajno) |
| trajna izmena sistema (npr. smb.conf) | `sudo audioos-rw` → izmeni → `exit` → `sudo reboot` |
| ažuriranje | `sudo audioos-update` → `sudo reboot` |
| isključiti read-only | `READONLY_ROOT=off` u audioos.conf → `sudo audioos-apply` → restart |

## Alati na sistemu

| Komanda | Šta radi |
|---|---|
| `audioos-status [--latency]` | stanje sistema, DAC-a, LMS-a; opciono merenje latencije |
| `sudo audioos-apply` | primeni `/etc/audioos/audioos.conf` |
| `sudo audioos-update [system\|lms\|kernel] [--check]` | ažuriranje |
| `audioos-dac-detect` | ponovo detektuj DAC (radi i sam, kad se DAC uključi) |
| `sudo audioos-rw [komanda]` | trajne izmene sistema dok je root read-only |

Sva podešavanja i njihove podrazumevane vrednosti: `/usr/local/lib/audioos/defaults.conf`.

## Test u VM-u (WSL2 Debian, root)

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/make-image.sh
```
```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/run-vm.sh
```
```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/smoke-test.sh
```

Instalacija iz ISO-a, potpuno automatski (UEFI/OVMF, profil `vm-test`, posle
`make-image.sh` i `build-iso.sh`): instalira, butuje sa diska, proverava read-only
root kroz restart i pokreće smoke test:

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

VM ima emulirani USB DAC (48 kHz/16 bit); test pušta FLAC kroz LMS i squeezelite i
proverava da je ono što stigne na DAC bit-identično izvoru.

**Napomena o bit-perfect testu:** QEMU emulacija USB audio uređaja gubi cele USB
pakete (1 ms), jer ne prati izohroni prenos u realnom vremenu. Test zato proverava da
je *svaki* uzorak koji stigne identičan izvoru i da je redosled očuvan, a izgubljene
pakete samo prijavljuje. Time se dokazuje da LMS → squeezelite → ALSA ne menja signal
(jačina, dither, resampling). Gubitak paketa je osobina emulatora; na pravom hardveru
se proverava posebno (faza 3).

**Šta VM ne može da proveri** (faza 3, na N100): DSD (native/DoP) sa pravim DAC-om,
CPU governor i C-stanja, RT latenciju, hotplug DAC-a.
