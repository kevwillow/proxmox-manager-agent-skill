#!/bin/bash
# iso-import.sh — Ventoy USB to Proxmox ISO storage, with pre-flight checks.
#
# Usage (as root on Proxmox: it runs mount, cp and pvesm directly, and the
# Mode B sudoers file does not allow cp):
#   bash iso-import.sh <ventoy-device> <target-mount>
#
# Example:
#   bash iso-import.sh /dev/sda1 /mnt/iso
#
# What it does:
#   1. Confirms ventoy device is mounted or mountable
#   2. Lists ISOs with sizes
#   3. Compares total size to free space on target
#   4. ABORTS if target would overflow
#   5. Copies ISOs to <target-mount>/template/iso/, the only directory a
#      Proxmox `dir` storage lists ISOs from
#   6. Lists the storage's ISO content if the target is registered storage.
#      There is no index to refresh: Proxmox scans the directory on each request.
#
# Safety: never deletes or overwrites files: it stops before copying if an ISO
# of the same name is already in the target, or two on the stick share a name.
# Mounts the stick read-only.
# Refuses to run if target is on the same mount as the boot disk AND
# total ISO size exceeds available space (would fill /).

set -euo pipefail

VENTOY_DEV="${1:-}"
TARGET_MOUNT="${2:-}"
TARGET_MOUNT="${TARGET_MOUNT%/}"   # /mnt/iso/ would not match pvesm path below

if [[ -z "$VENTOY_DEV" || -z "$TARGET_MOUNT" ]]; then
    echo "Usage: $0 <ventoy-device> <target-mount>"
    echo "Example: $0 /dev/sda1 /mnt/iso"
    exit 1
fi

# --- Pre-flight ---

if [[ ! -b "$VENTOY_DEV" ]]; then
    echo "ERROR: $VENTOY_DEV is not a block device"
    exit 1
fi

if ! mountpoint -q "$TARGET_MOUNT"; then
    echo "ERROR: $TARGET_MOUNT is not a mounted filesystem"
    echo "Mount it first: mount <device> $TARGET_MOUNT"
    exit 1
fi

