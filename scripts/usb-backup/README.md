# Encrypted backup disk — README

Everything about this disk: what it is, how to unlock it, how to back up,
how to restore, and how the two machines' uid difference is handled.

---

## 1. What this disk is

| Item | Value |
|---|---|
| Drive | WDC WD10SPCX-24HWST1, 931.5 GiB, 2.5" HDD in a JMicron USB enclosure |
| Serial of the drive | `WD-WXQ1AC52P02Z` |
| Serial of the enclosure | `0123456789ABCDEF`, a placeholder that other JMicron bridges also report |
| Stable path | `/dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0` (never use `/dev/sdX`) |
| LUKS2 header UUID | `c138e022-41bd-4ca0-9e67-829fece878fc` |
| Partition table | GPT, one partition, type `8309` (Linux LUKS) |
| Encryption | LUKS2, `aes-xts-plain64`, 512-bit key, SHA256, argon2id |
| Filesystem | ext4, label `BACKUP`, mounted at `/mnt/backup` |
| Mapper name | `backup` → `/dev/mapper/backup` |
| LUKS header backup | `/root/luks-headers/backup-<date>.img` (section 8) |

The enclosure decides the `/dev/sdX` letter, and the letter changes when you re-plug the disk. On the machine that set up this disk, the enclosure appeared as `/dev/sda`. Read the `by-id` link instead. `lsblk -o NAME,SIZE,TRAN,MODEL` marks the backup disk with `TRAN=usb` and model `JMicron`. Every script and every example here uses the `by-id` path.

### Two serial numbers

The JMicron enclosure does not pass the drive's ATA serial to the kernel. It answers the SCSI serial request with the placeholder `0123456789ABCDEF`. That placeholder also becomes part of the `by-id` name, so the link name does not identify the drive.

`lsblk -dno SERIAL` reads the SCSI value. It reports `0123456789ABCDEF` and never `WD-WXQ1AC52P02Z`. The scripts therefore ask the drive through ATA passthrough:

```bash
sudo apt install -y smartmontools          # once
sudo smartctl -i -d sat /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0
# Serial Number:    WD-WXQ1AC52P02Z
```

The scripts stop before any change when `smartctl` is missing, when the drive does not answer, or when the serial differs. Do not replace that check with the `lsblk` value. The placeholder is the same on every JMicron bridge, so it proves nothing about which drive you plugged in.

No `ata-` link and no `wwn-` link exist for this disk. Those names appear only when the kernel reads ATA identity directly. Through this enclosure it does not.

### Layout — one directory per machine

```
/mnt/backup/
├── README.md                      <- this file
├── rsync-exclude.txt              <- exclusion list (02-run-backup.sh reads it)
├── scripts/                       <- copies of the scripts
├── shared/                        <- cross-machine exchange, 0777
├── penguin-desktop/               <- created by this machine's backup
│   ├── LAST-BACKUP.txt            <- manifest: date, uid, size, file count
│   ├── scratch/                   <- optional: your working area, uid 1001
│   └── home/
│       └── datfinesoul/
└── <other-machine>/
    ├── LAST-BACKUP.txt
    ├── scratch/                   <- its working area, uid 1000
    └── home/
        └── datfinesoul/
```

The directory name comes from `hostname` (override with `--machine NAME`).
Each machine writes only inside its own directory, so trees and uid numbers
never collide, and `--delete` on one machine can never touch another's files.

### Working areas

Keep scratch/work files inside your **own machine directory**, not at the disk
root — that keeps ownership coherent (uid 1001 here, 1000 on the other machine)
and makes the `--delete` boundary obvious.

```bash
sudo mkdir -p /mnt/backup/$(hostname)/scratch
sudo chown "$USER:$USER" /mnt/backup/$(hostname)/scratch   # then no sudo needed
```

| Path | Safe from `--delete`? | Notes |
|---|---|---|
| `<machine>/scratch/` | yes | sibling of the mirror |
| `<machine>/home/.snapshots/` | yes | sibling of the mirror |
| `<machine>/home/<user>/...` | **no** | mirror territory — treat as read-only |
| `shared/` | yes | cross-machine exchange for both machines |

`shared/` is for handing files between machines, not for personal work. It is
created automatically with mode `0777` — **no sticky bit**, so either machine's
user can delete the other's files. That is the point: one writable meeting
point with no ownership friction. The cost is that a mistaken `rm` here takes
the other machine's files too, and ownership never matches (a file written by
this machine shows as `1001` over there).

