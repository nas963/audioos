# Audio$OS on a Mac mini (Intel)

The `macmini` profile is general: it works on every Mac mini with an Intel processor, without changes.

| Model | Identifier | Processor (i5) | Note |
|---|---|---|---|
| Mid 2011 | Macmini5,1 / 5,2 | i5-2415M / i5-2520M, 2 cores / 4 threads | USB 2.0; 5,2 has an AMD Radeon (turned off) |
| Late 2012 | Macmini6,1 / 6,2 | i5-3210M, 2 cores / 4 threads | USB 3.0 |
| Late 2014 | Macmini7,1 | i5-4260U / 4278U / 4308U, 2 cores / 4 threads | USB 3.0 |
| 2018 | Macmini8,1 | i5-8500B, 6 cores | T2 chip: see [Mac mini 2018](#mac-mini-2018-t2) |

A Mac mini with an Apple Silicon processor (M1 and newer) **is not supported**, because Audio$OS is
x86_64 only. Older models (2010 and earlier, Core 2 Duo) have not been tried.

## What the profile does

| | |
|---|---|
| Network | DHCP. Broadcom gigabit Ethernet (tg3) works without extra firmware. Wi-Fi is off; the server uses a cable. |
| Music disk | Chosen automatically: the largest disk with ext4, xfs, btrfs, exFAT or NTFS that is not the system disk (USB). Mounted on `/music` at every boot, and also when it is plugged in later. The same as on the [NUC](NUC.md#music-disk). |
| Sound | USB DAC only. Onboard sound (and the optical output on the 3.5 mm jack) and HDMI sound are off. |
| Isolated core | A whole physical core just for playback. On an i5 with 2 cores / 4 threads: CPU 1 + 3 for sound, 0 + 2 for the rest of the system. |
| Power on after a power failure | On (2011-2014). See [below](#power-on-after-a-power-failure). |
| Fan | Controlled by the Mac's SMC by itself, as under macOS. No extra program needed. |
| Remote | Apple Remote through the built-in IR receiver (2011-2014), off by default. See [below](#remote-apple-remote). |
| Turned off | Wi-Fi, Bluetooth, SD card reader, FireWire, Intel ME interface, AMD graphics (Mid 2011 with Radeon HD 6630M) |
| Samba | Shares `Muzika` (`/music`) and `CD-Rips` (`/data/CD-Rips`), without a password |
| LMS | The library is `/music` |

USB ports: the Mac mini has 4. Two are for an ASUS USB CD drive, and two for the DAC and a
USB -> S/PDIF converter (`setup` -> DAC 2).

On the Mid 2011 (USB 2.0 only) the ports are split between two USB controllers. The DAC is best
put on a controller that has neither the CD drives nor the USB music disk. When ripping or
scanning the library, those use up the controller's bandwidth, so the sound can stall.
`audioos-status`, in its DAC part, shows which USB disks and CD drives share the controller with
the DAC, and warns if there is another controller they can be moved to. Which port is on which
controller can also be seen with `lsusb -t` (the "Bus" number).

On the Late 2012, Linux puts all 4 external ports on the USB 3.0 controller (`00:14.0`), so the
DACs and the CD drive share one controller and one interrupt (on the isolated core). Single ports
can be moved back to a separate USB 2.0 controller (`00:1d.0`, which also has the internal
Bluetooth and IR), whose interrupts are handled on the other cores: `setup` -> CPU and latency ->
**USB 2.0 ports (CD)** (`MACMINI_USB2_PORTS`), e.g. `4` for the CD drive. The CD drive is a USB
2.0 device, so it loses nothing. Port number: device `3-N` in `/sys/bus/usb/devices` (or
`lsusb -t`) is on port N. Tested: CD drive on port 4, both DACs on ports 1 and 2; ripping works.

## Installation

1. Make a USB stick from the ISO (Rufus in "DD" mode, or `dd`).
2. Connect a monitor (HDMI) and a USB keyboard. On a PC keyboard the Option key is **Alt**.
3. Power on the Mac mini and hold **Option (Alt)** until the disk menu appears. Choose
   the yellow **"EFI Boot"** (USB).
4. Installer: profile **macmini**, then the system disk (the internal SSD/HDD). **The install
   erases the whole disk, macOS on it too.** USB disks are at the end of the list, and a disk
   with data is marked `[HAS DATA]`.
5. After the restart, find the server's address (name `audioos`) in your router:
   `ssh audio@<address>`, LMS at `http://<address>:9000`.
6. `audioos-status` shows the DAC, the isolated core and the music disk.

After the install the Mac boots Audio$OS by itself (the installer also writes a fallback
`\EFI\BOOT\BOOTX64.EFI`, which the Mac firmware finds without an NVRAM entry). If a grey screen
or a folder with a question mark shows for a few seconds first, the Mac is looking for macOS:
hold Option, then **Control + click** (or Control + Enter) on "EFI Boot" on the internal disk -
that makes it the default.

After that the server runs without a monitor and keyboard.

## Power on after a power failure

Under macOS this is the option "Start up automatically after a power failure". macOS writes it
to the Intel chipset at every power on, so the `audioos-macmini-autopower` service does the same
(only on Macmini5,x / 6,x / 7,1).

It is turned on and off in `setup` -> System and maintenance -> **Power on after a power
failure** (`MACMINI_AUTOPOWER=yes|no`). That item exists only with the `macmini` profile.

Test: after boot, pull the power cable, wait 10 seconds and plug it back in. The Mac mini should
power on by itself. If it does not, report the model (`cat /sys/class/dmi/id/product_name`) and
the output of `journalctl -u audioos-macmini-autopower`.

## Remote (Apple Remote)

The Mac mini 2011-2014 has a built-in IR receiver (the Mac mini 2018 does not). A local player
can be controlled with:

- the **white Apple Remote** (A1156) or the **aluminum** one (A1294);
- a **phone with an IR blaster** (e.g. Xiaomi, the Mi Remote app or a similar one): in the app
  choose the device **Apple TV** (the old one, with an IR remote) or **Apple Remote**. Those
  profiles send the same IR codes as the Apple Remote.

The Siri Remote and newer Apple TV remotes work over Bluetooth and cannot be used.

Tested on a Mac mini Late 2012 (Macmini6,1): the aluminum Apple Remote A1294 (all keys) and a
phone with an IR blaster, Apple TV profile.

It is turned on in `setup` -> System and maintenance -> **Apple Remote (IR)** (`MACMINI_IR`):

| Value | |
|---|---|
| `off` | The receiver is off (the USB device is deregistered: no driver, no interrupts). Default. |
| player MAC, e.g. `02:7d:f7:86:ee:bb` | Always this LMS player. The menu lists the players LMS knows by name, local ones marked "local player 1/2", and shows which have fixed volume. A player on the network works too, because the keys are sent to LMS, not to the DAC. If the player is switched off, the keys are ignored (logged) until it is back. |
| `auto`, `1`, `2` | Older values, still accepted: the local player that is playing (otherwise player 1), or always local player 1 / 2. A fixed player is better when several rooms play at once. |

| Key | Action |
|---|---|
| Play/Pause (and the center key) | Play / pause |
| Next / Previous | Next / previous track |
| Menu | Stop |
| + / - | Volume, only if the player's volume is not fixed at 100%. Player 1 is always bit-perfect (fixed 100%), so these keys do nothing on it; player 2 with `PLAYER2_VOLUME=keep` takes them. |

Linux does not know about pairing a remote in macOS: the Mac mini takes every Apple Remote (and
phone) in the room. If there is also an old Apple TV or another Mac in the same room, it will
react to the same remote.

The keys are read by the `audioos-macmini-ir` service (the `hid-appleir` driver in the kernel).
What was received and sent to LMS can be seen with `sudo journalctl -u audioos-macmini-ir -f`.
A key Audio$OS does not use is logged as "key code N not used". If the phone logs nothing, try
another Apple profile in the app and keep the phone pointed at the front of the Mac mini (the
receiver is next to the light).

## Mac mini 2018 (T2)

Not tried. With its factory settings the T2 chip allows neither booting from USB nor a system
without an Apple signature. Before installing, in macOS Recovery (Command + R at power on) ->
Utilities -> **Startup Security Utility**:

- Secure Boot: **No Security**
- External Boot: **Allow booting from external media**

The Linux kernel supports the internal SSD behind the T2 chip. The power-on-after-power-failure
service does not set anything on this model.

## If something does not work

- **No "EFI Boot" in the Option menu:** the USB stick was not written in DD mode, or (2018)
  External Boot is not allowed.
- **Black screen after boot:** the server is probably running; connect over SSH. A screen is
  needed only for the install.
- **No network:** log in on the Mac mini's screen (`audio`) and check `ip addr`.
