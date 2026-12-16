# Audio$OS

A minimal Linux for a music server: **Lyrion Music Server** + a local **USB DAC**
(bit-perfect, DSD native/DoP) + CD ripping, on **Debian 13 with a PREEMPT_RT kernel**.
Tuned for playback from the first boot, and the hardware is detected on its own.

Design: [docs/DESIGN.md](docs/DESIGN.md)

Audio$OS is built and tested on the hardware it has profiles for (see below). It is shared as is:
there is no ready-made ISO download yet, and other hardware may need its own profile.

## Status

| Phase | State |
|---|---|
| 1. Recipe + scripts, VM test | done - all VM tests pass (see below) |
| 2. ISO + installer, read-only root | done - install from the ISO tested in a VM (UEFI) |
| 3. Tuning on the N100 + DACs | in use on real hardware |
| 4. CD ripping | done (AudioCD plugin) |
| 5. Polish, LMS migration | ongoing |

## Layout

```
config/packages.list        packages
rootfs/                     files copied into the system (/etc, /usr/local)
  usr/local/sbin/audioos-*  tools
  usr/local/lib/audioos/    defaults.conf + shared functions
profiles/<name>/            everything specific to one machine (disk, network, LMS folders, Samba)
  n100-ns/                  the author's home server (ASRock N100DC-ITX): 16 TB disk on /mnt/wd16tb,
                            static address, Samba shares
  nuc/                      general profile for Intel NUC 7th gen and newer (DHCP, music disk
                            found automatically) - see docs/NUC.md
  macmini/                  Apple Mac mini with an Intel processor (2011-2014, 2018), DHCP, music
                            disk found automatically - see docs/MACMINI.md
  vmware/                   VMware virtual machine: DHCP, music from the network (SMB) or a virtual
                            disk - see docs/VMWARE.md
  vm-test/                  like n100-ns, but a test disk and DHCP (for QEMU)
vendor/audiocd/             system part of the CD plugin: udev, notify, tmpfiles (tools/vendor-audiocd.sh)
vendor/audioin/             system part of the AudioIn plugin: tmpfiles (tools/vendor-audioin.sh)
vendor/vumeter/             system part of the VUMeter plugin: the vumeterd service (tools/vendor-vumeter.sh)
vendor/sr11bridge/          modified UPnP bridge for the FiiO SR11 (copy, tools/vendor-sr11bridge.sh)
scripts/provision.sh        Debian 13 -> Audio$OS: packages, LMS, plugins, services (needs the internet)
scripts/configure.sh        applies a profile, offline (also used by the installer)
build/build-iso.sh          installation ISO
test/                       test image, VM, automatic tests
```

## CD plugin (AudioCD)

