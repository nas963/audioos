# Audio$OS u VMware virtuelnoj mašini

Profil `vmware` služi za probu Audio$OS-a i `setup`-a u VMware Workstation/Player-u.
LMS radi kao pravi server: muzika sa mrežnog foldera, Tidal i Qobuz, i strimovanje
na mrežne plejere. Lokalni USB DAC, RT latencija i izolacija jezgra u VM-u nisu merodavni.

## Nova virtuelna mašina

| Podešavanje | Vrednost |
|---|---|
| Guest OS | Linux → Debian 12.x 64-bit |
| Procesor | 2–4 jezgra |
| Memorija | 2–4 GB |
| Disk | 24 GB – 2 TB (npr. 32 GB), bilo koji tip (SCSI, SATA, NVMe) |
| Mreža | **Bridged**, da bi LMS i Samba bili vidljivi u kućnoj mreži |
| CD/DVD | Audio$OS ISO |
| Firmware | BIOS (podrazumevano) ili UEFI. Sa UEFI-jem **Secure Boot mora biti isključen** (VM Settings → Options → Advanced). |

Instalacija: profil `vmware`, disk, lozinka. Posle instalacije izvadi ISO iz VM-a i
restartuj. IP adresu prikazuje VMware (Summary, open-vm-tools).

## Šta profil radi

| | |
|---|---|
| Ime servera | `audioos-vm`, da se ne sudara sa pravim serverom `audioos` |
| Mreža | DHCP |
| Muzika | mrežni folder (SMB) ili drugi virtuelni disk, na `/music`. LMS radi i bez muzike. |
| VMware | open-vm-tools: gašenje i restart iz VMware-a, IP adresa u VMware-u. Na pravom hardveru se ne pokreće. |
| Samba | Deljenja `Muzika` (`/music`) i `CD-Rips` |

## Muzika sa mreže

```bash
sudo setup
```

Muzika i diskovi → Disk sa muzikom → **mrežni folder**, pa:
- adresa, npr. `//192.168.1.201/Muzika` (Windows, NAS ili Samba na pravom serveru),
- korisnik i lozinka na tom serveru, ili prazno za guest pristup,
- da li se montira i za pisanje (podrazumevano ne).

Primeni izmene. Folder se montira na `/music` (samo za čitanje, osim ako je izabrano
pisanje) i LMS ponovo pregleda biblioteku. Sa pisanjem (`MUSIC_SHARE_WRITE=yes`) CD i
AudioIn plugin mogu da premeste album u biblioteku; server mora da dozvoli pisanje tom
korisniku ili guest-u. Lozinka se čuva u `/etc/audioos/music-share.cred`, koji čita samo root.
Montira se pri svakom bootu; ako server tada nije dostupan, sistem čeka do 60 s.

Bez menija:

```bash
sudo setup --set MUSIC_SHARE=//192.168.1.201/Muzika --apply
```

Pisanje u mrežni folder (uključi / isključi):

```bash
sudo setup --set MUSIC_SHARE_WRITE=yes --apply
```

## Drugi virtuelni disk

Novi virtuelni disk (npr. 100 GB) se formatira jednom, a zatim se sam montira na `/music`:

```bash
lsblk
```
```bash
sudo mkfs.ext4 -L muzika /dev/sdb
```
```bash
sudo setup --set MUSIC_SHARE= --apply
```

## Ako sistem posle instalacije ne butuje

- ISO je ostao u VM-u, pa se instaler pokreće ponovo: izvadi ga (VM Settings → CD/DVD → odčekiraj *Connected*).
- „Secure Boot violation“ / ništa se ne pojavljuje sa UEFI-jem: isključi Secure Boot.
- Instalacija sa ISO-a starijeg od 14.11.2026 butuje samo u UEFI režimu: u VM Settings →
  Options → Advanced izaberi UEFI, ili instaliraj ponovo sa novim ISO-om.
