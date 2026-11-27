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
  nuc/                      opšti profil za Intel NUC 7. gen i noviji (DHCP, disk sa muzikom
                            automatski) - vidi docs/NUC.md
  macmini/                  Apple Mac mini sa Intel procesorom (2011-2014, 2018), DHCP, disk sa
                            muzikom automatski - vidi docs/MACMINI.md
  vmware/                   VMware virtuelna mašina: DHCP, muzika sa mreže (SMB) ili virtuelnog
                            diska - vidi docs/VMWARE.md
  vm-test/                  isto kao n100-ns, ali test disk i DHCP (za QEMU)
vendor/audiocd/             sistemski deo CD plugina: udev, notify, tmpfiles (tools/vendor-audiocd.sh)
vendor/audioin/             sistemski deo AudioIn plugina: tmpfiles (tools/vendor-audioin.sh)
vendor/vumeter/             sistemski deo VUMeter plugina: servis vumeterd (tools/vendor-vumeter.sh)
vendor/sr11bridge/          izmenjeni UPnP bridge za FiiO SR11 (kopija, tools/vendor-sr11bridge.sh)
scripts/provision.sh        Debian 13 -> Audio$OS: paketi, LMS, plugini, servisi (treba internet)
scripts/configure.sh        primena profila, bez interneta (koristi i instaler)
build/build-iso.sh          instalacioni ISO
test/                       test image, VM, automatski testovi
```

## CD plugin (AudioCD)

ISO sadrži plugin AudioCD za Lyrion (Play sa diska iz RAM keša, rip u FLAC sa
cyanrip-om i AccurateRip-om, metapodaci iz MusicBrainz/GnuDB/CD-Text). Rip-ovi idu u
`CD_RIPS_DIR` (`/data/CD-Rips`, Samba deljenje `CD-Rips`). Plugin se razvija u posebnom
repozitorijumu (nas963/lyrion-cd-plugin) i instalira iz svog LMS repozitorijuma kao ostali LMS
plugini (vidi „Ostali LMS plugini“), pa nove verzije stižu bez novog ISO-a. U `vendor/audiocd` je
samo sistemski deo (udev pravilo, audiocd-notify servis, tmpfiles). Njegovo osvežavanje na poslednje
izdanje (tag vX.Y.Z), pa novi ISO:

```bash
bash tools/vendor-audiocd.sh /c/AI/Roon/CD-plugin
```

Ofset drajva (AccurateRip) se podešava u podešavanjima plugina; za ASUS SDRW-08U7M-U je +6.

## Analogni ulaz (AudioIn)

ISO sadrži plugin AudioIn: slušanje analognog izvora sa zvučne kartice (gramofon preko phono
pretpojačala, kasetofon, tjuner) na bilo kom plejeru, uz pauzu u RAM baferu. Snimanje cele strane,
podela na pesme, MusicBrainz, izvoz u FLAC i premeštanje u biblioteku. Snimci idu u
`AUDIOIN_RIPS_DIR` (`/data/AudioIn-Rips`, Samba deljenje `AudioIn-Rips`). Kartica, ulazi i
rezolucija se biraju u podešavanjima plugina. Uputstvo za integraciju je `INTEGRATION.md` u
repozitorijumu plugina (nas963/lyrion-audioin-plugin). Plugin se instalira iz svog LMS
repozitorijuma kao ostali LMS plugini; u `vendor/audioin` je samo sistemski deo (tmpfiles).
Njegovo osvežavanje (poslednji tag ili HEAD), pa novi ISO:

```bash
bash tools/vendor-audioin.sh /c/AI/Roon/AudioIn-plugin
```

Kartica za snimanje treba da bude odvojena od DAC-a: kartica sa jednim taktom (Omega, Scarlett)
dok je ulaz otvoren ne može da pusti drugu frekvenciju.

## Cast plugin (CastNowPlaying)

ISO sadrži plugin Cast Now Playing: ekran sa pesmom koja svira (omot, naslov, izvođač, album,
napredak) na Chromecast / Google Cast televizorima i boksovima. Ekrani se uključuju (i dobijaju
svoje ime) u podešavanjima plugina, a u Material-u preko stavke „Cast screen: on/off" u meniju
plejera. Plugin se razvija u posebnom repozitorijumu (nas963/lyrion-cast-nowplaying) i instalira
se iz njegovog LMS repozitorijuma kao ostali LMS plugini (`LMS_PLUGINS` + `LMS_EXTRA_REPOS` u
defaults.conf); repozitorijum se upisuje i u LMS, pa nove verzije stižu bez novog ISO-a.

Sistem instaliran iz ISO-a od 14.11.2026 (kopija u `/var/lib/squeezeboxserver/Plugins/CastNowPlaying`)
prelazi na verziju iz repozitorijuma ovako (LMS tu kopiju ne ažurira):

```bash
sudo rm -rf /var/lib/squeezeboxserver/Plugins/CastNowPlaying
sudo audioos-lms-plugins CastNowPlaying
```

## Ostali LMS plugini

ISO sadrži i ove plugine. Material je podrazumevani web skin i odmah prikazuje tehničke
podatke (format, bitovi, frekvencija): u `prefs/plugin/material-skin.prefs` je upisano
serversko „Save as default" sa `techInfo` i `browseTechInfo`.

| Plugin | Odakle |
|---|---|
| Material Skin, Music & Artist Information, Qobuz, TIDAL, YouTube, UPnP/DLNA Bridge, Chromecast Bridge (CastBridge), Radio Paradise, DSDPlayer | zvanični LMS repozitorijum (`LMS_PLUGINS` u defaults.conf) |
| Cast Now Playing, AudioCD, AudioIn, Unified Music, Waveform, Material Routing, VU Meter | repozitorijumi plugina (`LMS_EXTRA_REPOS`, nas963/lyrion-*) |

Plugini iz repozitorijuma se pri pravljenju ISO-a preuzimaju i proveravaju (SHA1) i
instaliraju kao iz LMS plugin managera, pa ih LMS posle sam ažurira (Settings > Plugins).
Programi za druge platforme (Windows, macOS, FreeBSD, ARM...) koje UPnP/Cast bridge i YouTube
nose se pri tome brišu (oko 450 MB); ostaju samo oni za x86_64 Linux.
Prijave za Qobuz i TIDAL i YouTube API ključ (podešavanja YouTube plugina) se unose posle
instalacije; ne nalaze se u ISO-u. Na već
instaliranom sistemu, plugini sa liste koji nedostaju:

```bash
sudo audioos-lms-plugins
```

Automatsko ažuriranje plugina je uključeno (`LMS_PLUGINS_AUTO_UPDATE=on`): LMS novu verziju
preuzme sam i instalira je pri sledećem restartu (npr. noćnom).

Waveform računa talasni oblik pesama iz biblioteke u pozadini (kao Roon); Cast Now Playing i
Material ga prikazuju umesto trake napretka.

VU Meter: VU metar za oba lokalna plejera, za svaki izvor (CD, biblioteka, Qobuz, TIDAL, radio), u
Material-u i na TV-u (Cast Now Playing), kao analogne kazaljke ili trake; izgled se bira posebno za
Material i za TV u podešavanjima plugina. Sa `VU_METER=on` (podrazumevano; `setup` -> Plejer i DAC)
squeezelite dobija `-v` i kopira izlaz u deljenu memoriju, a servis `vumeterd` (niskog prioriteta, port
9095) iz nje računa nivoe. Zvuk se ne dira (bit-perfect test prolazi sa `-v`). Servis usput snima talas
pesama sa strimova koje su odslušane cele, pa ih Waveform sledeći put prikazuje odmah.

Material Routing: adresa u adres baru prati otvorenu stranicu podešavanja u Material-u (Server
settings, stranice pluginova), pa refresh ponovo otvara istu stranicu, a Back vraća na prethodnu
umesto da zatvori dijalog.

Sistem instaliran iz starijeg ISO-a ima AudioCD, AudioIn i Unified Music kao ručne kopije u
`/var/lib/squeezeboxserver/Plugins`, koje LMS ne ažurira. Prelazak na verzije iz repozitorijuma
(ručne kopije se pri tome brišu):

```bash
sudo audioos-lms-plugins AudioCD AudioIn UnifiedMusic Waveform
```

## SR11 UPnP bridge

ISO sadrži izmenjeni UPnP/DLNA bridge za FiiO SR11 (squeeze2upnp + `sr11_bridge.patch`,
`vendor/sr11bridge`). Sa `SR11_BRIDGE=on` (podrazumevano) `audioos-sr11-bridge`:
- zamenjuje program UPnPBridge plugina (`squeeze2upnp-linux-x86_64` i `-static`; original se čuva
  kao `.orig`), **samo ako je plugin verzija na kojoj je bridge izgrađen** (3.4.10),
- u `upnpbridge.xml`, u blok uređaja čiji naziv sadrži „SR11", dodaje SR11 opcije koje nedostaju
  (`sr11_xml.py`: ceo preporučeni blok; od postojećih vrednosti ispravlja se samo `raw` u
  `raw_audio_format`, sa kojim bridge pada, i `pcn` u `codecs`; pravi se rezervna kopija),
- to proverava pri **svakom startu LMS-a**, pa i posle ažuriranja plugina koje vrati original.

Kad izađe nova verzija UPnPBridge plugina, ostaje original, a `setup` / `audioos-sr11-bridge status`
javlja da bridge treba ponovo izgraditi. SR11 se u `upnpbridge.xml` pojavi tek kad ga bridge
pronađe u mreži; opcije se tada dodaju pri sledećem startu LMS-a, ili odmah:
`sudo setup` -> Mreža i deljenje -> SR11 bridge sada (ili `sudo audioos-sr11-bridge`).
`SR11_BRIDGE=off` vraća originalni plugin.

SACD (DSF/DFF) na SR11 ide preko plugina DSDPlayer (u ISO-u), kao DoP. Jednom, u podešavanjima plejera
FiiO SR11 (samo ako DAC podržava DoP): DSDPlayer -> DSD-over-PCM, Audio -> Output level is fixed at 100%.
SR11 tada prikazuje PCM 176.4 (DoP omot), a DAC DSD64. Plejeri koji primaju DSD direktno ne menjaju se.

Osvežavanje posle nove izgradnje bridge-a:

```bash
bash tools/vendor-sr11bridge.sh /c/AI/Roon/sr11-bridge
```

## Dva DAC-a

Pored glavnog DAC-a može da radi i drugi (npr. USB -> S/PDIF konverter). Svaki je poseban
plejer u LMS-u, sa svojim imenom: mogu da sviraju različitu muziku ili sinhronizovano.
Uključuje se u `setup` -> Drugi DAC: `auto` (druga USB zvučna kartica) ili kartica sa liste.
Sa dva DAC-a izaberi kartice po imenu (i za plejer 1), da se plejeri ne zamene ako se
DAC-ovi posle restarta jave drugim redom. Za S/PDIF konverter: DSD `dop` samo ako DAC iza
njega podržava DoP, inače `off`. Oba plejera rade na izolovanom jezgru; baferi, upsampling
i RT prioritet su zajednički. Jačina drugog plejera je posle svakog starta fiksnih 100%;
sa `PLAYER2_VOLUME=keep` ostaje kako je podešena u LMS-u.

```bash
sudo setup --set DAC2_CARD=auto PLAYER2_NAME=Dnevna --apply
```

## Jezik

Meniji i poruke sistema su na engleskom ili srpskom. Jezik se bira na početku instalacije
(Language / Jezik), a kasnije u `setup` -> Language / Jezik (`UI_LANG=en|sr`).

## ISO i instalacija

Pravljenje (WSL2 Debian, ~5 min). ISO ne sadrži nikakve lične podatke ni ključeve: nema
SSH ključa, a Qobuz/TIDAL i druge prijave postoje samo na instaliranom serveru (na `/data`).

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/build/build-iso.sh
```

