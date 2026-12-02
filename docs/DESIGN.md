# Audio$OS - technical design (v0.1, draft)

> This is the original design draft. Some parts were later done differently: CD ripping and
> playback are handled by the AudioCD plugin (cyanrip, AccurateRip, RAM cache) instead of
> whipper, beets and the CDplayer plugin, and the ISO is built with `build/build-iso.sh`
> instead of live-build. The [README](../README.md) describes the current state.

A minimal Linux for a music server: Lyrion Music Server (LMS) + a local USB DAC +
CD ripping, with an RT kernel and audio tuning turned on from the first boot.
Shipped as an ISO that installs itself.

## 1. Goals and non-goals

**Goals**
- The best possible sound on a local USB DAC (bit-perfect, isolated core, RT).
- A system as reliable as an appliance: survives a power failure, recovers by itself, nightly restart.
- Full control: SSH/root, LMS and the other software are updated when the user wants.
- Portable: a new board or a new DAC = a new detection, no change to the recipe.
- The whole system described as code in this repository; the ISO is built with one command.

**Non-goals**
- A desktop environment, a web panel for the system (the LMS web interface stays).
- Roon, AirPlay, Spotify Connect and the like (may come later as optional modules).
- ARM support (RPi endpoints stay on their existing OS).

## 2. Target hardware (first profile)

| Part | Model |
|---|---|
| Board/CPU | ASRock N100DC-ITX, Intel N100 (4 cores, no HT) |
| RAM | 32 GB |
| System disk | 256 GB NVMe |
| Music | 16 TB HDD |
| Local DAC | FiiO R2R / SMSL M8A / Topping E50 (USB, DSD) |
| Network endpoints | RPi + squeezelite; FiiO SR11 through the UPnP/DLNA bridge |
| CD | SATA or USB optical drive (optional) |

## 3. Base

- **Debian 13 (trixie), amd64**, minimal install.
- **Kernel: `linux-image-rt-amd64`** (6.12 LTS, PREEMPT_RT) from the Debian repository. The version
  is held (`apt-mark hold`) and changed only deliberately.
- Firmware: only `firmware-intel-misc`/`intel-microcode` and what the board needs;
  `firmware-linux-free` instead of the whole nonfree package where possible.
- Init: systemd; network: systemd-networkd (DHCP by default, static IP optional);
  time: chrony; access: OpenSSH.

## 4. Software components

| Component | Source | Role |
|---|---|---|
| Lyrion Music Server | official `.deb` from lms-community.org | library, streaming |
| UPnP/DLNA bridge | LMS plugin (installed through LMS) | FiiO SR11 |
| squeezelite | Debian package (DSD + soxr support checked) or built from source | local USB DAC |
| whipper | Debian | secure CD ripping (AccurateRip, MusicBrainz, cover) |
| beets | Debian | later cleanup of metadata and covers |
| cdparanoia | Debian | reading the CD for playback |
| hdparm | Debian | spin-down of the 16 TB disk |
| rt-tests | Debian | latency measurement (`cyclictest`) |

The `audioos-*` tools (bash scripts in this repository) tie all of this together:
`audioos-update`, `audioos-dac-detect`, `audioos-tune`, `audioos-rip`, `audioos-status`.

## 5. Disk layout

**NVMe (system)**

| Partition | Size | FS | Mount | Note |
|---|---|---|---|---|
| EFI | 512 MB | vfat | /boot/efi | |
| root | 16 GB | ext4 | / | **read-only**, overlay in RAM |
| data | the rest | ext4 | /data | LMS settings, database, cache, logs, rip staging |

- The root is mounted read-only; changes at run time go to RAM and are gone after a restart.
  So cutting the power cannot damage the system.
- `audioos-update` switches the root to writable for a while, updates, and makes it read-only again.
- `/var/lib/squeezeboxserver`, `/var/log` (the persistent part) and `/etc/audioos` are
  bind mounts from `/data`.

**HDD (music)**
- Not formatted and not touched during the install. Mounted by UUID on `/music`
  (`noatime`), with spin-down after 20 min of inactivity.
- CD rips go to `/music/CD-Rips/`.

**The installer** refuses to write to a disk larger than 2 TB, or to a disk with existing
partitions, unless the disk's name is typed by hand as confirmation.

## 6. Audio chain (local DAC)

```
file (HDD) -> LMS -> squeezelite (isolated core, SCHED_FIFO) -> ALSA hw: -> USB -> DAC
```

- **Bit-perfect:** straight to `hw:CARD=...`, no dmix/plug layer, no resampling,
  no software volume (LMS "fixed volume 100%"; volume on the DAC/amplifier).
- **DSD:** automatic detection (see 7). Native DSD (`DSD_U32_BE`/`U32_LE`) if the
  kernel offers it for that DAC, otherwise DoP. Target DSD256; at least DSD64.
- **Buffers:** a large stream/output buffer (e.g. `-b 500000:2000000`), the whole file is read
  ahead -> the disk rests while listening.
- **ALSA period/buffer** adjustable in the profile; a conservative default, fine tuning by
  measuring on the real DAC.
- **Upsampling:** off by default; a switch in the configuration
  (e.g. PCM -> 2x/4x through soxr, or PCM -> DSD if it becomes supported).

## 7. Hardware portability: detection + profile

