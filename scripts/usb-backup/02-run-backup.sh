#!/usr/bin/env bash
# 02-run-backup.sh
#
# Derived from github/datfinesoul/env-ubuntu/scripts/perform-home-backup.bash.
# Backs up one machine's home into its own machine-specific directory on the
# encrypted disk:
#
#     /mnt/backup/<machine>/home/<user>/
#     /mnt/backup/<machine>/LAST-BACKUP.txt
#
# Usage (as root):
#     sudo bash scripts/usb-backup/02-run-backup.sh --dry-run
#     sudo bash scripts/usb-backup/02-run-backup.sh
#     sudo bash scripts/usb-backup/02-run-backup.sh --machine penguin-desktop --src /home/datfinesoul
#     sudo bash scripts/usb-backup/02-run-backup.sh --remote user@host:/srv/backup   # ssh, no LUKS
#
# Changes from the base script:
#   - no -z:      this destination is a local USB disk, compression only burns CPU
#   - no --delete-excluded: excluded paths are skipped but never purged from an
#                 existing backup, so a changed exclude list cannot destroy old data
#   - excludes moved to rsync-exclude.txt so they can be edited without the script
#   - -HAX added: hard links, ACLs, xattrs
#   - --numeric-ids kept explicit: uid 1001 here, 1000 on the other machine
#   - --one-file-system: never wander into another mount

set -euo pipefail

# The JMicron enclosure does not pass the drive's ATA serial to the kernel. It
# answers the SCSI serial request with the placeholder 0123456789ABCDEF, so that
# placeholder is also part of the by-id name above. lsblk SERIAL therefore can
# never match EXPECT_SERIAL. Read the serial from the drive with smartctl.
DEV_BY_ID=/dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0
EXPECT_SERIAL=WD-WXQ1AC52P02Z
MNT=/mnt/backup
LUKS_NAME=backup

DRY=0
REMOTE=""
MACHINE="${MACHINE:-$(hostname)}"
TARGET_USER="${SUDO_USER:-$(id -un)}"
SRC="${SRC:-$(getent passwd "$TARGET_USER" | cut -d: -f6)}"
TARGET_UID=$(id -u "$TARGET_USER")
TARGET_GID=$(id -g "$TARGET_USER")
TARGET_GROUP=$(id -gn "$TARGET_USER")

die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }

# ATA serial of the drive behind the USB bridge. Returns an empty string when
# the bridge refuses ATA passthrough or the drive does not answer.
ata_serial() {
    smartctl -i -d sat "$1" 2>/dev/null \
        | awk -F': *' 'tolower($1) == "serial number" { print $2; exit }' \
        | tr -d ' ' || true
}

usage() {
    sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 1
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run) DRY=1; shift ;;
        --machine) MACHINE=${2:?--machine needs a value}; shift 2 ;;
        --src)     SRC=${2:?--src needs a value}; shift 2 ;;
        --remote)  REMOTE=${2:?--remote needs user@host:/path}; shift 2 ;;
        -h|--help) usage ;;
        *) die "unknown argument: $1 (try --help)" ;;
    esac
done

[[ $EUID -eq 0 ]] || die "run with sudo: sudo bash $0"
[[ -d $SRC ]]      || die "source directory does not exist: $SRC"
[[ -n $MACHINE ]]  || die "machine name is empty"

DRYARG=()
[[ $DRY -eq 1 ]] && DRYARG=(--dry-run)

# ============================================================ remote mode
# Same shape as the base script: user@host:/path, leaves LUKS and mounting alone.
if [[ -n $REMOTE ]]; then
    DEST="$REMOTE/$MACHINE/home/$(basename "$SRC")"
    step "Remote backup $SRC/ -> $DEST/"
    rsync -aHAXz --numeric-ids --one-file-system --delete \
          --info=progress2,stats1 \
          --exclude-from="$MNT/rsync-exclude.txt" \
          "${DRYARG[@]}" "$SRC/" "$DEST/"
    exit $?
fi

# ============================================================= local mode
[[ -e $DEV_BY_ID ]] || die "$DEV_BY_ID not found - is the encrypted disk plugged in?"
DEV=$(readlink -f "$DEV_BY_ID")
command -v smartctl >/dev/null \
    || die "smartctl not found - install it: sudo apt install -y smartmontools"
# shellcheck disable=SC2311 # the pipeline ends in '|| true', so it cannot fail
SERIAL=$(ata_serial "$DEV")
[[ -n $SERIAL ]] || die "cannot read the drive serial from $DEV - try: smartctl -i -d sat $DEV"
[[ $SERIAL == "$EXPECT_SERIAL" ]] || die "serial mismatch: got '$SERIAL', expected $EXPECT_SERIAL"
PART="${DEV}1"
[[ -b $PART ]] || die "$PART not found - was 01-setup-disk.sh run?"

OPENED=0
MOUNTED=0
if [[ ! -e /dev/mapper/$LUKS_NAME ]]; then
    step "Unlocking $PART"
    cryptsetup open "$PART" "$LUKS_NAME"
    OPENED=1
