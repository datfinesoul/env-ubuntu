#!/usr/bin/env bash
# lock.sh -- unmount the backup disk and close the LUKS container.
# Run this before unplugging, always.
#
# Run:  sudo bash scripts/usb-backup/lock.sh

set -euo pipefail

MNT=/mnt/backup
LUKS_NAME=backup

die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }

[[ $EUID -eq 0 ]] || die "run with sudo: sudo bash $0"

if findmnt -rno TARGET "$MNT" >/dev/null 2>&1; then
    step "Unmounting $MNT"
    sync
    if ! umount "$MNT"; then
        echo "umount failed - something still has files open:" >&2
        fuser -vm "$MNT" >&2 || true
        die "close those (or 'sudo fuser -km $MNT' to kill them) and retry"
    fi
    echo "unmounted"
else
    echo "$MNT is not mounted"
fi

if [[ -e /dev/mapper/$LUKS_NAME ]]; then
    step "Closing LUKS container"
    cryptsetup close "$LUKS_NAME"
    echo "closed /dev/mapper/$LUKS_NAME"
else
    echo "/dev/mapper/$LUKS_NAME is not open"
fi

step "Verifying"
if findmnt "$MNT" >/dev/null 2>&1 || [[ -e /dev/mapper/$LUKS_NAME ]]; then
    die "still open - do NOT unplug yet"
fi
echo "safe to unplug"
