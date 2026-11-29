#!/usr/bin/env bash
# unlock.sh -- find the encrypted backup disk, unlock it, mount it.
# Nothing to remember: it looks for LUKS containers on USB disks and only
# accepts one of them. The passphrase is the only secret involved.
#
# Run:  sudo bash scripts/usb-backup/unlock.sh
#       sudo bash scripts/usb-backup/unlock.sh \
#            --device /dev/disk/by-id/usb-JMicron_Generic_0123456789ABCDEF-0:0-part1

set -euo pipefail

MNT=/mnt/backup
LUKS_NAME=backup
DEVICE=""

die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }

while [[ $# -gt 0 ]]; do
    case $1 in
        --device) DEVICE=${2:?--device needs a value}; shift 2 ;;
        -h|--help) sed -n '2,7p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

[[ $EUID -eq 0 ]] || die "run with sudo: sudo bash $0"

if [[ -e /dev/mapper/$LUKS_NAME ]] && findmnt -rno TARGET "$MNT" >/dev/null 2>&1; then
    echo "already unlocked and mounted at $MNT"
    df -h "$MNT" | tail -1
    exit 0
fi

# ------------------------------------------------------------- auto-detect
if [[ -z $DEVICE ]]; then
    step "Searching for LUKS containers"
    mapfile -t CANDS < <(blkid -t TYPE=crypto_LUKS -o device 2>/dev/null || true)
    [[ ${#CANDS[@]} -gt 0 ]] || die "no LUKS container found - is the disk plugged in?"

    USB=()
    for d in "${CANDS[@]}"; do
        parent=$(lsblk -no PKNAME "$d" 2>/dev/null | head -1)
        [[ -n $parent ]] || continue
        tran=$(lsblk -dno TRAN "/dev/$parent" | tr -d ' ')
        model=$(lsblk -dno MODEL "/dev/$parent")
        printf '  %-12s on /dev/%-8s %-28s TRAN=%s\n' "$d" "$parent" "$model" "${tran:-none}"
        [[ $tran == usb ]] && USB+=("$d")
    done

    case ${#USB[@]} in
        0) die "found ${#CANDS[@]} LUKS container(s) but none on a USB disk; use --device" ;;
        1) DEVICE=${USB[0]} ;;
        *) die "several USB LUKS disks attached; pick one with --device" ;;
    esac
    echo "  -> using $DEVICE"
fi

[[ -b $DEVICE ]] || die "$DEVICE is not a block device"

# ------------------------------------------------------------------- unlock
if [[ ! -e /dev/mapper/$LUKS_NAME ]]; then
    step "Unlocking $DEVICE as '$LUKS_NAME'"
    cryptsetup open "$DEVICE" "$LUKS_NAME"
else
    echo "/dev/mapper/$LUKS_NAME already open"
fi

# -------------------------------------------------------------------- mount
if ! findmnt -rno TARGET "$MNT" >/dev/null 2>&1; then
    step "Mounting at $MNT"
    mkdir -p "$MNT"
    mount "/dev/mapper/$LUKS_NAME" "$MNT"
    chmod 755 "$MNT"
else
    echo "already mounted at $MNT"
fi

cur=$(findmnt -rno SOURCE "$MNT" || true)
[[ $cur == "/dev/mapper/$LUKS_NAME" ]] \
    || die "$MNT is not backed by /dev/mapper/$LUKS_NAME (found: ${cur:-nothing})"

step "Ready"
df -h "$MNT" | tail -1
echo
echo "  backup : sudo bash $(dirname "$0")/02-run-backup.sh --dry-run"
echo "  lock   : sudo bash $(dirname "$0")/lock.sh"
