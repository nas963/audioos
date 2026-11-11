# AudioOS – tehnički dizajn (v0.1, nacrt)

Minimalni Linux za muzički server: Lyrion Music Server (LMS) + lokalni USB DAC +
CD ripovanje, sa RT kernelom i audio optimizacijama uključenim od prvog boota.
Isporučuje se kao ISO koji se sam instalira.

## 1. Ciljevi i ne-ciljevi

**Ciljevi**
- Najbolji mogući zvuk na lokalnom USB DAC-u (bit-perfect, izolovano jezgro, RT).
- Pouzdan sistem kao uređaj: preživi nestanak struje, sam se oporavi, noćni restart.
- Puna kontrola: SSH/root, LMS i ostali softver se ažuriraju kad korisnik hoće.
- Prenosiv: nova ploča ili novi DAC = nova detekcija, bez menjanja recepta.
- Ceo sistem opisan kao kod u ovom repozitorijumu; ISO se pravi jednom komandom.

**Ne-ciljevi**
- Grafičko okruženje, web panel za sistem (LMS web interfejs ostaje).
- Roon, AirPlay, Spotify Connect i sl. (mogu kasnije kao opcioni moduli).
- Podrška za ARM (RPi endpointi ostaju na postojećem OS-u).

## 2. Ciljni hardver (prvi profil)

| Deo | Model |
|---|---|
| Ploča/CPU | ASRock N100DC-ITX, Intel N100 (4 jezgra, bez HT) |
| RAM | 32 GB |
| Sistemski disk | 256 GB NVMe |
| Muzika | 16 TB HDD |
| Lokalni DAC | FiiO R2R / SMSL M8A / Topping E50 (USB, DSD) |
| Mrežni endpointi | RPi + squeezelite; FiiO SR11 preko UPnP/DLNA bridge-a |
| CD | SATA ili USB optički drajv (opciono) |

## 3. Osnova

- **Debian 13 (trixie), amd64**, minimalna instalacija.
- **Kernel: `linux-image-rt-amd64`** (6.12 LTS, PREEMPT_RT) iz Debian repoa. Verzija
  se zaključava (`apt-mark hold`), menja se samo svesno.
- Firmware: samo `firmware-intel-misc`/`intel-microcode` i ono što ploča traži;
  `firmware-linux-free` umesto celog nonfree paketa gde je moguće.
- Init: systemd; mreža: systemd-networkd (DHCP default, statička IP opciono);
  vreme: chrony; pristup: OpenSSH.

## 4. Softverske komponente

| Komponenta | Izvor | Uloga |
|---|---|---|
| Lyrion Music Server | zvanični `.deb` sa lms-community.org | biblioteka, streaming |
| UPnP/DLNA bridge | LMS plugin (instalira se kroz LMS) | FiiO SR11 |
| squeezelite | Debian paket (DSD + soxr podrška proverena) ili build iz izvora | lokalni USB DAC |
| whipper | Debian | sigurno ripovanje CD-a (AccurateRip, MusicBrainz, omot) |
| beets | Debian | naknadno sređivanje metapodataka i omota |
| cdparanoia | Debian | čitanje CD-a za reprodukciju |
| hdparm | Debian | spin-down 16 TB diska |
| rt-tests | Debian | merenje latencije (`cyclictest`) |

Alati `audioos-*` (bash skripte u ovom repou) povezuju sve ovo:
`audioos-update`, `audioos-dac-detect`, `audioos-tune`, `audioos-rip`, `audioos-status`.

## 5. Raspored diskova

**NVMe (sistem)**

| Particija | Veličina | FS | Mount | Napomena |
|---|---|---|---|---|
| EFI | 512 MB | vfat | /boot/efi | |
| root | 16 GB | ext4 | / | **read-only**, overlay u RAM-u |
| data | ostatak | ext4 | /data | LMS podešavanja, baza, keš, logovi, rip staging |

- Root je montiran samo za čitanje; promene u radu idu u RAM i nestaju pri restartu.
  Zato isključivanje struje ne može da ošteti sistem.