---

## 2. uid/gid mapping — read before restoring

The machines do **not** agree on user IDs:

| Machine | user | uid | gid |
|---|---|---|---|
| `penguin-desktop` | `datfinesoul` | **1001** | 1001 |
| other machine | `datfinesoul` | **1000** | 1000 |

Check anywhere with `id -u; id -g`.

**How backups are written:** `--numeric-ids`, so the uid/gid is stored exactly
as on the source. rsync never re-maps by name during the copy, so the backup is
a faithful record of what was there.

**Why that matters:** `1001` is you on penguin-desktop, but may be nobody (or a
different user) on the machine where you are `1000`. Restoring without
translation leaves files owned by a bare number that your user cannot modify.

**Translate at restore time, not at backup time:**

| Direction | Options to add |
|---|---|
| penguin-desktop backup → uid-1000 machine | `--usermap=1001:1000 --groupmap=1001:1000` |
| uid-1000 machine backup → penguin-desktop | `--usermap=1000:1001 --groupmap=1000:1001` |
| same machine it came from | none |

Several users: `--usermap=1001:1000,1002:1001` (same for `--groupmap`).

If the tree is only your own files, skip the arithmetic entirely:

```bash
--chown="$(id -un):$(id -gn)"      # assign everything to whoever runs restore
```

`--usermap`, `--groupmap` and `--chown` require root.

---

## 3. Unlock and mount

**Easiest — nothing to remember:**

```bash
sudo bash /mnt/backup/scripts/unlock.sh    # find disk, unlock, mount
sudo bash /mnt/backup/scripts/lock.sh      # unmount, close, verify
```

`unlock.sh` searches for LUKS containers, keeps only ones on a USB disk, and
refuses if it finds zero or several. It needs no device path. Copy both scripts
on the machine too (`scripts/usb-backup/` in the `env-ubuntu` repo). You cannot
read the disk's own copy until you unlock the disk.

**By hand, if you prefer:**

```bash
sudo cryptsetup open \
  /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1 backup

sudo mkdir -p /mnt/backup
sudo mount /dev/mapper/backup /mnt/backup
sudo chmod 755 /mnt/backup
```

Only the passphrase has to be remembered. The device path is discoverable, and these two point at the same partition:

| Path | Note |
|---|---|
| `/dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1` | the only `by-id` link for this disk |
| `/dev/disk/by-path/pci-0000:00:14.0-usb-0:1:1.0-scsi-0:0:0:0-part1` | tied to one USB port, and the port names differ on each machine |

An `ata-WDC_WD10SPCX...` link and a `wwn-0x50014ee...` link do **not** appear for this disk, because the enclosure hides the ATA identity. Section 1 explains why.

Find them again at any time with:

```bash
ls -l /dev/disk/by-id/ | grep part1
sudo blkid -t TYPE=crypto_LUKS -o device      # whichever disk is the LUKS one
lsblk -o NAME,SIZE,TRAN,FSTYPE,MODEL          # TRAN=usb marks the right one
```

To check the disk without unlocking it, compare the LUKS2 header UUID. `cryptsetup luksUUID` prints the UUID from the header and needs no passphrase:

```bash
sudo cryptsetup luksUUID \
  /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1
# c138e022-41bd-4ca0-9e67-829fece878fc
```

The active mapping shows the same UUID without dashes in `/dev/disk/by-id/dm-uuid-CRYPT-LUKS2-c138e02241bd4ca09e67829fece878fc-backup`. A different value means a different disk. Stop and check the cable and the enclosure.

Close — always, before unplugging:

```bash
sudo umount /mnt/backup
sudo cryptsetup close backup
```

Sanity check that it is really closed (both should fail):

```bash
findmnt /mnt/backup ; ls /dev/mapper/backup
```

Not auto-mounted by design: an encrypted disk stays locked until you unlock it.

---

## 4. Back up

```bash
sudo apt install -y cryptsetup rsync smartmontools          # once

sudo bash /mnt/backup/scripts/02-run-backup.sh --dry-run   # preview
sudo bash /mnt/backup/scripts/02-run-backup.sh             # real run
```

The script checks the drive serial, unlocks and mounts if needed, rsyncs, writes `<machine>/LAST-BACKUP.txt`, then unmounts and locks whatever it opened. It stops before any change when `smartctl` is missing, when the drive does not answer, or when the serial is not `WD-WXQ1AC52P02Z`.

