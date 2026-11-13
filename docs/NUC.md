# Audio$OS na Intel NUC-u (7. generacija i noviji)

Profil `nuc` je opšti: radi na bilo kom Intel NUC-u od 7. generacije naviše, bez izmena.
Podržani su i ASUS NUC 14/15.

## Šta profil radi

| | |
|---|---|
| Mreža | DHCP. Intel I219-V (NUC 7–10) i I225-V/I226-V (NUC 11+) rade bez dodatnog firmware-a. Wi-Fi je isključen; server radi preko kabla. |
| Disk sa muzikom | Bira se automatski: najveći disk sa ext4, xfs, btrfs, exFAT ili NTFS koji nije sistemski (USB ili 2.5" SATA). Montira se na `/music` pri svakom bootu, kao i kad se uključi kasnije. |
| Zvuk | Samo USB DAC; zvuk na ploči i HDMI zvuk su isključeni. |
| Izolovano jezgro | Celo fizičko jezgro samo za reprodukciju. Na NUC-ovima sa Hyper-Threading-om izoluje se i druga nit tog jezgra. Na 12. generaciji i novijim (P i E jezgra) bira se poslednje P jezgro. |
| Isključeno | Wi-Fi, Bluetooth, čitač SD kartica, IR prijemnik, Intel ME interfejs |
| Samba | Deljenja `Muzika` (`/music`) i `CD-Rips` (`/data/CD-Rips`), bez lozinke |
| LMS | Biblioteka je `/music` |

Primeri izolacije:

| NUC | Procesor | Audio jezgro | Za ostatak sistema |
|---|---|---|---|
| NUC7i5BNH | 2 jezgra / 4 niti | CPU 1 + 3 | 0, 2 |
| NUC8i5BEH | 4 jezgra / 8 niti | CPU 3 + 7 | ostalih 6 |
| NUC12WSHi5 | 4 P (8 niti) + 8 E | CPU 6 + 7 (P) | ostalih 14 |

## Disk sa muzikom

- **ext4 je preporuka.**
- exFAT i NTFS (disk koji je bio na Windows-u) takođe rade. Montiraju se tako da svi
  mogu da pišu, kao Samba guest.
- NTFS koji Windows nije uredno zatvorio (brzo gašenje, „Fast Startup") montira se
  samo za čitanje. U Windows-u pokreni `chkdsk /f`.
- Ako ima više diskova, bira se najveći. Tačno određen disk: `setup` → Muzika i diskovi →
  Disk sa muzikom (lista priključenih diskova). Ili ručno u `/etc/audioos/audioos.conf`:
  ```
  MUSIC_DEV=LABEL=muzika
  ```
- Da li je disk pronađen proverava `audioos-status` (sekcija Muzika).

## Podešavanja BIOS-a (F2 pri paljenju)

Nazivi se malo razlikuju između generacija. Ovo važi za Visual BIOS (NUC 7–13) i ASUS BIOS (NUC 14+).

| Podešavanje | Vrednost | Zašto |
|---|---|---|
| Secure Boot | **isključen** | Audio$OS koristi RT kernel i GRUB bez Microsoft potpisa |
| Boot mode | UEFI (Legacy/CSM isključen) | instaler i sistem su UEFI |
| Boot → Boot Priority | USB prvi samo za instalaciju; posle toga „audioos" ili disk | |
| Power → After Power Failure | **Power On** ili Last State | server se sam upali posle nestanka struje |
| Devices → Onboard Devices | isključi Audio, WLAN, Bluetooth, Card Reader, Consumer IR (opciono) | isto se isključuje i u Linux-u; ovako hardver i ne troši struju |
| Cooling → Fan Control | Quiet / Balanced | performance governor malo više greje |
| Performance → Turbo | uključen | |

Ako NUC posle instalacije ne nađe „audioos" u boot meniju, instaler je upisao i
rezervni `\EFI\BOOT\BOOTX64.EFI`. Izaberi disk u boot meniju (F10).

## Instalacija

1. Napravi USB iz ISO-a (Rufus u „DD" režimu ili `dd`) i butuj NUC sa njega (F10).
2. Instaler: profil **nuc**, pa disk za sistem. Diskovi preko 2 TB se ne nude, USB
   diskovi su na kraju liste, a disk sa podacima je označen sa `[IMA PODATKE]`.
   **Proveri da nije izabran disk sa muzikom.**
3. Posle restarta potraži adresu servera (ime `audioos`) u ruteru:
   `ssh audio@<adresa>`, LMS na `http://<adresa>:9000`.
4. `audioos-status` pokazuje DAC, izolovano jezgro i disk sa muzikom.
5. `setup` za sve što profil ostavlja automatsko ili prazno: ime servera, statička
   adresa, tačno određen disk sa muzikom, DAC, izolovano jezgro, lozinka, SSH ključevi...
