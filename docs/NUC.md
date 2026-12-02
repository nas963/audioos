# Audio$OS on an Intel NUC (7th generation and newer)

The `nuc` profile is general: it works on any Intel NUC from the 7th generation on, without changes.
ASUS NUC 14/15 are supported too.

## What the profile does

| | |
|---|---|
| Network | DHCP. Intel I219-V (NUC 7-10) and I225-V/I226-V (NUC 11+) work without extra firmware. Wi-Fi is off; the server uses a cable. |
| Music disk | Chosen automatically: the largest disk with ext4, xfs, btrfs, exFAT or NTFS that is not the system disk (USB or 2.5" SATA). Mounted on `/music` at every boot, and also when it is plugged in later. |
| Sound | USB DAC only; onboard sound and HDMI sound are off. |
| Isolated core | A whole physical core just for playback. On NUCs with Hyper-Threading the other thread of that core is isolated too. On 12th generation and newer (P and E cores) the last P core is chosen. |
| Turned off | Wi-Fi, Bluetooth, SD card reader, IR receiver, Intel ME interface |
| Samba | Shares `Muzika` (`/music`) and `CD-Rips` (`/data/CD-Rips`), without a password |
| LMS | The library is `/music` |

Isolation examples:

| NUC | Processor | Audio core | For the rest of the system |
|---|---|---|---|
| NUC7i5BNH | 2 cores / 4 threads | CPU 1 + 3 | 0, 2 |
| NUC8i5BEH | 4 cores / 8 threads | CPU 3 + 7 | the other 6 |
| NUC12WSHi5 | 4 P (8 threads) + 8 E | CPU 6 + 7 (P) | the other 14 |

## Music disk

- **ext4 is recommended.**
- exFAT and NTFS (a disk that was used on Windows) work too. They are mounted so that everyone
  can write, like a Samba guest.
- An NTFS that Windows did not close cleanly (fast shutdown, "Fast Startup") is mounted
  read-only. Run `chkdsk /f` in Windows.
- If there are several disks, the largest one is chosen. A specific disk: `setup` -> Music and
  disks -> Music disk (list of connected disks). Or by hand in `/etc/audioos/audioos.conf`:
  ```
  MUSIC_DEV=LABEL=music
  ```
- `audioos-status` shows whether the disk was found (the Music section).

## BIOS settings (F2 at power on)

The names differ a little between generations. This applies to Visual BIOS (NUC 7-13) and the ASUS BIOS (NUC 14+).

| Setting | Value | Why |
|---|---|---|
| Secure Boot | **off** | Audio$OS uses an RT kernel and GRUB without a Microsoft signature |
| Boot mode | UEFI (Legacy/CSM off) | the installer and the system are UEFI |
| Boot -> Boot Priority | USB first only for the install; after that "audioos" or the disk | |
| Power -> After Power Failure | **Power On** or Last State | the server powers on by itself after a power failure |
| Devices -> Onboard Devices | turn off Audio, WLAN, Bluetooth, Card Reader, Consumer IR (optional) | they are turned off in Linux too; this way the hardware does not even draw power |
| Cooling -> Fan Control | Quiet / Balanced | the performance governor runs a little warmer |
| Performance -> Turbo | on | |

If the NUC does not find "audioos" in the boot menu after the install, the installer also wrote
a fallback `\EFI\BOOT\BOOTX64.EFI`. Choose the disk in the boot menu (F10).

## Installation

1. Make a USB stick from the ISO (Rufus in "DD" mode, or `dd`) and boot the NUC from it (F10).
2. Installer: profile **nuc**, then the system disk. Disks over 2 TB are not offered, USB
   disks are at the end of the list, and a disk with data is marked `[HAS DATA]`.
   **Check that the music disk is not the one chosen.**
3. After the restart, find the server's address (name `audioos`) in your router:
   `ssh audio@<address>`, LMS at `http://<address>:9000`.
4. `audioos-status` shows the DAC, the isolated core and the music disk.
5. `setup` for everything the profile leaves automatic or empty: server name, static
   address, a specific music disk, DAC, isolated core, password, SSH keys...