Options:

| Flag | Meaning |
|---|---|
| `--dry-run` | show what would change, write nothing |
| `--machine NAME` | override the directory name (default: `hostname`) |
| `--src DIR` | back up a different tree (default: `$HOME` of the invoking user) |
| `--remote user@host:/path` | ssh destination instead of this disk; skips LUKS, adds `-z` |

Underlying command (local mode):

```bash
rsync -aHAX --numeric-ids --one-file-system --delete \
      --info=progress2,stats1 \
      --exclude-from=/mnt/backup/rsync-exclude.txt \
      /home/datfinesoul/ /mnt/backup/penguin-desktop/home/datfinesoul/
```

### Deliberate changes from `perform-home-backup.bash`

The base script was written for a remote SSH destination. Three changes:

1. **No `-z`.** Compression costs CPU and buys nothing on a local USB disk.
   It is still used in `--remote` mode, where the link is slow.
2. **No `--delete-excluded`.** The base script paired it with `--delete`, which
   *purges* excluded paths from the destination. With a long exclude list that
   means a typo or a policy change silently deletes good backups. Here excluded
   paths are skipped but never purged. Consequence: if you remove a line from
   `rsync-exclude.txt`, the old copy on the disk stays and rsync will resume
   updating it — nothing is lost either way.
3. **Excludes moved to `rsync-exclude.txt`**, so they are editable on the disk
   without touching the script.

Added: `-H` (hard links), `-A` (ACLs), `-X` (xattrs), `--numeric-ids`,
`--one-file-system`, and the machine-specific destination directory.

---

## 5. Restore

Dry-run first, always.

```bash
# 1. unlock + mount (section 3)

# 2. same machine, no id translation
sudo rsync -aHAX --numeric-ids --dry-run --info=progress2 \
  /mnt/backup/penguin-desktop/home/datfinesoul/ /home/datfinesoul/

# 3. onto the machine where you are uid 1000
sudo rsync -aHAX --numeric-ids --dry-run --info=progress2 \
  --usermap=1001:1000 --groupmap=1001:1000 \
  /mnt/backup/penguin-desktop/home/datfinesoul/ /home/datfinesoul/

# 4. drop --dry-run when the transfer list looks right
```

Rules:

- **Never** add `--delete` to a restore.
- Prefer restoring to a scratch path first (`/mnt/restore/`), inspect, then move.
  Restoring over a live `$HOME` you are logged into mixes old and new state.
- `ls -ln` shows numeric IDs — use it to confirm ownership, not `ls -l`.
- Section 2's usermap is the part that actually breaks if you forget it.

---

## 6. Verify

```bash
# counts differ by whatever the exclude list drops
find /home/datfinesoul -xdev -type f | wc -l
find /mnt/backup/penguin-desktop/home/datfinesoul -type f | wc -l

# a second dry run should report almost nothing to transfer
sudo bash /mnt/backup/scripts/02-run-backup.sh --dry-run

# ownership as numbers
ls -ln /mnt/backup/penguin-desktop/home/datfinesoul | head

cat /mnt/backup/penguin-desktop/LAST-BACKUP.txt
```

### Optional: dated hard-link snapshots

The disk is far larger than one copy of this home. Unchanged files are hard
linked, so extra copies cost almost nothing:

```bash
rsync -aHAX --numeric-ids --one-file-system \
      --link-dest=/mnt/backup/penguin-desktop/home/.snapshots/2026-11-20 \
      --exclude-from=/mnt/backup/rsync-exclude.txt \
      /home/datfinesoul/ \
      /mnt/backup/penguin-desktop/home/.snapshots/2026-11-27/
```

---

## 7. Exclusions and what is *not* on this disk

`rsync-exclude.txt` is inherited from `perform-home-backup.bash` and is the
authority on what gets skipped. The base script excluded things worth knowing
about before you count on this disk:

| Excluded | Consequence after a restore |
|---|---|
| `.ssh/` | No SSH keys, `config` or `known_hosts`. Nothing here brings them back. |
| `.git/` | Repos restored as working trees without history; unpushed work is lost. |
| `.config/google-chrome/` | No bookmarks, saved passwords, extensions or sessions. |
| `.config/Slack/`, `.config/Jan/`, `.zoom/data/` | App login state and local data gone. |
| `snap/` | Snap app data (Firefox profile, Thunderbird, Steam). |
| `*.log`, `*.deb`, `*.pkg`, `*.dmg`, `*.tmp` | Installers and logs. |
| `.cache/`, `.npm/`, `go/pkg/`, `node_modules/`, `.vscode/`, `.lmstudio/` | Caches and tool state; regenerate by reinstalling. |