- `audioos-update` privremeno prebacuje root u režim pisanja, ažurira, vraća read-only.
- `/var/lib/squeezeboxserver`, `/var/log` (perzistentni deo) i `/etc/audioos` su
  bind-mount sa `/data`.

**HDD (muzika)**
- Ne formatira se i ne dira se pri instalaciji. Montira se po UUID-u na `/music`
  (`noatime`), sa spin-down posle 20 min neaktivnosti.
- CD rip-ovi idu u `/music/CD-Rips/`.

**Instaler** odbija da piše na disk veći od 2 TB i na disk sa postojećim particijama
osim ako se ime diska ručno ne ukuca kao potvrda.

## 6. Audio lanac (lokalni DAC)

```
fajl (HDD) → LMS → squeezelite (izolovano jezgro, SCHED_FIFO) → ALSA hw: → USB → DAC
```

- **Bit-perfect:** direktno na `hw:CARD=…`, bez dmix/plug sloja, bez resamplovanja,
  bez softverske jačine (LMS „fixed volume 100%"; jačina na DAC-u/pojačalu).
- **DSD:** automatska detekcija (vidi 7). Native DSD (`DSD_U32_BE`/`U32_LE`) ako ga
  kernel nudi za taj DAC, inače DoP. Cilj DSD256; minimalno DSD64.
- **Baferi:** veliki stream/output bafer (npr. `-b 500000:2000000`), ceo fajl se čita
  unapred → disk miruje tokom slušanja.
- **ALSA period/buffer** podesiv u profilu; default konzervativan, fino podešavanje
  merenjem na stvarnom DAC-u.
- **Upsamplovanje:** isključeno po defaultu; prekidač u konfiguraciji
  (npr. PCM → 2×/4× preko soxr, ili PCM → DSD ako bude podržano).

## 7. Hardverska prenosivost: detekcija + profil

Dva sloja:
1. **Detekcija (automatski, pri bootu i hotplug-u)** – rezultat u `/run/audioos/hw.env`:
   - broj jezgara → koje jezgro se izoluje (podrazumevano poslednje);
   - USB kontroler na koji je DAC prikačen → njegov IRQ;
   - DAC: ime kartice, podržani formati i frekvencije iz `/proc/asound/cardX/stream0`;
   - mrežni interfejs, optički drajv, muzički disk po labeli/UUID-u.
2. **Korisnička podešavanja** – `/etc/audioos/audioos.conf` (jednostavan `KEY=value`,
   u fazi 2 trajno na `/data`), pregazi bilo šta iz detekcije. Primeri: `ISOLATE_CPU=3`,
   `DSD_MODE=dop`, `UPSAMPLE=off`, `PMQOS_LATENCY_US=0`, `NIGHTLY_REBOOT=04:00`.
   Sve opcije sa opisom: `/usr/local/lib/audioos/defaults.conf`. Primena: `sudo audioos-apply`.

`audioos-dac-detect` se pokreće iz udev-a kad se DAC uključi, generiše argumente
za squeezelite i restartuje ga. Novi DAC = samo ga prikačiš.

## 8. Podešavanja za zvuk (profil „kvalitet", default)

**Kernel parametri** (generišu se iz profila):
`threadirqs isolcpus=domain,managed_irq,<N> nohz_full=<N> rcu_nocbs=<N>
irqaffinity=<ostala jezgra> usbcore.autosuspend=-1 nowatchdog nmi_watchdog=0
intel_idle.max_cstate=<CSTATE_LIMIT> audit=0 quiet`

**Pri bootu (`audioos-tune`)**:
- CPU governor `performance`; turbo ostaje uključen (podesivo).
- IRQ USB kontrolera DAC-a i squeezelite → izolovano jezgro; RT prioritet
  IRQ niti USB kontrolera iznad ostalih.
- squeezelite `SCHED_FIFO` (prioritet ispod USB IRQ niti), `mlockall`.
- LMS i ostalo → preostala jezgra, normalan prioritet; whipper/skeniranje sa `nice`/`ionice`.
- Isključeno: onboard HDA zvuk, WiFi, Bluetooth, nepotrebni moduli (blacklist).
- `vm.swappiness=1`, bez swap-a; journald u RAM-u sa ograničenom veličinom.
- Bez cron/timer zadataka tokom reprodukcije osim noćnog restarta.

**Sigurnosne mitigacije CPU-a** (`mitigations=`): podrazumevano uključene; opcija
`MITIGATIONS=off` za LAN-only server, uz jasnu napomenu.

**Merljivo**: `audioos-status --latency` pokreće `cyclictest` na izolovanom jezgru;
cilj je max latencija ispod ~50 µs pod opterećenjem (skeniranje + rip).

## 9. CD: ripovanje i reprodukcija

- **Ubaci disk → automatski rip**: udev → `audioos-rip@.service` → whipper
  (AccurateRip provera, MusicBrainz metapodaci, omot ugrađen + `cover.jpg`) →
  FLAC u `/music/CD-Rips/Izvođač/Album (godina)/` → izbacivanje diska →
  LMS rescan preko CLI-ja (port 9090).
- Rip radi na neizolovanim jezgrima sa niskim prioritetom; može da teče dok
  muzika svira, ali je opcija `RIP_WHEN_PLAYING=defer` (čeka pauzu) default.
- **Nepoznat disk**: rip u `/music/CD-Rips/_Nepoznato/<disc-id>/`, sređuje se
  kasnije sa `beet import`.
- **Status**: `audioos-status` pokazuje tok ripa; log u `/data/log/rip/`.
- **Direktna reprodukcija CD-a**: LMS CDplayer plugin. *Mora se proveriti* na
  aktuelnom LMS-u pre nego što postane deo default instalacije.

## 10. Pouzdanost

- Root samo za čitanje (vidi 5).
- systemd `Restart=always` za LMS i squeezelite; hardverski watchdog
  (`RuntimeWatchdogSec`) za zamrznut sistem.
- Noćni restart u `NIGHTLY_REBOOT` (default 04:00), preskače se ako bilo koji
  plejer u LMS-u svira; pokušava ponovo za 30 min.
- `audioos-update` pravi snimak `/data` konfiguracije pre ažuriranja.

## 11. Pristup i bezbednost

- Korisnik `audio` (sudo), root login preko SSH isključen.
- Instaler traži SSH javni ključ ili postavlja početnu lozinku koja se mora
  promeniti pri prvoj prijavi.
- Otvoreni portovi: 22 (SSH), 9000 (LMS web), 9090 (LMS CLI), 3483 (SlimProto),
  UPnP/SSDP za bridge.

## 12. Build i testiranje

- Build: `live-build` u WSL2 Debian 13 → `make iso` → `out/audioos-<verzija>.iso`.
- ISO butuje živi sistem + `audioos-install` (automatska instalacija na NVMe).
- Test u QEMU/OVMF (UEFI): boot, instalacija, servisi, LMS dostupan, rip simulacija.
- RT latencija i zvuk se **ne mogu** verifikovati u VM-u → samo na N100.

## 13. Faze

| Faza | Isporuka | Gotovo kad |
|---|---|---|
| 1 | Recept + skripte, instalacija na postojeću mašinu ili VM | LMS radi, squeezelite svira u VM-u (null izlaz) |
| 2 | ISO + instaler | Čista instalacija u QEMU bez ručnih koraka |
| 3 | Tuning + detekcija DAC-a | Na N100: bit-perfect, DSD256 na lokalni DAC, cyclictest u cilju |
| 4 | CD modul | Ubačen disk završi kao tagovan FLAC u LMS-u |
| 5 | Uglačavanje | Update procedura, dokumentacija, drugi hardverski profil |

## 14. Odluke (ranije otvorena pitanja)

1. 16 TB disk je **ext4** – montira se kakav jeste.
2. LMS podešavanja i plugin-i se **migriraju** sa postojećeg servera (alat u fazi 5).
3. CD drajv: podržani i SATA i USB; **USB je prioritet** za testiranje.
4. `MITIGATIONS=on` po defaultu.
5. Ime: **Audio$OS** (prikaz: motd, status, ime plejera u LMS-u). Tehnički naziv
   (hostname, fajlovi, ISO) je `audioos`, jer `$` nije dozvoljen u hostname-u i
   ima posebno značenje u shell-u.
