#!/bin/bash
# proximo-token-setup.sh: least-privilege Proxmox tokens for an MCP server
# (written for Proximo; the write token works for any client that takes a
# PVE API token). Edit the settings below, then run ONCE on the Proxmox host as root:
#   bash proximo-token-setup.sh
#
# It makes two privsep tokens on user proximo@pve: the read token Proximo serves
# when disarmed, and the write token for a job served by configuration. (A
# person arms with a login, `proximo-shell arm`, not with this token.)
#   proximo@pve!read    PVEAuditor on /: audit everything, change nothing (it does NOT
#                       see backup archives: PVE lists them only to a holder of
#                       Datastore.AllocateSpace on the storage and VM.Backup on the guest. Those two can
#                       also delete backups: see references/mcp-servers.md)
#   proximo@pve!write   the grants below, each also given to the user
#                       (a privsep token's rights are the intersection of both)
#     /                                     PVEAuditor        audit everything
#     /pool/agent                           PVEVMAdmin        full control of guests IN pool "agent" only
#     /pool/templates                       PVETemplateUser   clone (and read) the templates, nothing else
#     /storage/$VM_STORAGE                  PVEDatastoreUser  allocate VM disks
#     /storage/$BACKUP_STORAGE              PVEDatastoreUser  write backups (of guests in the pool)
#     /sdn/zones/localnetwork/$BRIDGE       PVESDNUser        attach NICs to the bridge
# Why more than `proximo-shell mint pve --write --scope /pool/agent` prints: that token
# holds PVEVMAdmin on the pool only, so cloning a template kept outside the pool
# fails with "403 Permission check failed (/vms/<template>, VM.Clone)" (measured,
# PVE 9.2.2), and the clone also needs disk space and SDN.Use.
#
# The user and the write token also get PVEAuditor on every narrower path above.
# A narrower grant replaces the inherited one for that principal, so without it
# the read token (an intersection with the user) and the write token both lose
# Pool.Audit there (measured). It adds audit rights only, never a mutation.
#
# Re-running is safe, and ADDS: grants from an earlier run with other settings
# (another storage, bridge or template) stay until you remove them with
# `pveum acl delete`.
#
# It also creates pools "agent" and "templates" ($TEMPLATE_IDS added). If "agent"
# already exists it is reused: check what is in it, because the write token can
# destroy every guest there. The script lists its members.
# Clone with pool=agent so new guests land inside the write token's reach.
# Each secret goes straight into /root/proximo-<name>.token (mode 600) and is
# never printed. The file holds proximo@pve!<name>=<secret>, the form Proximo
# reads; scripts/pve-api.sh takes it too and adds the PVEAPIToken= prefix itself. Copy both to the agent's machine, then delete them here.
#
# Undo everything. Remove the tokens BEFORE the user: deleting only the user
# leaves the tokens' ACL lines behind in /etc/pve/user.cfg (measured):
#   pveum user token remove proximo@pve read; pveum user token remove proximo@pve write
#   pveum user delete proximo@pve
#   move or destroy the guests in pool agent, then: pveum pool delete agent
#   pvesh set /pools/templates --vms <ids> --delete 1; pveum pool delete templates
#
# Tested on PVE 9.2.2 (2026-10-23) with Proximo 0.46.2, a list of templates,
# a VM-disk storage, a backup storage and bridge vmbr0: clone/snapshot/backup/restore/delete
# inside the pool worked; a clone outside the pool returned 403.
set -euo pipefail
umask 077

# --- Settings: edit these ---
TEMPLATE_IDS=""                       # comma-separated VMIDs of the templates to allow cloning, e.g. "9000,9001" (may be empty)
VM_STORAGE=local-lvm                  # where new guests' disks go
BACKUP_STORAGE=local                  # where backups go
BRIDGE=vmbr0                          # the bridge guests attach to
WRITE_EXPIRE_HOURS=0                  # whole hours; 0 = never. Proximo recommends an expiry on the write token

U=proximo@pve