Javni SSH ključ se po želji može ugraditi (`SSH_KEY_FILE=...pub`), ali ga onda dobija svako
ko instalira sa tog ISO-a; bolje ga je dodati posle instalacije (`setup` -> Korisnik i
pristup -> SSH ključevi).

Rezultat: `out/audioos-<datum>-<verzija>.iso`. Na USB se upisuje sa Rufus-om (DD režim)
ili balenaEtcher-om. U BIOS-u: UEFI boot sa USB-a (instalirani sistem se butuje i u BIOS/legacy režimu).

Instaler (na ekranu, tastatura):
1. profil mašine: `n100-ns` za kućni server, `nuc` za Intel NUC
   ([docs/NUC.md](docs/NUC.md)), `macmini` za Mac mini sa Intel procesorom
   ([docs/MACMINI.md](docs/MACMINI.md)), `vmware` za VMware VM ([docs/VMWARE.md](docs/VMWARE.md))
   ili `generic`,
2. disk za sistem – diskovi veći od 2 TB (muzika) se **ne prikazuju**, USB diskovi i
   diskovi sa podacima su označeni i na kraju liste, a izbor se potvrđuje kucanjem
   imena diska,
3. lozinka za korisnika `audio`. Prazno = podrazumevana lozinka **`audio`**: prijava
   `audio` / `audio` (konzola i SSH, `sudo` traži istu lozinku). Dok se ne promeni (`sudo setup`
   -> Korisnik i pristup -> Promeni lozinku), upozorenje se prikazuje pri prijavi i u `setup`-u.
   Lozinku menjaj kroz `setup`: obična komanda `passwd` ne preživi restart (read-only root).

