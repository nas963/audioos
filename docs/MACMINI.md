# Audio$OS na Mac mini-ju (Intel)

Profil `macmini` je opšti: radi na svakom Mac mini-ju sa Intel procesorom, bez izmena.

| Model | Identifikator | Procesor (i5) | Napomena |
|---|---|---|---|
| Mid 2011 | Macmini5,1 / 5,2 | i5-2415M / i5-2520M, 2 jezgra / 4 niti | USB 2.0; 5,2 ima AMD Radeon (isključen) |
| Late 2012 | Macmini6,1 / 6,2 | i5-3210M, 2 jezgra / 4 niti | USB 3.0 |
| Late 2014 | Macmini7,1 | i5-4260U / 4278U / 4308U, 2 jezgra / 4 niti | USB 3.0 |
| 2018 | Macmini8,1 | i5-8500B, 6 jezgara | T2 čip: vidi [Mac mini 2018](#mac-mini-2018-t2) |

Mac mini sa Apple Silicon procesorom (M1 i noviji) **nije podržan**, jer je Audio$OS samo
za x86_64. Stariji modeli (2010 i ranije, Core 2 Duo) nisu probani.

## Šta profil radi

| | |
|---|---|
| Mreža | DHCP. Broadcom gigabitni Ethernet (tg3) radi bez dodatnog firmware-a. Wi-Fi je isključen; server radi preko kabla. |
| Disk sa muzikom | Bira se automatski: najveći disk sa ext4, xfs, btrfs, exFAT ili NTFS koji nije sistemski (USB). Montira se na `/music` pri svakom bootu, kao i kad se uključi kasnije. Isto kao [NUC](NUC.md#disk-sa-muzikom). |
| Zvuk | Samo USB DAC. Zvuk na ploči (i optički izlaz na 3.5 mm priključku) i HDMI zvuk su isključeni. |
| Izolovano jezgro | Celo fizičko jezgro samo za reprodukciju. Na i5 sa 2 jezgra / 4 niti: CPU 1 + 3 za zvuk, 0 + 2 za ostatak sistema. |
| Paljenje posle nestanka struje | Uključeno (2011–2014). Vidi [ispod](#paljenje-posle-nestanka-struje). |
| Ventilator | Upravlja SMC Mac-a sam, kao i pod macOS-om. Nije potreban dodatni program. |
| Daljinski | Apple Remote preko ugrađenog IR prijemnika (2011–2014), podrazumevano isključen. Vidi [ispod](#daljinski-apple-remote). |
| Isključeno | Wi-Fi, Bluetooth, čitač SD kartica, FireWire, Intel ME interfejs, AMD grafika (Mid 2011 sa Radeon HD 6630M) |
| Samba | Deljenja `Muzika` (`/music`) i `CD-Rips` (`/data/CD-Rips`), bez lozinke |
| LMS | Biblioteka je `/music` |

USB portovi: Mac mini ima 4. Dva su za ASUS USB CD, a dva za DAC i USB→S/PDIF konverter
(`setup` → DAC 2).

Na Mid 2011 (samo USB 2.0) portovi su podeljeni na dva USB kontrolera. DAC je najbolje
staviti na kontroler na kome nisu CD čitači ni USB disk sa muzikom. Kad se ripuje ili
skenira biblioteka, oni troše propusni opseg kontrolera, pa zvuk može da zastane.
`audioos-status` u delu DAC pokazuje koji USB diskovi i CD čitači dele kontroler sa DAC-om
i upozorava ako postoji drugi kontroler na koji se mogu premestiti. Koji port je na kom
kontroleru vidi se i sa `lsusb -t` (broj „Bus").

Na Late 2012 Linux sva 4 spoljna porta stavlja na USB 3.0 kontroler (`00:14.0`), pa su DAC-ovi
i CD na istom kontroleru i istom prekidu (na izolovanom jezgru). Pojedini portovi se mogu
vratiti na poseban USB 2.0 kontroler (`00:1d.0`, gde su i unutrašnji Bluetooth i IR), čiji se
prekidi obrađuju na ostalim jezgrima: `setup` → Procesor i latencija → **USB 2.0 portovi (CD)**
(`MACMINI_USB2_PORTS`), npr. `4` za CD. CD je USB 2.0 uređaj, pa ništa ne gubi. Broj porta:
uređaj `3-N` u `/sys/bus/usb/devices` (ili `lsusb -t`) je na portu N. Provereno: CD na portu
4, oba DAC-a na portovima 1 i 2; ripovanje radi.

## Instalacija

1. Napravi USB iz ISO-a (Rufus u „DD" režimu ili `dd`).
2. Priključi monitor (HDMI) i USB tastaturu. Na PC tastaturi je Option taster **Alt**.
3. Upali Mac mini i drži **Option (Alt)** dok se ne pojavi meni sa diskovima. Izaberi
   žuti **„EFI Boot"** (USB).
4. Instaler: profil **macmini**, pa disk za sistem (unutrašnji SSD/HDD). **Instalacija
   briše ceo disk, i macOS na njemu.** USB diskovi su na kraju liste, a disk sa podacima
   je označen sa `[IMA PODATKE]`.
5. Posle restarta potraži adresu servera (ime `audioos`) u ruteru:
   `ssh audio@<adresa>`, LMS na `http://<adresa>:9000`.
6. `audioos-status` pokazuje DAC, izolovano jezgro i disk sa muzikom.

Mac posle instalacije butuje Audio$OS sam (instaler upisuje i rezervni
`\EFI\BOOT\BOOTX64.EFI`, koji Mac firmware nalazi bez NVRAM unosa). Ako se pre toga
nekoliko sekundi vidi siv ekran ili upitnik u folderu, Mac traži macOS: drži Option, pa
**Control + klik** (ili Control + Enter) na „EFI Boot" na unutrašnjem disku – to ga čini
podrazumevanim.

Server posle radi bez monitora i tastature.

## Paljenje posle nestanka struje

Pod macOS-om je to opcija „Start up automatically after a power failure". macOS je upisuje
u Intel čipset pri svakom paljenju, pa to isto radi i servis `audioos-macmini-autopower`
(samo na Macmini5,x / 6,x / 7,1).

Uključuje se i isključuje u `setup` → Sistem i održavanje → **Paljenje posle nestanka
struje** (`MACMINI_AUTOPOWER=yes|no`). Ta stavka postoji samo na profilu `macmini`.

Proba: posle boota izvuci kabl za struju, sačekaj 10 sekundi i vrati ga. Mac mini treba sam
da se upali. Ako se ne upali, javi model (`cat /sys/class/dmi/id/product_name`) i izlaz
`journalctl -u audioos-macmini-autopower`.

## Daljinski (Apple Remote)

Mac mini 2011–2014 ima ugrađen IR prijemnik (Mac mini 2018 ga nema). Njime lokalnim plejerom
upravlja:

- **Apple Remote, beli** (A1156) ili **aluminijumski** (A1294);
- **telefon sa IR odašiljačem** (npr. Xiaomi, aplikacija Mi Remote ili slična): u aplikaciji
  izaberi uređaj **Apple TV** (stari, sa IR daljinskim) ili **Apple Remote**. Ti profili šalju
  iste IR kodove kao Apple Remote.

Siri Remote i noviji Apple TV daljinski rade preko Bluetooth-a i ne mogu se koristiti.

Provereno na Mac mini Late 2012 (Macmini6,1): aluminijumski Apple Remote A1294 (svi tasteri) i
telefon sa IR odašiljačem, profil Apple TV.

Uključuje se u `setup` → Sistem i održavanje → **Apple Remote (IR)** (`MACMINI_IR`):

| Vrednost | |
|---|---|
| `off` | Prijemnik je isključen (USB uređaj se odjavljuje: nema drajvera ni prekida). Podrazumevano. |
| `auto` | Plejer koji svira, inače plejer 1 |
| `1` / `2` | Uvek plejer 1 ili plejer 2 (drugi DAC) |

| Taster | Radnja |
|---|---|
| Play/Pause (i srednji taster) | Pusti / pauziraj |
| ▶▶ / ◀◀ | Sledeća / prethodna pesma |
| Menu | Stop |
| + / − | Jačina, samo ako jačina plejera nije fiksna 100%. Plejer 1 je uvek bit-perfect (fiksno 100%), pa na njemu ovi tasteri ne rade ništa; plejer 2 sa `PLAYER2_VOLUME=keep` ih prima. |

Linux ne zna za uparivanje daljinskog iz macOS-a: Mac mini prima svaki Apple Remote (i telefon)
u sobi. Ako u istoj sobi postoji i stari Apple TV ili drugi Mac, i on će reagovati na isti
daljinski.

Tastere čita servis `audioos-macmini-ir` (drajver `hid-appleir` u kernelu). Šta je primljeno
i poslato LMS-u vidi se sa `sudo journalctl -u audioos-macmini-ir -f`. Taster koji Audio$OS ne koristi
upisuje se kao „taster sa kodom N se ne koristi". Ako telefon ništa ne upisuje, probaj drugi
Apple profil u aplikaciji i drži telefon usmeren ka prednjoj strani Mac mini-ja (prijemnik je
pored lampice).

## Mac mini 2018 (T2)

Nije proban. T2 čip po fabričkim podešavanjima ne dozvoljava boot sa USB-a ni sistem bez
Apple potpisa. Pre instalacije, u macOS Recovery (Command + R pri paljenju) →
Utilities → **Startup Security Utility**:

- Secure Boot: **No Security**
- External Boot: **Allow booting from external media**

Linux kernel podržava unutrašnji SSD iza T2 čipa. Paljenje posle nestanka struje servis
ne podešava na ovom modelu.

## Ako nešto ne radi

- **Nema „EFI Boot" u Option meniju:** USB nije upisan u DD režimu, ili (2018) External
  Boot nije dozvoljen.
- **Crn ekran posle boota:** server verovatno radi; pristupi preko SSH-a. Ekran je potreban
  samo za instalaciju.
- **Nema mreže:** na ekranu Mac mini-ja se prijavi (`audio`) i proveri `ip addr`.