[[ "$WRITE_EXPIRE_HOURS" =~ ^[0-9]+$ ]] || { echo "WRITE_EXPIRE_HOURS must be whole hours, got '$WRITE_EXPIRE_HOURS'" >&2; exit 1; }
WRITE_EXPIRE_HOURS=$((10#$WRITE_EXPIRE_HOURS))   # 08 is not octal here
TEMPLATE_IDS=${TEMPLATE_IDS// /}
[[ "$TEMPLATE_IDS" =~ ^([0-9]+(,[0-9]+)*)?$ ]] || { echo "TEMPLATE_IDS must be VMIDs separated by commas, got '$TEMPLATE_IDS'" >&2; exit 1; }

id_ok() { pvesh get "$1" >/dev/null 2>&1; }

id_ok /access/users/$U || pveum user add $U --comment "Proximo MCP (least-privilege)"
id_ok /pools/agent     || pveum pool add agent --comment "Guests the AI agent may manage"
id_ok /pools/templates || pveum pool add templates --comment "Templates the AI agent may clone"

# Add only templates not already in the pool: PVE refuses an existing member,
# which would stop a re-run here.
MISSING=$(pvesh get /pools --poolid templates --output-format json | python3 -c '
import json,sys
have = {m.get("vmid") for m in json.load(sys.stdin)[0]["members"]}
print(",".join(sorted({i for i in sys.argv[1].split(",") if i and int(i) not in have}, key=int)))' "$TEMPLATE_IDS")
[ -z "$MISSING" ] || pvesh set /pools/templates --vms "$MISSING"

pvesh get /pools --poolid agent --output-format json | python3 -c '
import json,sys
m = [x["id"] for x in json.load(sys.stdin)[0]["members"]]
if m: print("NOTE: pool agent already holds", ", ".join(m), "- the write token will control all of them.")'

mint() {  # mint NAME EXPIRE: create the token, secret straight to a 600 file
    # Decide from the token list, not from a failed read: a read that fails for
    # another reason (pmxcfs, quorum) must not look like "absent", or the clean-up
    # below would remove a token Proximo is using.
    local list privsep have=0
    list=$(pvesh get "/access/users/$U/token" --output-format json) \
      || { echo "Cannot list the tokens of $U; nothing created." >&2; exit 1; }
    # Prints the token's privsep and exits 0 if it exists; exits 1 if not.
    privsep=$(python3 -c 'import json,sys
t = [t for t in json.load(sys.stdin) if t.get("tokenid") == sys.argv[1]]
print(t[0].get("privsep", 1)) if t else sys.exit(1)' "$1" <<<"$list") || have=$?
    case $have in
        0|1) ;;
        *) echo "Cannot read the token list of $U; nothing created." >&2; exit 1 ;;
    esac
    if [ "$have" = 0 ]; then
        # A privsep=0 token has ALL the user's rights: a "read" token like that could write.
        if [ "$privsep" != 1 ]; then
            echo "Token $U!$1 exists with privsep=0; remove it (pveum user token remove $U $1) and re-run." >&2
            exit 1
        fi
        echo "Token $U!$1 already exists (its secret cannot be shown again). To re-mint it:"
        echo "  pveum user token remove $U $1   then re-run this script."
        return
    fi
    # Written beside the final name and moved in only when whole, so a failed
    # create leaves no empty token file behind. Under umask 077, so mode 600.
    local f="/root/proximo-$1.token"
    rm -f "$f.new"
    if ! pvesh create "/access/users/$U/token/$1" --privsep 1 --expire "$2" --output-format json \
      | python3 -c 'import json,sys; print(sys.argv[1] + "=" + json.load(sys.stdin)["value"], end="")' "$U!$1" \
      > "$f.new" || [ ! -s "$f.new" ]; then
        rm -f "$f.new"
        # It was not there before this create, so any token of this name is the
        # one just made, with its one-time secret lost: remove it.
        pveum user token remove "$U" "$1" >/dev/null 2>&1 || true
        echo "Creating token $U!$1 failed; no token file written, and no token left behind." >&2
        exit 1
    fi
    chmod 600 "$f.new" && mv -f "$f.new" "$f"
    echo "Token written to /root/proximo-$1.token (not shown)."
}
EXPIRE=0
[ "$WRITE_EXPIRE_HOURS" -eq 0 ] || EXPIRE=$(( $(date +%s) + WRITE_EXPIRE_HOURS * 3600 ))
mint read 0
mint write "$EXPIRE"

grant() {  # grant PATH ROLE to the write token and the user (privsep = intersection)
    pveum acl modify "$1" --tokens "$U!write" --roles "$2"
    pveum acl modify "$1" --users "$U" --roles "$2"
    if [ "$1" != / ]; then
        pveum acl modify "$1" --tokens "$U!write" --roles PVEAuditor
        pveum acl modify "$1" --users "$U" --roles PVEAuditor
    fi
}
pveum acl modify / --tokens "$U!read" --roles PVEAuditor
grant /                             PVEAuditor
grant /pool/agent                   PVEVMAdmin
grant /pool/templates               PVETemplateUser
grant "/storage/$VM_STORAGE"         PVEDatastoreUser
grant "/storage/$BACKUP_STORAGE"     PVEDatastoreUser
grant "/sdn/zones/localnetwork/$BRIDGE" PVESDNUser

echo
echo "Grants now in place:"
pveum acl list --output-format json | python3 -c '
import json,sys
for a in json.load(sys.stdin):
    if a["ugid"] == sys.argv[1] or a["ugid"].startswith(sys.argv[1] + "!"):
        print("  %-32s %-18s %-6s %s" % (a["path"], a["roleid"], a["type"], a["ugid"]))' "$U"
echo
echo "Done. Next: copy /root/proximo-read.token and /root/proximo-write.token to the"
echo "agent's machine (mode 600), then delete them here."