The ISO includes the AudioCD plugin for Lyrion (Play from the disc out of a RAM cache, rip to FLAC
with cyanrip and AccurateRip, metadata from MusicBrainz/GnuDB/CD-Text). Rips go to
`CD_RIPS_DIR` (`/data/CD-Rips`, Samba share `CD-Rips`). The plugin is developed in its own
repository ([nas963/lyrion-cd-plugin](https://github.com/nas963/lyrion-cd-plugin)) and installed
from its LMS repository like the other LMS plugins (see "Other LMS plugins"), so new versions
arrive without a new ISO. `vendor/audiocd` holds only the system part (udev rule, audiocd-notify
service, tmpfiles). Refreshing it to the latest release (tag vX.Y.Z), then a new ISO:

```bash
bash tools/vendor-audiocd.sh <path to the CD-plugin repository>
```

The drive offset (AccurateRip) is set in the plugin settings; for an ASUS SDRW-08U7M-U it is +6.

## Analog input (AudioIn)

The ISO includes the AudioIn plugin: listening to an analog source from a sound card (turntable
through a phono preamp, cassette deck, tuner) on any player, with pause in a RAM buffer. Recording a
whole side, splitting it into tracks, MusicBrainz, export to FLAC and moving it into the library.
Recordings go to `AUDIOIN_RIPS_DIR` (`/data/AudioIn-Rips`, Samba share `AudioIn-Rips`). The card,
inputs and resolution are chosen in the plugin settings. The integration guide is
`INTEGRATION.md` in the plugin's repository. The plugin is installed from its LMS repository like
the other LMS plugins; `vendor/audioin` holds only the system part (tmpfiles). Refreshing it
(latest tag or HEAD), then a new ISO:

```bash
bash tools/vendor-audioin.sh <path to the AudioIn-plugin repository>
```

The recording card should be separate from the DAC: a card with a single clock (Omega, Scarlett)
cannot play another sample rate while its input is open.

## Cast plugin (CastNowPlaying)

The ISO includes the Cast Now Playing plugin: a now playing screen (cover, title, artist, album,
progress) on Chromecast / Google Cast TVs and boxes. Screens are turned on (and get their own
name) in the plugin settings, and in Material through the "Cast screen: on/off" entry in the player
menu. The plugin is developed in its own repository
([nas963/lyrion-cast-nowplaying](https://github.com/nas963/lyrion-cast-nowplaying)) and installed
from its LMS repository like the other LMS plugins (`LMS_PLUGINS` + `LMS_EXTRA_REPOS` in
defaults.conf); the repository is also registered in LMS, so new versions arrive without a new ISO.

A system installed from an ISO from 2026-11-14 or older (a copy in
`/var/lib/squeezeboxserver/Plugins/CastNowPlaying`) moves to the repository version like this
(LMS does not update that copy):

```bash
sudo rm -rf /var/lib/squeezeboxserver/Plugins/CastNowPlaying
sudo audioos-lms-plugins CastNowPlaying
```

## Other LMS plugins

The ISO also includes these plugins. Material is the default web skin and shows the technical
details (format, bits, sample rate) right away: `prefs/plugin/material-skin.prefs` holds a
server side "Save as default" with `techInfo` and `browseTechInfo`.

| Plugin | Source |
|---|---|
| Material Skin, Music & Artist Information, Qobuz, TIDAL, YouTube, UPnP/DLNA Bridge, Chromecast Bridge (CastBridge), Radio Paradise, DSDPlayer, SqueezeDSP | official LMS repository (`LMS_PLUGINS` in defaults.conf) |
| Cast Now Playing, AudioCD, AudioIn, Unified Music, Waveform, Material Routing, VU Meter, Room EQ | the plugins' own repositories (`LMS_EXTRA_REPOS`, nas963/lyrion-*) |

When the ISO is built, the plugins are downloaded, checked (SHA1) and installed the way the LMS
plugin manager does it, so LMS then updates them itself (Settings > Plugins). Programs for other
platforms (Windows, macOS, FreeBSD, ARM...) that the UPnP/Cast bridges and YouTube carry are
deleted along the way (about 450 MB); only the x86_64 Linux ones stay. Qobuz and TIDAL logins and
the YouTube API key (YouTube plugin settings) are entered after the install; they are not in the
ISO. On an installed system, the listed plugins that are missing:

```bash
sudo audioos-lms-plugins
```

Automatic plugin updates are on (`LMS_PLUGINS_AUTO_UPDATE=on`): LMS downloads a new version by
itself and installs it at the next restart (e.g. the nightly one).

Waveform computes the waveforms of the library tracks in the background (like Roon); Cast Now
Playing and Material show them instead of the progress bar.

VU Meter: a VU meter for both local players, for every source (CD, library, Qobuz, TIDAL, radio),
in Material and on the TV (Cast Now Playing), as analog needles or bars; the look is chosen
separately for Material and for the TV in the plugin settings. With `VU_METER=on` (default;
`setup` -> Player and DAC) squeezelite gets `-v` and copies its output to shared memory, and the
`vumeterd` service (low priority, port 9095) computes the levels from it. The sound is not touched
(the bit-perfect test passes with `-v`). Along the way the service records the waveform of stream
tracks that were played in full, so Waveform shows them at once the next time.

Material Routing: the address in the address bar follows the settings page open in Material
(Server settings, plugin pages), so a refresh opens the same page again, and Back returns to the
previous one instead of closing the dialog.

Room EQ: measures the room response of a player (a USB measurement microphone on the server
through `arecord`, or the microphone of a phone through the page's HTTPS address) and applies a
per channel correction through SqueezeDSP. Only players with a Room EQ correction play through
SqueezeDSP; the others stay native (bit-perfect). The page: `http://<server>:9000/plugins/RoomEQ/index.html`
or the Room EQ plugin settings.

A system installed from an older ISO has AudioCD, AudioIn and Unified Music as manual copies in
`/var/lib/squeezeboxserver/Plugins`, which LMS does not update. Moving to the repository versions
(the manual copies are deleted along the way):

```bash
sudo audioos-lms-plugins AudioCD AudioIn UnifiedMusic Waveform
```

## SR11 UPnP bridge

The ISO includes a modified UPnP/DLNA bridge for the FiiO SR11 (squeeze2upnp + `sr11_bridge.patch`,
`vendor/sr11bridge`), in two builds:

| `SR11_BRIDGE` | Program | When it is used |
|---|---|---|
| `on` (default) | built on UPnPBridge 3.4.12 (`vendor/sr11bridge`) | only with UPnPBridge 3.4.12; with another version the original runs |
| `legacy` | the older, tested build on 3.4.10 (`vendor/sr11bridge/legacy`) | with any UPnPBridge version |
| `off` | the plugin's original | |

`legacy` is the way back to the build that was tested with the SR11, whatever the plugin version
(the plugin's Perl part did not change from 3.4.10 to 3.4.12; `audioos-sr11-bridge status` notes the
difference). With `on` or `legacy`, `audioos-sr11-bridge`:
- replaces the UPnPBridge plugin's program (`squeeze2upnp-linux-x86_64` and `-static`; the original
  is kept as `.orig`, and refreshed when the plugin brings a new one),
- in `upnpbridge.xml`, in the block of each device whose name contains "SR11", adds the SR11 options
  that are missing (`sr11_xml.py`: the whole recommended block; of the existing values only `raw` in
  `raw_audio_format`, which crashes the bridge, and `pcn` in `codecs` are corrected; a backup is made),
- checks this at **every LMS start**, so also after a plugin update that brings back the original.

When a new version of the UPnPBridge plugin comes out, with `on` the original runs, and `setup` /
`audioos-sr11-bridge status` reports that the bridge has to be rebuilt (or `legacy` chosen). Rebuilding,
on Linux x86_64 (e.g. WSL Debian with `build-essential`), then into the ISO:

```bash
bash tools/build-sr11bridge.sh 3.4.13    # upstream + sr11_bridge.patch -> ../Roon/sr11-bridge
bash tools/vendor-sr11bridge.sh          # -> vendor/sr11bridge (+ legacy)
```

After that, the version in the `on` row above also has to be updated. The SR11 shows up in
`upnpbridge.xml` only once the bridge has found it on the network; the options are then added at
the next LMS start, or at once: `sudo setup` -> Network and sharing -> SR11 bridge now (or
`sudo audioos-sr11-bridge`). `SR11_BRIDGE=off` brings back the original plugin.

SACD (DSF/DFF) to the SR11 goes through the DSDPlayer plugin (in the ISO), as DoP. Once, in the
settings of the FiiO SR11 player (only if the DAC supports DoP): DSDPlayer -> DSD-over-PCM,
Audio -> Output level is fixed at 100%. The SR11 then shows PCM 176.4 (DoP wrapper), and the DAC
DSD64. Players that take DSD directly do not change.

Refreshing after a new build of the bridge:

```bash
bash tools/vendor-sr11bridge.sh <folder with the bridge build>
```

## Two DACs

Besides the main DAC a second one can run (e.g. a USB -> S/PDIF converter). Each is its own player
in LMS, with its own name: they can play different music or in sync. It is turned on in `setup` ->
Second DAC: `auto` (the second USB sound card) or a card from the list. With two DACs, choose the
cards by name (for player 1 too), so the players do not swap if the DACs report in a different
order after a restart. For an S/PDIF converter: DSD `dop` only if the DAC behind it supports DoP,
otherwise `off`. Both players run on the isolated core; buffers, upsampling and RT priority are
shared. The volume of the second player is a fixed 100% after every start; with
`PLAYER2_VOLUME=keep` it stays as set in LMS.

```bash
sudo setup --set DAC2_CARD=auto PLAYER2_NAME=LivingRoom --apply
```

## Language

Menus and system messages are in English or Serbian. The language is chosen at the start of the
install (Language / Jezik), and later in `setup` -> Language / Jezik (`UI_LANG=en|sr`).

## ISO and installation

Building (WSL2 Debian, about 5 min). The ISO holds no personal data or keys: no SSH key, and
Qobuz/TIDAL and other logins exist only on the installed server (on `/data`).

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/build/build-iso.sh
```

A public SSH key can be built in if wanted (`SSH_KEY_FILE=...pub`), but then everyone who installs
from that ISO gets it; it is better to add it after the install (`setup` -> User and access ->
SSH keys).

Result: `out/audioos-<date>-<version>.iso`. Write it to USB with Rufus (DD mode) or balenaEtcher.
In the BIOS: UEFI boot from USB (the installed system also boots in BIOS/legacy mode).

Installer (on screen, keyboard):
1. machine profile: `n100-ns` for the author's home server, `nuc` for an Intel NUC
   ([docs/NUC.md](docs/NUC.md)), `macmini` for a Mac mini with an Intel processor
   ([docs/MACMINI.md](docs/MACMINI.md)), `vmware` for a VMware VM ([docs/VMWARE.md](docs/VMWARE.md))
   or `generic`,
2. system disk - disks larger than 2 TB (music) are **not shown**, USB disks and disks with data
   are marked and at the end of the list, and the choice is confirmed by typing the disk's name,
3. password for the user `audio`. Empty = the default password **`audio`**: login `audio` / `audio`
   (console and SSH, `sudo` asks for the same password). Until it is changed (`sudo setup` -> User
   and access -> Change password), a warning is shown at login and in `setup`. Change the password
   through `setup`: the plain `passwd` command does not survive a restart (read-only root).

Disk layout: EFI 512 MB | root 16 GB | BIOS boot 1 MB | `/data` (the rest). The music disk is not
touched.

Music disk: the profile names it (`n100-ns`: UUID on `/mnt/wd16tb`), or it is found automatically
(`nuc`, `macmini`, `generic`): the largest ext4/xfs/btrfs/exFAT/NTFS disk that is not the system
disk, on `/music`, also when it is plugged in after boot (`MUSIC_AUTO`, `MUSIC_DEV`).

Isolated core (`ISOLATE_CPU=auto`): the last physical core. With Hyper-Threading its sibling thread
is isolated too (`ISOLATE_SMT=core`), and on processors with P and E cores a P core is chosen.

### Read-only root

The system runs in RAM through an overlay; the system disk is not changed, so a power failure
cannot damage it. After a restart everything is as it was at install time, except the persistent
data on `/data`: LMS (database, settings, plugins), `/etc/audioos`, `/home`, playlists, Samba.

| Need | How |
|---|---|
| change Audio$OS settings | `setup` (menu), or `nano /etc/audioos/audioos.conf` -> `sudo audioos-apply` (persistent) |
| persistent system change (e.g. smb.conf) | `sudo audioos-rw` -> edit -> `exit` -> `sudo reboot` |
| update | `sudo audioos-update` -> `sudo reboot` |
| turn read-only off | `READONLY_ROOT=off` in audioos.conf -> `sudo audioos-apply` -> restart |

## Tools on the system

| Command | What it does |
|---|---|
| `setup` | all settings in a menu (see below) |
| `audioos-status [--latency]` | state of the system, DAC, LMS; optional latency measurement |
| `sudo audioos-apply` | apply `/etc/audioos/audioos.conf` |
| `sudo audioos-update [system\|lms\|kernel] [--check]` | updates |
| `audioos-dac-detect` | detect the DAC again (also runs by itself when a DAC is plugged in) |
| `sudo audioos-rw [command]` | persistent system changes while the root is read-only |
| `sudo audioos-lms-plugins` | installs the LMS plugins from the `LMS_PLUGINS` list that are missing (`--list`: state) |
| `sudo audioos-sr11-bridge [status]` | SR11 UPnP bridge: apply `SR11_BRIDGE` (bridge and SR11 options) or show the state |

All settings and their default values: `/usr/local/lib/audioos/defaults.conf`.

### setup - settings in a menu

`setup` (over SSH or on the machine's screen; it asks for sudo itself) changes everything built
into the ISO or entered during the install, including what the `nuc` profile left empty:

| Menu | Settings |
|---|---|
| Player and DAC | player name, DAC (list of connected cards), DSD, sample rates, upsampling, buffers, RT priority |
| Second DAC (player 2) | second DAC (off, auto or a card from the list), player name, DSD, sample rates |
| CPU and latency | isolated core (list of cores), Hyper-Threading sibling, governor, C-states, IRQ priority, mitigations |
| Music and disks | music folder and disk (list of disks) or a network folder (SMB), HDD spin down, CD rips, LMS library |
| Network and sharing | server name, DHCP / static address, Samba on, editing smb.conf, SR11 UPnP bridge (on, state, apply now) |
| System and maintenance | language (English / Serbian), read-only root, nightly restart, time zone, LMS channel and version |
| User and access | password, SSH keys, key-only login |

Changes are shown as `[* unsaved]` and written only on **Apply changes**: to
`/etc/audioos/audioos.conf` (on `/data`, persistent), then `audioos-apply`. With a read-only root
the system files (hostname, network, fstab, smb.conf, password) are also written to the real root,
so they hold after a restart. When a change needs a restart (kernel parameters, network), setup
asks. A value equal to the default removes the line from audioos.conf. Changing the music folder
offers to fix the path in the Samba shares and the LMS library too.

Without the menu (scripts):

```bash
sudo setup --list
```
```bash
sudo setup --set DSD_MODE=dop NIGHTLY_REBOOT=off --apply
```

## Testing in a VM (WSL2 Debian, root)

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/make-image.sh
```
```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/run-vm.sh
```
```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/smoke-test.sh
```

Install from the ISO, fully automatic (UEFI/OVMF, profile `vm-test`, after `make-image.sh` and
`build-iso.sh`): installs, boots from the disk, checks the read-only root across a restart and runs
the smoke test:

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

The same for the NUC profile: a VM with 2 cores / 4 threads (Hyper-Threading), music disk found
automatically:

```bash
wsl -d Debian -u root -- env PROFILE=nuc bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

The VMware profile, like a VMware VM (BIOS without UEFI, SATA disk, e1000 network), with a network
folder:

```bash
wsl -d Debian -u root -- env PROFILE=vmware bash /mnt/c/AI/AudioOS/test/iso-test.sh
```

The isolated core choice for the N100, NUC 7/8/12 (P/E cores) and others, without a VM:

```bash
wsl -d Debian -u root -- bash /mnt/c/AI/AudioOS/test/topology-test.sh
```

The VM has an emulated USB DAC (48 kHz/16 bit); the test plays a FLAC through LMS and squeezelite
and checks that what reaches the DAC is bit-identical to the source.

**About the bit-perfect test:** QEMU's emulation of a USB audio device loses whole USB packets
(1 ms), because it does not follow the isochronous transfer in real time. So the test checks that
*every* sample that arrives is identical to the source and that the order is kept, and only reports
the lost packets. That proves LMS -> squeezelite -> ALSA does not change the signal (volume,
dither, resampling). The packet loss is a property of the emulator; on real hardware it is checked
separately (phase 3).

**What the VM cannot check** (phase 3, on the N100): DSD (native/DoP) with a real DAC, CPU governor
and C-states, RT latency, DAC hotplug.

## License

GPL-2.0, see [LICENSE](LICENSE). The bundled squeeze2upnp build in `vendor/sr11bridge` comes from
[philippe44/LMS-uPnP](https://github.com/philippe44/LMS-uPnP) under its own license.