# Check target is not on the boot volume (would fill /)
BOOT_DEV=$(findmnt -no SOURCE /)
TARGET_DEV=$(findmnt -no SOURCE "$TARGET_MOUNT")
if [[ "$BOOT_DEV" == "$TARGET_DEV" ]]; then
    echo "WARNING: Target is on the same device as /"
    echo "Copying large ISOs here may fill the boot disk."
    echo "Boot disk: $BOOT_DEV, Target: $TARGET_DEV"
    read -p "Continue anyway? [y/N] " -n 1 -r
    echo
    [[ $REPLY =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
fi

# Make sure the Ventoy filesystem is mounted
# The trap goes in first, so a failed mount still removes the temp directory.
TEMP_MOUNT=""
CLEANUP_MOUNT=0
cleanup() {
    if [[ $CLEANUP_MOUNT -eq 1 ]]; then umount "$TEMP_MOUNT" || return; fi
    if [[ -n $TEMP_MOUNT ]]; then rmdir "$TEMP_MOUNT"; fi
}
trap cleanup EXIT
if ! findmnt -n "$VENTOY_DEV" >/dev/null; then
    echo "Mounting $VENTOY_DEV read-only, temporarily..."
    TEMP_MOUNT=$(mktemp -d)
    mount -o ro "$VENTOY_DEV" "$TEMP_MOUNT"
    CLEANUP_MOUNT=1
    VENTOY_PATH="$TEMP_MOUNT"
else
    VENTOY_PATH=$(findmnt -no TARGET "$VENTOY_DEV" | head -1)
fi

# --- Inventory ---

echo
echo "=== ISOs found on $VENTOY_DEV (mounted at $VENTOY_PATH) ==="
ISO_FILES=()
TOTAL_BYTES=0
while IFS= read -r -d '' iso; do
    SIZE=$(stat -c %s "$iso")
    HUMAN=$(numfmt --to=iec --suffix=B "$SIZE")
    printf "  %10s  %s\n" "$HUMAN" "$(basename "$iso")"
    ISO_FILES+=("$iso")
    TOTAL_BYTES=$((TOTAL_BYTES + SIZE))
done < <(find "$VENTOY_PATH" -maxdepth 3 -type f -iname "*.iso" -print0 | sort -z)   # FAT sticks often hold .ISO
# -type f: a symlink on the stick (an untrusted disk) could name a host file,
# which cp would copy into the ISO store, and stat would size wrong.
# bash hides a process substitution's failure unless asked.
wait $! || { echo "ERROR: could not read all of $VENTOY_PATH"; exit 1; }

if [[ ${#ISO_FILES[@]} -eq 0 ]]; then
    echo "No .iso files found. Aborting."
    exit 1
fi

TOTAL_HUMAN=$(numfmt --to=iec --suffix=B "$TOTAL_BYTES")
echo
echo "Total: ${TOTAL_HUMAN} across ${#ISO_FILES[@]} files"

# --- Space check ---

ISO_DIR="$TARGET_MOUNT/template/iso"

AVAIL_BYTES=$(df -P -B1 "$TARGET_MOUNT" | tail -1 | awk '{print $4}')
AVAIL_HUMAN=$(numfmt --to=iec --suffix=B "$AVAIL_BYTES")
echo "Available on $TARGET_MOUNT: $AVAIL_HUMAN"

if (( TOTAL_BYTES > AVAIL_BYTES )); then
    echo
    echo "ERROR: ISOs total $TOTAL_HUMAN but only $AVAIL_HUMAN available"
    echo "Refusing to copy — would fill the target filesystem."
    echo "Free up space, target a larger mount, or pick fewer ISOs."
    exit 1
fi

# --- Name clashes: the copy is flat, so refuse before writing anything ---

CLASH=$(for iso in "${ISO_FILES[@]}"; do basename "$iso"; done | sort | uniq -d)
for iso in "${ISO_FILES[@]}"; do
    name=$(basename "$iso")
    if [[ -e "$ISO_DIR/$name" ]]; then CLASH+=$'\n'"$name (already in $ISO_DIR)"; fi
done
CLASH=$(sed '/^$/d' <<<"$CLASH")
if [[ -n "$CLASH" ]]; then
    echo
    echo "ERROR: refusing to copy; these names would overwrite a file:"
    sed 's/^/  /' <<<"$CLASH"
    echo "Rename or remove them first. Nothing was copied."
    exit 1
fi

# --- Confirm ---

echo
echo "About to copy ${#ISO_FILES[@]} ISOs ($TOTAL_HUMAN) to $ISO_DIR"
read -p "Continue? [y/N] " -n 1 -r
echo
[[ $REPLY =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }

# --- Copy ---

echo
echo "Copying..."
mkdir -p "$ISO_DIR"
cp -nv "${ISO_FILES[@]}" "$ISO_DIR/" 2>&1 | tail -20   # -n: the check above ran; never overwrite anyway

# --- Post-copy ---

echo
echo "=== Verifying ==="
COPY_OK=0
COPY_FAIL=0
for iso in "${ISO_FILES[@]}"; do
    name=$(basename "$iso")
    if cmp -s "$iso" "$ISO_DIR/$name"; then
        COPY_OK=$((COPY_OK + 1))   # not ((x++)): it returns 1 at 0 and set -e exits
    else
        COPY_FAIL=$((COPY_FAIL + 1))
        echo "  MISMATCH: $name (contents differ or copy unreadable)"
    fi
done

echo "Verified: $COPY_OK OK, $COPY_FAIL failed"

if (( COPY_FAIL > 0 )); then
    echo "Some copies failed. Check the names above."
    exit 1
fi

# Show what Proxmox now lists, if the target is registered storage.
# `pvesm status` has no path column, so ask each storage where its ISOs live.
STORAGE_ID=""
IDS=$(pvesm status | awk 'NR>1 {print $1}') || { echo "ERROR: copies verified, but pvesm status failed, so Proxmox's view is unknown"; exit 1; }
for id in $IDS; do
    if [[ "$(pvesm path "$id:iso/x.iso" 2>/dev/null || true)" == "$ISO_DIR/x.iso" ]]; then
        STORAGE_ID=$id
        break
    fi
done
if [[ -n "$STORAGE_ID" ]]; then
    echo
    echo "ISO content of Proxmox storage '$STORAGE_ID':"
    pvesm list "$STORAGE_ID" --content iso
fi

echo
echo "Done."