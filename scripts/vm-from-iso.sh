#!/bin/bash
# vm-from-iso.sh — Create a Proxmox VM from an ISO with sensible defaults.
#
# Usage:
#   vm-from-iso.sh --name <vmname> --iso <isoname> [--vmid N] [--memory 2048] \
#                  [--cores 2] [--disk 32] [--bridge vmbr0] [--ostype l26] \
#                  [--storage local-lvm] [--iso-storage local]
#
# Examples:
#   vm-from-iso.sh --name ubuntu-test --iso ubuntu-24.04-live-server-amd64.iso
#   vm-from-iso.sh --name pihole --iso debian-12-generic-amd64.iso --memory 1024 --cores 1 --disk 8
#
# Notes:
#   - Run on the Proxmox host as root, or as a user with the sudoers allowlist.
#   - The ISO must already be on an ISO storage: 'local' by default
#     (/var/lib/vz/template/iso/), or pass --iso-storage <storage-id>.
#   - VMID defaults to Proxmox's next free ID. An agent passes --vmid from
#     its own range (SKILL.md operating rule 2).
#   - Disk defaults to local-lvm (thin provisioning). Override with --storage.

set -euo pipefail

# Stock PVE has no sudo; use it only when not already root.
SUDO=""
[[ $EUID -ne 0 ]] && SUDO="sudo -n"

NAME=""
ISO=""
VMID=""
MEMORY=2048
CORES=2
DISK=32
BRIDGE="vmbr0"
OSTYPE="l26"
STORAGE="local-lvm"
ISO_STORAGE="local"

usage() {
    sed -n '2,19p' "$0"
    exit 1
}

# need FLAG [VALUE...]: a flag that takes a value must have one.
need() { [[ $# -ge 2 && -n "$2" ]] || { echo "ERROR: $1 needs a value" >&2; exit 1; }; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --name)    need "$@"; NAME="$2"; shift 2 ;;
        --iso)     need "$@"; ISO="$2"; shift 2 ;;
        --vmid)    need "$@"; VMID="$2"; shift 2 ;;
        --memory)  need "$@"; MEMORY="$2"; shift 2 ;;
        --cores)   need "$@"; CORES="$2"; shift 2 ;;
        --disk)    need "$@"; DISK="$2"; shift 2 ;;
        --bridge)  need "$@"; BRIDGE="$2"; shift 2 ;;
        --ostype)  need "$@"; OSTYPE="$2"; shift 2 ;;
        --storage) need "$@"; STORAGE="$2"; shift 2 ;;
        --iso-storage) need "$@"; ISO_STORAGE="$2"; shift 2 ;;
        -h|--help) usage ;;
        *) echo "ERROR: unknown arg: $1" >&2; usage ;;
    esac
done

[[ -z "$NAME" ]] && { echo "ERROR: --name required" >&2; usage; }
[[ -z "$ISO"  ]] && { echo "ERROR: --iso required" >&2; usage; }
for v in VMID MEMORY CORES DISK; do
    [[ -z "${!v}" || "${!v}" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: ${v,,} must be a positive whole number, got '${!v}'" >&2; exit 1; }
done
# These go into Proxmox's comma-separated option strings, where a , or = would
# add an option of its own (say ",firewall=0"): take plain names only.
for v in BRIDGE STORAGE ISO_STORAGE; do
    f=${v,,}; f=--${f//_/-}
    [[ "${!v}" =~ ^[A-Za-z][A-Za-z0-9._-]*$ ]] || { echo "ERROR: $f must be a plain name (letters, digits, . _ -), got '${!v}'" >&2; exit 1; }
done
[[ "$ISO" != *[,=/]* ]] || { echo "ERROR: --iso must be a file name with no , = or /, got '$ISO'" >&2; exit 1; }

# Pick next free VMID if not specified
if [[ -z "$VMID" ]]; then
    VMID=$($SUDO pvesh get /cluster/nextid)
fi

# Verify the ISO exists on the named storage
ISOS=$($SUDO pvesm list "$ISO_STORAGE" --content iso | awk 'NR>1 {print $1}')
if ! grep -qxF "${ISO_STORAGE}:iso/${ISO}" <<<"$ISOS"; then
    echo "ERROR: ISO '${ISO}' not found on storage '${ISO_STORAGE}'." >&2
    echo "Available ISOs:" >&2
    sed "s|^${ISO_STORAGE}:iso/|  |" <<<"$ISOS" >&2
    exit 1
fi

echo "Creating VM ${VMID} (${NAME}) from ${ISO}..."
$SUDO qm create "$VMID" \
    --name "$NAME" \
    --memory "$MEMORY" \
    --cores "$CORES" \
    --net0 "virtio,bridge=${BRIDGE}" \
    --scsihw virtio-scsi-single \
    --scsi0 "${STORAGE}:${DISK}" \
    --ide2 "${ISO_STORAGE}:iso/${ISO},media=cdrom" \
    --boot "order=scsi0;ide2" \
    --ostype "$OSTYPE"

echo
echo "VM ${VMID} created. Start with:"
echo "  qm start ${VMID}"
echo
echo "Then open its console: https://<proxmox-host>:8006, VM ${VMID}, Console."
echo "Boot order is disk first, then the ISO: an empty disk falls through to the installer."
echo "After the install, eject the ISO: qm set ${VMID} --ide2 none,media=cdrom"