fi

if ! findmnt -rno TARGET "$MNT" >/dev/null 2>&1; then
    step "Mounting $MNT"
    mkdir -p "$MNT"
    mount "/dev/mapper/$LUKS_NAME" "$MNT"
    MOUNTED=1
fi

cleanup() {
    [[ $MOUNTED -eq 1 ]] || { [[ $OPENED -eq 1 ]] && cryptsetup close "$LUKS_NAME"; return; }
    step "Unmounting and locking"
    sync
    umount "$MNT" 2>/dev/null && echo "unmounted $MNT"
    cryptsetup close "$LUKS_NAME" 2>/dev/null && echo "closed /dev/mapper/$LUKS_NAME"
}
trap cleanup EXIT

# The mount point must really be the encrypted filesystem
src_dev=$(findmnt -rno SOURCE "$MNT" || true)
[[ $src_dev == "/dev/mapper/$LUKS_NAME" ]] \
    || die "$MNT is not backed by /dev/mapper/$LUKS_NAME (found: ${src_dev:-nothing} - is it mounted?)"

[[ -f $MNT/rsync-exclude.txt ]] || die "$MNT/rsync-exclude.txt missing - copy it to the disk root"
[[ -f $MNT/README.md ]]        || echo "NOTE: $MNT/README.md missing (expected, but you are losing the docs)"

# ------------------------------------------------- machine-specific directory
DEST_ROOT="$MNT/$MACHINE"
DEST="$DEST_ROOT/home/$(basename "$SRC")"
mkdir -p "$DEST"
# 711, not 700: the invoking user must be able to traverse into scratch/ below
# it, while the directory itself stays unlistable for everyone else.
chmod 711 "$DEST_ROOT" 2>/dev/null || true

# scratch/: created once, then left alone (never touched by --delete)
SCRATCH="$DEST_ROOT/scratch"
if [[ ! -d $SCRATCH ]]; then
    mkdir -p "$SCRATCH"
    chown "$TARGET_USER:$TARGET_GROUP" "$SCRATCH"
    chmod 700 "$SCRATCH"
    echo "created $SCRATCH owned by $TARGET_USER"
else
    scratch_owner=$(stat -c '%U' "$SCRATCH")
    echo "scratch exists: $SCRATCH (owner $scratch_owner)"
fi

# shared/: deliberate cross-machine exchange area, mode 0777.
# No sticky bit on purpose: either machine's user may delete the other's files.
# Created if missing, never cleaned: nothing here is part of any mirror.
SHARED="$MNT/shared"
if [[ ! -d $SHARED ]]; then
    mkdir -p "$SHARED"
    chmod 0777 "$SHARED"
    echo "created $SHARED (0777, no sticky bit: any local user may delete files here)"
fi

step "Backing up $SRC -> $DEST"
printf 'machine: %s   user: %s   uid/gid: %s/%s\n' \
    "$MACHINE" "$TARGET_USER" "$TARGET_UID" "$TARGET_GID"
df -h "$MNT" | tail -1

RSYNC=(rsync -aHAX --numeric-ids --one-file-system
       --delete
       "--info=progress2,stats1"
       --exclude-from="$MNT/rsync-exclude.txt")

printf '\n%s %s %s/ %s/\n\n' "${RSYNC[*]}" "${DRYARG[*]}" "$SRC" "$DEST"
"${RSYNC[@]}" "${DRYARG[@]}" "$SRC/" "$DEST/"

# ----------------------------------------------------------------- manifest
if [[ $DRY -eq 0 ]]; then
    step "Manifest"
    finished=$(date -Is)
    rsync_version=$(rsync --version | head -1)
    dest_size=$(du -sh "$DEST" | cut -f1)
    dest_files=$(find "$DEST" -type f 2>/dev/null | wc -l)
    {
        printf 'machine   : %s\n' "$MACHINE"
        printf 'user      : %s (uid %s, gid %s)\n' "$TARGET_USER" "$TARGET_UID" "$TARGET_GID"
        printf 'finished  : %s\n' "$finished"
        printf 'source    : %s\n' "$SRC"
        printf 'dest      : %s\n' "$DEST"
        printf 'rsync     : %s\n' "$rsync_version"
        printf 'excludes  : %s\n' "$MNT/rsync-exclude.txt"
        printf 'size      : %s\n' "$dest_size"
        printf 'files     : %s\n' "$dest_files"
    } | tee "$DEST_ROOT/LAST-BACKUP.txt"

    step "Verify"
    src_files=$(find "$SRC" -xdev -type f 2>/dev/null | wc -l)
    backup_files=$(find "$DEST" -type f 2>/dev/null | wc -l)
    printf 'files: source %s (this fs only), backup %s\n' "$src_files" "$backup_files"
    printf 'excludes explain the gap; re-run with --dry-run to see leftovers\n'
fi

step "Done"
df -h "$MNT" | tail -1