Raspored diska: EFI 512 MB | root 16 GB | BIOS boot 1 MB | `/data` (ostatak). Disk sa muzikom se ne dira.

Disk sa muzikom: profil ga zadaje (`n100-ns`: UUID na `/mnt/wd16tb`), ili se traži
automatski (`nuc`, `macmini`, `generic`): najveći ext4/xfs/btrfs/exFAT/NTFS disk koji nije
sistemski, na `/music`, i kad se uključi posle boota (`MUSIC_AUTO`, `MUSIC_DEV`).

Izolovano jezgro (`ISOLATE_CPU=auto`): poslednje fizičko jezgro. Sa Hyper-Threading-om se
izoluje i par te niti (`ISOLATE_SMT=core`), a na procesorima sa P i E jezgrima bira se P jezgro.

### Read-only root

Sistem radi u RAM-u preko overlay-a; disk sa sistemom se ne menja, pa nestanak struje
ne može da ga ošteti. Posle restarta je sve kao pri instalaciji, osim trajnih podataka
na `/data`: LMS (baza, podešavanja, plugin-i), `/etc/audioos`, `/home`, plejliste, Samba.

| Potrebno | Kako |
|---|---|
| promena Audio$OS podešavanja | `setup` (meni), ili `nano /etc/audioos/audioos.conf` → `sudo audioos-apply` (trajno) |
| trajna izmena sistema (npr. smb.conf) | `sudo audioos-rw` → izmeni → `exit` → `sudo reboot` |
| ažuriranje | `sudo audioos-update` → `sudo reboot` |
| isključiti read-only | `READONLY_ROOT=off` u audioos.conf → `sudo audioos-apply` → restart |

