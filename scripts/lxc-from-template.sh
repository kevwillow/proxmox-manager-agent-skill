#!/bin/bash
# lxc-from-template.sh — Create a Proxmox LXC container from an
# already-downloaded template. Sensible defaults for common homelab use.
#
# Usage:
#   lxc-from-template.sh --hostname <name> --template <tpl> [options]
#   Options: --ctid N --memory MB --cores N --disk GB --bridge B --storage S
#            --tpl-storage S --ip CIDR --gateway IP --ssh-key FILE
#            --features LIST --privileged --no-onboot
#
# Examples:
#   lxc-from-template.sh --hostname pihole --template debian-12-standard_12.5-1_amd64.tar.zst --memory 512 --cores 1
#   lxc-from-template.sh --hostname nginx --template alpine-3.20-default_20240605_amd64.tar.xz --bridge vmbr1 --ip 192.168.50.50/24
#   lxc-from-template.sh --hostname nodered --template ubuntu-24.04-standard_24.04-2_amd64.tar.zst --storage local-lvm --disk 16
#
# Notes:
#   - Run on the Proxmox host as root, or as a user with the sudoers allowlist.
#   - The template must already be downloaded with `pveam download <storage> <tpl>`.
#     `pveam available` also lists arm64 builds; pick the one matching the host.
#   - CTID defaults to Proxmox's next free ID. An agent passes --ctid from
#     its own range (SKILL.md operating rule 2).
#   - Disk defaults to local-lvm (thin provisioning). Override with --storage.
#   - --ssh-key <file> installs a public key for root. There is no --password:
#     pct takes it only on its command line, where the process list shows it.
#     Set one afterwards with `pct exec <ctid> -- passwd` if needed.
#   - No features by default. Pass --features nesting=1 if a service inside
#     needs it: it loosens isolation, so it is the user's choice.

set -euo pipefail

# Stock PVE has no sudo; use it only when not already root.
SUDO=""
[[ $EUID -ne 0 ]] && SUDO="sudo -n"

CT_HOSTNAME=""
TEMPLATE=""
CTID=""
MEMORY=1024
CORES=1
DISK=8
BRIDGE="vmbr0"
STORAGE="local-lvm"
TPL_STORAGE="local"
IP=""
GATEWAY=""
ONBOOT=1
UNPRIVILEGED=1
FEATURES=""
SSH_KEY=""

usage() {
    sed -n '2,27p' "$0"
    exit 1
}

# need FLAG [VALUE...]: a flag that takes a value must have one.
need() { [[ $# -ge 2 && -n "$2" ]] || { echo "ERROR: $1 needs a value" >&2; exit 1; }; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --hostname)    need "$@"; CT_HOSTNAME="$2"; shift 2 ;;
        --template)    need "$@"; TEMPLATE="$2"; shift 2 ;;
        --ctid)        need "$@"; CTID="$2"; shift 2 ;;
        --memory)      need "$@"; MEMORY="$2"; shift 2 ;;
        --cores)       need "$@"; CORES="$2"; shift 2 ;;
        --disk)        need "$@"; DISK="$2"; shift 2 ;;
        --bridge)      need "$@"; BRIDGE="$2"; shift 2 ;;
        --storage)     need "$@"; STORAGE="$2"; shift 2 ;;
        --tpl-storage) need "$@"; TPL_STORAGE="$2"; shift 2 ;;
        --ip)          need "$@"; IP="$2"; shift 2 ;;
        --gateway)     need "$@"; GATEWAY="$2"; shift 2 ;;
        --password)    echo "ERROR: --password is not supported (it would show in the process list); use --ssh-key" >&2; exit 1 ;;
        --ssh-key)     need "$@"; SSH_KEY="$2"; shift 2 ;;
        --privileged)  UNPRIVILEGED=0; shift 1 ;;
        --no-onboot)   ONBOOT=0; shift 1 ;;
        --features)    need "$@"; FEATURES="$2"; shift 2 ;;
        -h|--help)     usage ;;
        *) echo "ERROR: unknown arg: $1" >&2; usage ;;
    esac
done

