#!/usr/bin/env bash
# 01-setup-disk.sh -- ONE-TIME, DESTRUCTIVE.
# Wipes the USB disk, creates GPT + LUKS2 + ext4, mounts it at /mnt/backup,
# and installs README.md, rsync-exclude.txt and these scripts onto the disk.
#
# Run:  sudo bash scripts/usb-backup/01-setup-disk.sh
# Undo: nothing. Everything on the backup disk is destroyed.

set -euo pipefail

# The JMicron enclosure does not pass the drive's ATA serial to the kernel. It
# answers the SCSI serial request with the placeholder 0123456789ABCDEF, so that
# placeholder is also part of the by-id name above. lsblk SERIAL therefore can
# never match EXPECT_SERIAL. Read the serial from the drive with smartctl.
DEV_BY_ID=/dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0
EXPECT_SERIAL=WD-WXQ1AC52P02Z
MNT=/mnt/backup
LUKS_NAME=backup
FS_LABEL=BACKUP
HEADER_DIR=/root/luks-headers
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }

# ATA serial of the drive behind the USB bridge. Returns an empty string when
# the bridge refuses ATA passthrough or the drive does not answer.
ata_serial() {
    smartctl -i -d sat "$1" 2>/dev/null \
        | awk -F': *' 'tolower($1) == "serial number" { print $2; exit }' \
        | tr -d ' ' || true
}

[[ $EUID -eq 0 ]] || die "run with sudo: sudo bash $0"

# ------------------------------------------------------------------ identify
step "Identifying the disk (by serial, not by sdX letter)"
[[ -e $DEV_BY_ID ]] || die "$DEV_BY_ID not found - is the USB disk plugged in?"
DEV=$(readlink -f "$DEV_BY_ID")
TRAN=$(lsblk -dno TRAN   "$DEV" | tr -d ' ')
[[ $TRAN == usb ]]             || die "$DEV is not USB (TRAN=$TRAN)"
command -v smartctl >/dev/null \
    || die "smartctl not found - install it: sudo apt install -y smartmontools"
# shellcheck disable=SC2311 # the pipeline ends in '|| true', so it cannot fail
SERIAL=$(ata_serial "$DEV")
[[ -n $SERIAL ]] || die "cannot read the drive serial from $DEV - try: smartctl -i -d sat $DEV"
[[ $SERIAL == "$EXPECT_SERIAL" ]] || die "serial mismatch: expected $EXPECT_SERIAL, got '$SERIAL'"

SIZE=$(lsblk -dno SIZE "$DEV")
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT,MODEL "$DEV"
cat <<EOF

  device : $DEV   ($DEV_BY_ID)
  serial : $SERIAL
  size   : $SIZE
  will become: GPT -> 1 partition (type 8309 Linux LUKS) -> LUKS2 -> ext4 "$FS_LABEL"

  EVERYTHING ON THIS DISK WILL BE DESTROYED.
EOF
read -r -p "Type the serial '$EXPECT_SERIAL' to continue: " answer
[[ $answer == "$EXPECT_SERIAL" ]] || die "aborted, nothing was changed"

# ------------------------------------------------------------------- unmount
step "Unmounting anything using $DEV"
if [[ -e /dev/mapper/$LUKS_NAME ]]; then
    umount "$MNT" 2>/dev/null || true
    cryptsetup close "$LUKS_NAME" && echo "closed /dev/mapper/$LUKS_NAME"
fi
part_names=$(lsblk -lno NAME "$DEV")
while read -r part; do
    [[ $part == "$(basename "$DEV")" ]] && continue
    mnt=$(findmnt -rno TARGET "/dev/$part" || true)
    if [[ -n $mnt ]]; then
        umount "/dev/$part" && echo "unmounted /dev/$part from $mnt"
    fi
done <<< "$part_names"
# udisks may have registered it; make sure it is gone
udisksctl unmount -b "${DEV}1" 2>/dev/null || true

# ---------------------------------------------------------------- wipe + GPT
step "Wiping signatures and creating a fresh GPT"
wipefs -a "$DEV"
sgdisk --zap-all "$DEV"
sgdisk -n 1:0:0 -t 1:8309 -c 1:"$LUKS_NAME luks" "$DEV"
partprobe "$DEV"
udevadm settle
PART="${DEV}1"
[[ -b $PART ]] || die "partition $PART did not appear"
lsblk -o NAME,SIZE,TYPE,PARTTYPENAME "$DEV"

# --------------------------------------------------------------------- LUKS2
step "Creating LUKS2 container (you will be asked for a passphrase twice)"
printf 'Use a long passphrase. Store it in your password manager - without it\n'
printf 'the data on this disk is unrecoverable. There is no reset.\n\n'
cryptsetup luksFormat \
    --type luks2 \
    --cipher aes-xts-plain64 \
    --key-size 512 \
    --hash sha256 \
    --pbkdf argon2id \
    --label "$FS_LABEL" \
    "$PART"

cryptsetup luksDump "$PART" | sed -n '1,12p'

step "Backing up the LUKS header (single point of failure)"
mkdir -p "$HEADER_DIR"; chmod 700 "$HEADER_DIR"
HDR="$HEADER_DIR/$LUKS_NAME-$(date +%Y%m%d).img"
cryptsetup luksHeaderBackup "$PART" --header-backup-file "$HDR"
chmod 600 "$HDR"
HDR_SIZE=$(du -h "$HDR" | cut -f1)
cat <<EOF
  saved: $HDR  ($HDR_SIZE)

  DO THIS NOW, before you trust the disk:
    - copy that file to a DIFFERENT machine / another medium
    - it contains your keyslots: anyone holding it + your passphrase can decrypt
    - if the header on the disk is ever damaged, this file is the only recovery
EOF

# -------------------------------------------------------------- open + mkfs
step "Opening and formatting"
cryptsetup open "$PART" "$LUKS_NAME"
mkfs.ext4 -m 0 -L "$FS_LABEL" "/dev/mapper/$LUKS_NAME"

# -------------------------------------------------------------------- mount
step "Mounting at $MNT"
mkdir -p "$MNT"
mount "/dev/mapper/$LUKS_NAME" "$MNT"
chown root:root "$MNT"
chmod 755 "$MNT"

# ------------------------------------------------------- content on the disk
step "Installing README, exclude list and scripts onto the disk"
install -m 644 "$HERE/README.md"          "$MNT/README.md"
install -m 644 "$HERE/rsync-exclude.txt"  "$MNT/rsync-exclude.txt"
mkdir -p "$MNT/scripts"
install -m 755 "$HERE"/*.sh               "$MNT/scripts/"
HOST=$(hostname)
mkdir -p "$MNT/$HOST/home"
chmod 700 "$MNT/$HOST"

step "Done"
df -h "$MNT" | tail -2
cat <<EOF

  Disk is ready and mounted at $MNT

  Next:
    1. Copy the header backup off this machine:
         $HDR
    2. Run a first backup:
         sudo bash $HERE/02-run-backup.sh --dry-run
         sudo bash $HERE/02-run-backup.sh
    3. Read $MNT/README.md for the full backup/restore procedure.

  To close the disk when finished:
     sudo umount $MNT && sudo cryptsetup close $LUKS_NAME
EOF