This disk is LUKS-encrypted, so including `.ssh/` is defensible: comment out
the line and re-run.

---

## 8. LUKS header backup — the real failure mode

The header (keyslots; master key wrapped by your passphrase) sits at the start
of the partition. Corrupt it and the data is gone even with the right
passphrase. Keep a copy **off this disk**:

```bash
sudo mkdir -p /root/luks-headers && sudo chmod 700 /root/luks-headers
sudo cryptsetup luksHeaderBackup \
  /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1 \
  --header-backup-file /root/luks-headers/backup-$(date +%Y%m%d).img
sudo chmod 600 /root/luks-headers/*.img

# verify the file is usable
sudo cryptsetup luksDump /root/luks-headers/backup-<date>.img

# restore a damaged header
sudo cryptsetup luksHeaderRestore \
  /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1 \
  --header-backup-file /root/luks-headers/backup-<date>.img
```

- The header file contains keyslots. Whoever has it **and** the passphrase can
  decrypt everything. Treat it as a key.
- Store it on a different medium from the disk it protects, now rather than later.
- Keep the passphrase in a password manager. No reset, no recovery, no backdoor.

---

## 9. Safety rules

1. Never unplug while mounted: `umount`, then `cryptsetup close`.
2. Address the disk by-id, never by `/dev/sdX`.
3. Both scripts verify the drive serial `WD-WXQ1AC52P02Z` and `TRAN=usb` before they touch anything. They read the serial with `smartctl -i -d sat`, because the enclosure reports a placeholder serial to `lsblk` (section 1). That check is what stops a wrong-disk wipe. Do not delete it to make a script run.
4. This disk is not a backup strategy by itself: it lives next to the machine it
   protects, so fire, theft and power events take both. The header file and
   passphrase must survive independently of this disk.
5. Before any run that adds `--delete`, confirm `rsync-exclude.txt` says what
   you mean. (`--delete` is on in backup mode by design: the disk mirrors.)
6. Do not store work files at the disk root or inside `home/<user>/`. Use
   `<machine>/scratch/` — see section 1.

---

## 10. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `Device or resource busy` when wiping | Desktop auto-mounted it: `udisksctl unmount -b /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1` |
| `cryptsetup: command not found` | `sudo apt install -y cryptsetup` |
| `ERROR: smartctl not found` | `sudo apt install -y smartmontools` |
| `ERROR: cannot read the drive serial` | The bridge refused ATA passthrough. Run `sudo smartctl -i -d sat /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0`. If that fails, try `-d sat,12`, then `-d usbjmicron`. Confirm the disk with `cryptsetup luksUUID` (section 3) and stop there. |
| `ERROR: serial mismatch: got '0123456789ABCDEF'` | The script read the enclosure serial, not the drive serial. It means you run an older copy. Install `smartmontools` and use the copy in `scripts/usb-backup/`. |
| Wrong passphrase / `Required key not available` | Check keyboard layout; fall back to the header backup |
| Files owned by a number, not your name | uid mismatch → section 2, or `sudo chown -R $(id -u):$(id -g) <path>` |
| `$MNT is not backed by /dev/mapper/backup` | Something else is mounted at `/mnt/backup`; `findmnt /mnt/backup` and unmount it |
| Backup went to the wrong machine dir | Pass `--machine NAME`; the default is `hostname` |
| Source resolved to `/root` | Ran without sudo or with `sudo -i`; the script uses `SUDO_USER`, so check `--src` |
| Filesystem errors | Unlock, then `sudo e2fsck -f /dev/mapper/backup` (never while mounted) |
| Disk not visible | Another USB port/cable; `lsblk -S` must show the JMicron bridge |

---

## 11. History

| Date | Action |
|---|---|
| 2026-11-20 | Disk wiped; GPT + LUKS2 (aes-xts-plain64, argon2id) + ext4 created; README, exclude list and scripts installed |
| 2026-11-29 | Serial check changed to read the drive serial with `smartctl -i -d sat`. The enclosure reports the placeholder `0123456789ABCDEF` to `lsblk`, so the old check could never pass. `smartmontools` added to the install line. |
