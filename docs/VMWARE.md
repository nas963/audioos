# Audio$OS in a VMware virtual machine

The `vmware` profile is for trying Audio$OS and `setup` in VMware Workstation/Player.
LMS works as a real server: music from a network folder, Tidal and Qobuz, and streaming
to network players. A local USB DAC, RT latency and core isolation are not meaningful in a VM.

## New virtual machine

| Setting | Value |
|---|---|
| Guest OS | Linux -> Debian 12.x 64-bit |
| Processor | 2-4 cores |
| Memory | 2-4 GB |
| Disk | 24 GB - 2 TB (e.g. 32 GB), any type (SCSI, SATA, NVMe) |
| Network | **Bridged**, so LMS and Samba are visible on the home network |
| CD/DVD | the Audio$OS ISO |
| Firmware | BIOS (default) or UEFI. With UEFI **Secure Boot must be off** (VM Settings -> Options -> Advanced). |

Installation: profile `vmware`, disk, password. After the install, remove the ISO from the VM and
restart. VMware shows the IP address (Summary, open-vm-tools).

## What the profile does

| | |
|---|---|
| Server name | `audioos-vm`, so it does not clash with a real server `audioos` |
| Network | DHCP |
| Music | a network folder (SMB) or another virtual disk, on `/music`. LMS works without music too. |
| VMware | open-vm-tools: shutdown and restart from VMware, IP address in VMware. Does not start on real hardware. |
| Samba | Shares `Muzika` (`/music`) and `CD-Rips` |

## Music from the network

```bash
sudo setup
```

Music and disks -> Music disk -> **network folder**, then:
- the address, e.g. `//192.168.1.201/Music` (Windows, a NAS or Samba on a real server),
- user and password on that server, or empty for guest access,
- whether it is also mounted for writing (default: no).

Apply the changes. The folder is mounted on `/music` (read-only, unless writing was chosen)
and LMS scans the library again. With writing (`MUSIC_SHARE_WRITE=yes`) the CD and
AudioIn plugins can move an album into the library; the server must allow writing for that
user or for guest. The password is kept in `/etc/audioos/music-share.cred`, readable by root only.
It is mounted at every boot; if the server is not reachable then, the system waits up to 60 s.

Without the menu:

```bash
sudo setup --set MUSIC_SHARE=//192.168.1.201/Music --apply
```

Writing to the network folder (on / off):

```bash
sudo setup --set MUSIC_SHARE_WRITE=yes --apply
```

## Another virtual disk

A new virtual disk (e.g. 100 GB) is formatted once, and then mounts itself on `/music`:

```bash
lsblk
```
```bash
sudo mkfs.ext4 -L music /dev/sdb
```
```bash
sudo setup --set MUSIC_SHARE= --apply
```

## If the system does not boot after the install

- The ISO stayed in the VM, so the installer starts again: remove it (VM Settings -> CD/DVD -> untick *Connected*).
- "Secure Boot violation" / nothing shows up with UEFI: turn Secure Boot off.
- An install from an ISO older than 2026-11-14 boots only in UEFI mode: in VM Settings ->
  Options -> Advanced choose UEFI, or install again with a new ISO.