[[ -z "$CT_HOSTNAME" ]] && { echo "ERROR: --hostname required" >&2; usage; }
[[ -z "$TEMPLATE" ]] && { echo "ERROR: --template required" >&2; usage; }
for v in CTID MEMORY CORES DISK; do
    [[ -z "${!v}" || "${!v}" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: ${v,,} must be a positive whole number, got '${!v}'" >&2; exit 1; }
done
# These go into Proxmox's comma-separated option strings, where a , or = would
# add an option of its own (say ",firewall=0"): take plain names only.
for v in BRIDGE STORAGE TPL_STORAGE; do
    f=${v,,}; f=--${f//_/-}
    [[ "${!v}" =~ ^[A-Za-z][A-Za-z0-9._-]*$ ]] || { echo "ERROR: $f must be a plain name (letters, digits, . _ -), got '${!v}'" >&2; exit 1; }
done
[[ "$TEMPLATE" != *[,=/]* ]] || { echo "ERROR: --template must be a file name with no , = or /, got '$TEMPLATE'" >&2; exit 1; }
[[ -z "$IP" || "$IP" =~ ^(dhcp|manual|[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2})$ ]] || { echo "ERROR: --ip must be an IPv4 CIDR (10.0.0.5/24), dhcp or manual, got '$IP'" >&2; exit 1; }
[[ -z "$GATEWAY" || "$GATEWAY" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "ERROR: --gateway must be an IPv4 address, got '$GATEWAY'" >&2; exit 1; }

# Pick next free CTID if not specified
if [[ -z "$CTID" ]]; then
    CTID=$($SUDO pvesh get /cluster/nextid)
fi

# Verify the template exists
TEMPLATES=$($SUDO pvesm list "$TPL_STORAGE" --content vztmpl | awk 'NR>1 {print $1}')
if ! grep -qxF "${TPL_STORAGE}:vztmpl/${TEMPLATE}" <<<"$TEMPLATES"; then
    echo "ERROR: Template '${TEMPLATE}' not found on storage '${TPL_STORAGE}'." >&2
    echo "Available templates:" >&2
    sed "s|^${TPL_STORAGE}:vztmpl/|  |" <<<"$TEMPLATES" >&2
    exit 1
fi

# Build net0 string
if [[ -n "$IP" && -n "$GATEWAY" ]]; then
    NET0="name=eth0,bridge=${BRIDGE},ip=${IP},gw=${GATEWAY}"
elif [[ -n "$IP" ]]; then
    NET0="name=eth0,bridge=${BRIDGE},ip=${IP}"
else
    NET0="name=eth0,bridge=${BRIDGE},ip=dhcp"
fi

# Build features string (comma-separated)
FEAT_ARGS=()
if [[ -n "$FEATURES" ]]; then
    FEAT_ARGS=(--features "$FEATURES")
fi

PASS_ARGS=()
if [[ -n "$SSH_KEY" ]]; then
    PASS_ARGS+=(--ssh-public-keys "$SSH_KEY")
fi

echo "Creating CT ${CTID} (${CT_HOSTNAME}) from ${TEMPLATE}..."
$SUDO pct create "$CTID" "${TPL_STORAGE}:vztmpl/${TEMPLATE}" \
    --hostname "$CT_HOSTNAME" \
    --memory "$MEMORY" \
    --cores "$CORES" \
    --net0 "$NET0" \
    --rootfs "${STORAGE}:${DISK}" \
    --onboot "$ONBOOT" \
    --unprivileged "$UNPRIVILEGED" \
    --start 1 \
    "${FEAT_ARGS[@]}" \
    "${PASS_ARGS[@]}"

echo
# pct create exits 0 even when --start fails, so look.
if [[ "$($SUDO pct status "$CTID")" != "status: running" ]]; then
    echo "ERROR: CT ${CTID} was created but is NOT running. Read the warnings above, then try: pct start ${CTID}" >&2
    exit 1
fi
echo "CT ${CTID} created and started."
echo "Console:"
echo "  pct enter ${CTID}    # attach to console"
echo "  pct shutdown ${CTID} # graceful stop"
echo "  pct stop ${CTID}     # hard stop"
echo
echo "Network config:"
echo "  ${NET0}"