Two layers:
1. **Detection (automatic, at boot and on hotplug)** - the result is in `/run/audioos/hw.env`:
   - number of cores -> which core is isolated (the last one by default);
   - the USB controller the DAC is attached to -> its IRQ;
   - DAC: card name, supported formats and sample rates from `/proc/asound/cardX/stream0`;
   - network interface, optical drive, music disk by label/UUID.
2. **User settings** - `/etc/audioos/audioos.conf` (simple `KEY=value`, persistent on `/data`
   from phase 2), overrides anything from the detection. Examples: `ISOLATE_CPU=3`,
   `DSD_MODE=dop`, `UPSAMPLE=off`, `PMQOS_LATENCY_US=0`, `NIGHTLY_REBOOT=04:00`.
   All options with a description: `/usr/local/lib/audioos/defaults.conf`. Applying: `sudo audioos-apply`.

`audioos-dac-detect` runs from udev when a DAC is plugged in, generates the arguments
for squeezelite and restarts it. A new DAC = just plug it in.

## 8. Settings for sound (profile "quality", default)

**Kernel parameters** (generated from the profile):
`threadirqs isolcpus=domain,managed_irq,<N> nohz_full=<N> rcu_nocbs=<N>
irqaffinity=<other cores> usbcore.autosuspend=-1 nowatchdog nmi_watchdog=0
intel_idle.max_cstate=<CSTATE_LIMIT> audit=0 quiet`

**At boot (`audioos-tune`)**:
- CPU governor `performance`; turbo stays on (adjustable).
- The IRQ of the DAC's USB controller and squeezelite -> the isolated core; the RT priority of the
  USB controller's IRQ thread above the others.
- squeezelite `SCHED_FIFO` (priority below the USB IRQ thread), `mlockall`.
- LMS and the rest -> the remaining cores, normal priority; whipper/scanning with `nice`/`ionice`.
- Turned off: onboard HDA sound, WiFi, Bluetooth, unneeded modules (blacklist).
- `vm.swappiness=1`, no swap; journald in RAM with a limited size.
- No cron/timer jobs during playback except the nightly restart.

**CPU security mitigations** (`mitigations=`): on by default; the option
`MITIGATIONS=off` for a LAN-only server, with a clear note.

**Measurable**: `audioos-status --latency` runs `cyclictest` on the isolated core;
the target is a max latency below ~50 us under load (scanning + rip).

## 9. CD: ripping and playback

- **Insert a disc -> automatic rip**: udev -> `audioos-rip@.service` -> whipper
  (AccurateRip check, MusicBrainz metadata, embedded cover + `cover.jpg`) ->
  FLAC in `/music/CD-Rips/Artist/Album (year)/` -> eject ->
  LMS rescan through the CLI (port 9090).
- The rip runs on the non-isolated cores at low priority; it can run while
  music plays, but the option `RIP_WHEN_PLAYING=defer` (waits for a pause) is the default.
- **Unknown disc**: rip to `/music/CD-Rips/_Unknown/<disc-id>/`, cleaned up
  later with `beet import`.
- **Status**: `audioos-status` shows the rip progress; log in `/data/log/rip/`.
- **Direct CD playback**: the LMS CDplayer plugin. *Must be checked* on
  the current LMS before it becomes part of the default install.

## 10. Reliability

- Read-only root (see 5).
- systemd `Restart=always` for LMS and squeezelite; hardware watchdog
  (`RuntimeWatchdogSec`) for a frozen system.
- Nightly restart at `NIGHTLY_REBOOT` (default 04:00), skipped if any
  player in LMS is playing; tries again in 30 min.
- `audioos-update` makes a snapshot of the `/data` configuration before updating.

## 11. Access and security

- User `audio` (sudo), root login over SSH off.
- The installer asks for an SSH public key or sets an initial password that must be
  changed at the first login.
- Open ports: 22 (SSH), 9000 (LMS web), 9090 (LMS CLI), 3483 (SlimProto),
  UPnP/SSDP for the bridge.

## 12. Build and testing

- Build: `live-build` in WSL2 Debian 13 -> `make iso` -> `out/audioos-<version>.iso`.
- The ISO boots a live system + `audioos-install` (automatic install onto the NVMe).
- Test in QEMU/OVMF (UEFI): boot, install, services, LMS reachable, rip simulation.
- RT latency and sound **cannot** be verified in a VM -> only on the N100.

## 13. Phases

| Phase | Delivery | Done when |
|---|---|---|
| 1 | Recipe + scripts, install on an existing machine or VM | LMS runs, squeezelite plays in the VM (null output) |
| 2 | ISO + installer | A clean install in QEMU without manual steps |
| 3 | Tuning + DAC detection | On the N100: bit-perfect, DSD256 to the local DAC, cyclictest on target |
| 4 | CD module | An inserted disc ends up as a tagged FLAC in LMS |
| 5 | Polish | Update procedure, documentation, a second hardware profile |

## 14. Decisions (formerly open questions)

1. The 16 TB disk is **ext4** - mounted as it is.
2. LMS settings and plugins are **migrated** from the existing server (a tool in phase 5).
3. CD drive: both SATA and USB are supported; **USB is the priority** for testing.
4. `MITIGATIONS=on` by default.
5. Name: **Audio$OS** (shown in: motd, status, player name in LMS). The technical name
   (hostname, files, ISO) is `audioos`, because `$` is not allowed in a hostname and
   has a special meaning in the shell.