## Alati na sistemu

| Komanda | Šta radi |
|---|---|
| `setup` | sva podešavanja u meniju (vidi ispod) |
| `audioos-status [--latency]` | stanje sistema, DAC-a, LMS-a; opciono merenje latencije |
| `sudo audioos-apply` | primeni `/etc/audioos/audioos.conf` |
| `sudo audioos-update [system\|lms\|kernel] [--check]` | ažuriranje |
| `audioos-dac-detect` | ponovo detektuj DAC (radi i sam, kad se DAC uključi) |
| `sudo audioos-rw [komanda]` | trajne izmene sistema dok je root read-only |
| `sudo audioos-lms-plugins` | instalira LMS plugine sa liste `LMS_PLUGINS` koji nedostaju (`--list`: stanje) |
| `sudo audioos-sr11-bridge [status]` | SR11 UPnP bridge: primeni `SR11_BRIDGE` (bridge i SR11 opcije) ili prikaži stanje |

Sva podešavanja i njihove podrazumevane vrednosti: `/usr/local/lib/audioos/defaults.conf`.

### setup – podešavanja u meniju

`setup` (preko SSH-a ili na ekranu NUC-a; sam traži sudo) menja sve što je ugrađeno u ISO
ili uneto pri instalaciji – i ono što je u profilu `nuc` ostalo prazno:

| Meni | Podešavanja |
|---|---|
| Plejer i DAC | ime plejera, DAC (lista priključenih kartica), DSD, frekvencije, upsampling, baferi, RT prioritet |
| Drugi DAC (plejer 2) | drugi DAC (isključen, auto ili kartica sa liste), ime plejera, DSD, frekvencije |
| Procesor i latencija | izolovano jezgro (lista jezgara), Hyper-Threading par, governor, C-stanja, IRQ prioritet, zaštite |
| Muzika i diskovi | folder i disk sa muzikom (lista diskova) ili mrežni folder (SMB), HDD spavanje, CD rip-ovi, LMS biblioteka |
| Mreža i deljenje | ime servera, DHCP / statička adresa, Samba uključena, uređivanje smb.conf, SR11 UPnP bridge (uključen, stanje, primeni odmah) |
| Sistem i održavanje | jezik (English / srpski), read-only root, noćni restart, vremenska zona, LMS kanal i verzija |
| Korisnik i pristup | lozinka, SSH ključevi, prijava samo ključem |

Izmene se prikazuju kao `[* nesačuvano]`, a upisuju se tek na **Primeni izmene**: u
`/etc/audioos/audioos.conf` (na `/data`, trajno), pa `audioos-apply`. Sa read-only root-om
se sistemski fajlovi (hostname, mreža, fstab, smb.conf, lozinka) upisuju i u pravi root, pa
važe posle restarta. Kad promena traži restart (kernel parametri, mreža), setup to pita.
Vrednost jednaka podrazumevanoj briše red iz audioos.conf. Promena foldera sa muzikom
nudi da se putanja prepravi i u Samba deljenjima i LMS biblioteci.

Bez menija (skripte):

```bash
sudo setup --list
```
```bash
sudo setup --set DSD_MODE=dop NIGHTLY_REBOOT=off --apply
```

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

Isto za NUC profil: VM sa 2 jezgra / 4 niti (Hyper-Threading), disk sa muzikom automatski:

```bash
wsl -d Debian -u root -- env PROFILE=nuc bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

VMware profil, kao VMware VM (BIOS bez UEFI-ja, SATA disk, e1000 mreža), sa mrežnim folderom:

```bash
wsl -d Debian -u root -- env PROFILE=vmware bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

Izbor izolovanog jezgra za N100, NUC 7/8/12 (P/E jezgra) i druge, bez VM-a:

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/topology-test.sh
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
