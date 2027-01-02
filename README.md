# Proxmox Manager Agent Skill

An AI agent skill for managing a Proxmox VE homelab or small cluster through
the Proxmox API and SSH. Works with Hermes, Claude Code, Codex CLI, OpenCode,
OpenClaw, Cursor, and any other agent that loads skills from a `SKILL.md`
file. Written against PVE 9.2 and checked on a live 9.2.2 host; most of it
also applies to PVE 8.

## What it does

- Create, start, stop, snapshot and destroy VMs and LXC containers
- Build cloud-init templates and clone test VMs in under a minute
- Manage storage: list drives by serial, stage spare drives, import ISOs with
  disk-full guards
- Backups and restores (vzdump, qmrestore)
- Host network changes behind a dead-man revert timer
- Firewall rules (pve-firewall, security groups)
- Cluster operations (multi-node, HA rules, live migration)
- Read-only status, observation, and audit-friendly reporting

## Access modes

Pick one per host. The confirmation rules apply in every mode.

| Mode | How the agent connects | What a leaked credential can do |
|---|---|---|
| A: admin | `Administrator` API token plus a root SSH key | Everything. Simplest; for hosts the agent fully runs. |
| A-narrow | API token limited to one resource pool | Only the guests in that pool. The one mode that contains a leak. |
| B: scoped SSH | Non-root user with a sudoers allowlist | Root-equivalent (the allowlist allows `find -exec`, `pvesh`, `qm` hookscripts). An audit trail, not a wall. |

Setup for Mode A and A-narrow is in `SKILL.md` (*Access modes*). Setup for
Mode B is under *Prerequisites* below.

**With an MCP server.** The skill works alongside a Proxmox MCP server: the
server makes the API calls, the skill supplies the rules and the pitfalls.
`references/mcp-servers.md` compares Proximo and ProxmoxMCP-Plus, sets up
Proximo with a read-only token and a pool-scoped write token
(`templates/proximo-token-setup.sh`), and lists what was measured through it.
The runbooks need Proximo 0.60.0 or later. For 0.58 or 0.59, use release 1.6.4.

## What's new in 1.7.1

The same skill as 1.7.0, with the signed files attached. 1.7.0 went out without
them.

## What's new in 1.7.0

The runbooks and Proximo notes now need Proximo 0.60.0 or later. If you're on 0.58
or 0.59, stay on 1.6.4, or upgrade Proximo and this skill together. Your old
Proximo setup needs changes first: the steps are in `references/mcp-servers.md`.
Full list in `CHANGELOG.md`.

- **The runbooks load on Proximo 0.60.0.** It refuses the ones in 1.6.4.
- **Safety: an empty list no longer reads as "no backup".** Proxmox leaves out
  backups and disks a token may not see, with no error. The runbooks now check
  the token's rights, stop, or say they don't know.
- **Four fixes from live tests on a PVE 9.2 host:** rights listed as 0, tasks that
  take over a minute, containers with no network card, and short guest lists.
- **One-time setup moved out of `SKILL.md`** to `references/mode-a-bootstrap.md`
  and `references/sudoers-allowlist.md`.
- **Releases come with a signed build record.** `SECURITY.md` shows how to check
  one.

## What's new in 1.6.4

Two new runbooks and a sync with Proximo 0.58.0. Full list in `CHANGELOG.md`.

- **New runbooks:** `redteam_lab` builds a sealed attack lab (clones on a
  bridge with no ports and no host address, snapshotted `clean`, reset or torn
  down on a yes). `load_watch` reads a guest and its node before, during and
  after a load you run, and tells you when to stop it. Both tested on PVE 9
  and PVE 8.
- **Runbooks match Proximo 0.58.0**, which hands every answer whole. Use
  Proximo 0.58 or 0.59 with that release.
- **Tests** stop when `mktemp` fails instead of writing under `/bin`.

## What's new in 1.6.3

A fix from a Codex cold review. Full list in `CHANGELOG.md`.

- **Safety:** Mode A setup no longer sends the root password to an unchecked
  host. The user reads the certificate pin on the host's own console, and the
  login request sends nothing unless the saved pin matches it.

## What's new in 1.6.2

Fixes from an audit of 1.6.1. Full list in `CHANGELOG.md`.

- **Safety:** `vm-from-iso.sh` and `lxc-from-template.sh` take only plain names
  and addresses for bridge, storage, ISO, template, IP and gateway, so a value
  like `vmbr0,firewall=0` can no longer add an option. `iso-import.sh` copies
  regular files only, never symlinks from the stick.
- `add-nvme-storage.sh` refuses the same storage name twice.
- Scripts are staged in a fresh `mktemp -d` folder, not a fixed `/tmp` name.

## What's new in 1.6.1

Fixes from cold reviews by eight models, then Opus and Sonnet reviews of those
fixes. Full list in `CHANGELOG.md`.

- **Changed:** `lxc-from-template.sh` has no `--password` (it showed in the
  process list); use `--ssh-key`. `./install.sh` with no `--agent` installs
  only for agents whose folder exists, and exits non-zero if it finds none.
- **Safety:** `pve_api` refuses to connect without a host, a `sha256//` pin and
  a token. `proximo-token-setup.sh` can no longer remove a token in use after a
  transient error. `pve_isolate_copy` refuses host disks and host CD drives.
- **Docs:** the sudoers template now says plainly that it is not a security
  boundary; wrong commands in `SKILL.md` and the references are corrected.
- **CI:** shellcheck and both test suites on Linux, both suites on Windows.

## What's new in 1.6.0

- **Safety fix: the restore test could put a copy on the network.** It
  unplugged only `net0`, did not wait for the restore, and could be read as
  "reuse the original's `net0`", MAC included. It now unplugs every NIC from
  the copy's own values, clears `onboot` and `protection`, and starts nothing
  until that reads back (`pve_isolate_copy` in `scripts/pve-api.sh`).
- **Safety fix: `add-nvme-storage.sh` could offer to wipe the boot drive.**
  Its serial check failed on padded NVMe serials and on every SATA disk. It
  now compares what `lsblk` reports and takes only a blank disk.
- Failed, empty or cut checks no longer read as success, in the helpers,
  scripts and recipes. `pve_api` now returns non-zero when Proxmox refuses
  (needs curl 7.76+).
- The same procedure as a Proximo runbook: `runbooks/restore_test.md`, and a
  second one to change a VM with a snapshot to fall back on:
  `runbooks/snapshot_change.md`, and a third to build a dev VM from a
  cloud-init template: `runbooks/clone_dev_vm.md`. Three more: a container
  restore test (`runbooks/ct_restore_test.md`), and two read-only checks,
  `runbooks/backup_coverage.md` and `runbooks/update_check.md`. Five more:
  three read-only checks (`runbooks/backup_failures.md`,
  `runbooks/storage_capacity.md`, `runbooks/cert_expiry.md`), snapshot cleanup
  (`runbooks/snapshot_hygiene.md`) and guest removal
  (`runbooks/decommission_guest.md`).
- Proximo notes re-measured on 0.56.0.

## What was new in 1.5.0

- Updated for Proximo 0.45+, which replaced its per-task tools with a few
  tools that take a raw API path: new setup, the API paths for common work,
  and every gotcha re-measured on PVE 9.2.2 with Proximo 0.46.2.
- A restore through the raw API keeps the original's MAC address and SMBIOS
  UUID unless the call passes `unique=1`. The skill now says when to pass it
  (a copy) and when not to (rebuilding a lost guest in place).
- `templates/proximo-token-setup.sh` makes the read/write token pair that
  `proximo arm` and `proximo disarm` swap between. It grants what a clone from
  a template needs (Proximo's own `mint --write` recipe gets 403 on
  `VM.Clone`), keeps both tokens able to see their pools, refuses a
  `privsep=0` token, re-runs cleanly, and its undo steps remove the tokens
  before the user so no ACL lines are left behind.

## What was new in 1.4.0

- Works alongside a Proxmox MCP server. Proximo was set up and tested live:
  setup steps, tool map, and the gotchas found through it.
- `templates/proximo-token-setup.sh`: a token that reads everything and can
  change only its own pool, measured end to end (a clone outside the pool
  gets 403).

## What was new in 1.3.0

- Backups: what each check really catches (`vma verify` misses corrupted
  data), and a restore test that cannot clash with the original's IP.
- Mode B rehearsed end to end: stock PVE 9 has no sudo, the IP lock belongs
  on the key, and the setup steps now work in order.
- Fixed `vm-from-iso.sh`, `lxc-from-template.sh` and the firewall commands,
  all of which failed on a stock PVE 9 host.
- New pitfalls: OpenSSH's failed-login penalties, thin-pool overcommit.

## What was new in 1.2.0

- Tested API helpers in `scripts/pve-api.sh`: task waits that fail loudly and
  time out, and guest-agent IP polling.
- A pool-scoped least-privilege token recipe, with the PVE 9 privilege changes.
- Operating rules: survey first, own a VMID range, read the API schema from
  the host, wait for every task.
- Cloud-init lessons from a 16-distro template matrix (`ciupgrade`, disk size,
  guest agent per distro, password login, EOL mirrors, linked clones).
- Dead-man revert timer for host network changes.
- Fixes to scripts and references that were wrong; see `CHANGELOG.md`.

## What it doesn't do

- Run destructive disk operations as root (mkfs, dd, parted) — those are
  reserved for the human, with the agent giving the exact commands.
- Manage sudoers itself — the user installs the scoped sudoers file
  from `templates/zen-agent-sudoers`.
- Bypass the agent's own safety policy — even sudoer-allowed commands
  like `qm destroy` still require explicit user confirmation.

## Install

### Easiest: clone and run install.sh

```bash
git clone https://github.com/kevwillow/proxmox-manager-agent-skill.git
cd proxmox-manager-agent-skill
./install.sh                # installs for all 6 agents
# or
./install.sh --agent hermes # installs to Hermes only
```

### Tell the agent to do it

Just paste the GitHub URL into a chat with any of the supported agents
and say "install this skill." The agent can clone the repo and run
`./install.sh --agent <name>` itself.

```
"Install this skill for Hermes: https://github.com/kevwillow/proxmox-manager-agent-skill"
```

### Manual install

Copy `SKILL.md` and the `references/`, `scripts/`, `templates/`, `runbooks/`
directories into the right place for your agent:

| Agent | Path |
|---|---|
| Hermes | `~/.hermes/skills/proxmox-manager-agent/` |
| Claude Code | `~/.claude/skills/proxmox-manager-agent/` |
| Codex CLI | `~/.codex/skills/proxmox-manager-agent/` |
| OpenCode | `~/.config/opencode/skills/proxmox-manager-agent/` |
| OpenClaw | `~/.openclaw/workspace/skills/proxmox-manager-agent/` |
| Cursor | `~/.cursor/skills/proxmox-manager-agent/` |

```bash
# Example for Hermes
mkdir -p ~/.hermes/skills/proxmox-manager-agent &&
cp SKILL.md ~/.hermes/skills/proxmox-manager-agent/ &&
cp -r references scripts templates runbooks ~/.hermes/skills/proxmox-manager-agent/ &&
chmod +x ~/.hermes/skills/proxmox-manager-agent/scripts/*.sh

# Example for OpenClaw (note the workspace, not ~/.openclaw/skills/)
mkdir -p ~/.openclaw/workspace/skills/proxmox-manager-agent &&
cp SKILL.md ~/.openclaw/workspace/skills/proxmox-manager-agent/ &&
cp -r references scripts templates runbooks ~/.openclaw/workspace/skills/proxmox-manager-agent/ &&
chmod +x ~/.openclaw/workspace/skills/proxmox-manager-agent/scripts/*.sh

# Example for Cursor
mkdir -p ~/.cursor/skills/proxmox-manager-agent &&
cp SKILL.md ~/.cursor/skills/proxmox-manager-agent/ &&
cp -r references scripts templates runbooks ~/.cursor/skills/proxmox-manager-agent/ &&
chmod +x ~/.cursor/skills/proxmox-manager-agent/scripts/*.sh
```

Verify OpenClaw picked it up: `openclaw skills list | grep proxmox`.

## Usage

After install, the agent picks up the skill automatically. Ask things like:

- "What's running on my Proxmox host?"
- "Create an Ubuntu 24.04 VM with 4 cores and 8GB of RAM."
- "Upload this ISO to the Proxmox ISO storage."
- "Snapshot VM 100 before I upgrade it."
- "Add a firewall rule to allow HTTPS from the LAN to VM 100."
- "Migrate VM 100 to the other node."
- "Show me a storage summary."

The agent will:
1. Survey the host read-only: version, nodes, guests, storage.
2. Check its access works (API token or SSH, depending on the mode).
3. Run the API call or `qm`, `pct`, `pvesh`, `pvesm` command, and wait for
   the task to finish.
4. Verify the result took effect.
5. Ask before anything irreversible, and tell you what it did.

## Prerequisites

For Mode A or A-narrow, follow *Access modes* in `SKILL.md`. For Mode B, set
up scoped SSH access from the agent's host to your Proxmox host. That setup
is one-time per host:

Rehearsed end to end on Debian 13, the base of PVE 9.

1. **Install sudo on the Proxmox host** (stock PVE 9 does not ship it):
   ```bash
   # As root on the Proxmox host
   apt install sudo
   ```

2. **Generate a keypair on the AGENT's host:**
   ```bash
   # On the agent's host (where the AI runs)
   ssh-keygen -t ed25519 -f ~/.ssh/zen-agent-proxmox \
       -C "zen-agent@$(hostname) ($(date +%Y-%m-%d))" -N ""
   ```

3. **Create the user and install the sudoers file** (on the Proxmox host as
   root; the script creates `zen-agent` with a locked password):
   ```bash
   D=$(ssh root@<proxmox-host> 'mktemp -d') && [ -n "$D" ] &&
   scp templates/zen-agent-sudoers templates/install-sudoers.sh "root@<proxmox-host>:$D/" &&
   ssh root@<proxmox-host> "bash $D/install-sudoers.sh"
   ```

4. **Install the public key, locked to the agent's source IP.** The account
   has no password, so `ssh-copy-id` cannot work; root writes the key. Use the
   agent's address as the Proxmox host sees it (`echo $SSH_CLIENT` in any SSH
   session from the agent host shows it).
   ```bash
   # As root on the Proxmox host; paste the contents of zen-agent-proxmox.pub
   install -d -m 700 -o zen-agent -g zen-agent /home/zen-agent/.ssh &&
   printf 'from="<agent-ip>",restrict,pty %s\n' '<public key line>' > /home/zen-agent/.ssh/authorized_keys &&
   chown zen-agent: /home/zen-agent/.ssh/authorized_keys &&
   chmod 600 /home/zen-agent/.ssh/authorized_keys
   ```
   `restrict` turns off forwarding for this key and `pty` keeps a terminal.

5. **Install the sshd Match block** (key-only auth, no forwarding):
   ```bash
   # Refuses to replace an existing drop-in, and takes the new one out if sshd rejects it.
   D=$(ssh root@<proxmox-host> 'mktemp -d') && [ -n "$D" ] &&
   scp templates/99-zen-agent-sshd.conf "root@<proxmox-host>:$D/" &&
   ssh root@<proxmox-host> "C=/etc/ssh/sshd_config.d/99-zen-agent-sshd.conf; test ! -e \$C &&
     install -m 644 $D/99-zen-agent-sshd.conf \$C &&
     { sshd -t && systemctl reload ssh || { rm \$C; exit 1; }; }"
   ```

6. **Final verification:**
   ```bash
   # From the agent's host
   ssh -o IdentitiesOnly=yes -i ~/.ssh/zen-agent-proxmox zen-agent@<proxmox-host> 'sudo -n qm list'
   ```
   Should print the VM list with no password prompt. If SSH starts
   resetting connections after a failed attempt, wait a minute: OpenSSH
   temporarily blocks IPs that fail to authenticate (SKILL.md pitfall #24).

After that, the agent has all the access it needs. The agent's own
safety policy will refuse destructive commands without explicit
confirmation.

## Files

```
proxmox-manager-agent-skill/
├── SKILL.md                    The skill (loadable by any agent)
├── README.md                   This file
├── LICENSE                     MIT
├── CHANGELOG.md                Release history
├── CONTRIBUTING.md             How to contribute
├── install.sh                  Multi-agent installer
├── references/
│   ├── storage-layouts.md      dir vs lvmthin vs zfs
│   ├── iso-workflow.md         Ventoy USB to Proxmox ISO storage
│   ├── vm-creation-cheatsheet.md  Ubuntu/Debian/cloud-init/Windows recipes
│   ├── firewall-basics.md      pve-firewall cluster/node/VM hierarchy
│   ├── proxmox-api-token.md    API tokens, pool-scoped least privilege
│   ├── mcp-servers.md          Proximo MCP: setup, tool map, measured gotchas
│   └── cluster.md              multi-node, HA rules, live migration
├── scripts/
│   ├── pve-api.sh              Sourceable API helpers: pve_api, pve_wait, pve_task, pve_vm_ip, pve_isolate_copy
│   ├── vm-from-iso.sh          Wrapper around qm create
│   ├── lxc-from-template.sh    Wrapper around pct create
│   ├── iso-import.sh           Ventoy USB → Proxmox ISO with size guard
│   ├── add-nvme-storage.sh     Full wipe→partition→format→mount→pvesm pipeline
│   ├── proxmox-status.sh       One-shot node health snapshot
│   └── cluster-info.sh         Multi-node cluster summary
├── templates/
│   ├── zen-agent-sudoers       Drop-in /etc/sudoers.d/zen-agent
│   ├── 99-zen-agent-sshd.conf  Drop-in sshd Match block
│   ├── install-sudoers.sh      Install + validate the sudoers file
│   └── proximo-token-setup.sh  Read + pool-scoped write tokens for an MCP server
├── runbooks/                   Proximo operator runbooks
│   ├── backup_coverage.md      Which guests have no recent backup (read-only)
│   ├── backup_failures.md      Recent backups that failed or warned (read-only)
│   ├── cert_expiry.md          When node certificates expire (read-only)
│   ├── clone_dev_vm.md         Build a dev VM from a cloud-init template
│   ├── ct_restore_test.md      Prove a container backup by restoring a copy
│   ├── decommission_guest.md   Remove a guest for good
│   ├── load_watch.md           Watch a guest and its node under load (read-only)
│   ├── redteam_lab.md          Build a sealed red-team lab from templates
│   ├── restore_test.md         Prove a VM backup by restoring a copy
│   ├── snapshot_change.md      Change a VM with a snapshot to fall back on
│   ├── snapshot_hygiene.md     Find old and leftover snapshots
│   ├── storage_capacity.md     Storage nearly full or overcommitted (read-only)
│   └── update_check.md         Whether a node can get updates (read-only)
└── tests/
    ├── checks.test.sh          Offline test: a failed check never reads as success
    └── pve-api.test.sh         Offline test for scripts/pve-api.sh
```

## Safety model

The skill layers its safety model:

1. **Credential scope.** A pool-scoped token (Mode A-narrow) is the only
   layer that actually contains a leaked credential. The admin token and the
   sudoers allowlist are both root-equivalent.
2. **Agent soft-blocklist** (an instruction, not a control). For irreversible actions like `qm destroy`,
   `qm stop` or a rollback, the agent asks the user first, whatever its
   rights allow.
3. **Hard agent blocklist** (an instruction to the agent, like the soft one:
   nothing on the host enforces it). The agent never runs `mkfs`, `dd` or `fdisk`
   itself. It identifies drives by serial, gives the user the exact command,
   and verifies the result. The API's disk-wiping calls get the same
   confirmation.
4. **Ownership.** The agent works in its own VMID range and leaves guests
   marked `protection=1` or `keep` alone.
5. **Audit trail.** API calls are logged in `/var/log/pveproxy/access.log`
   and every task carries the token ID. In Mode B, every sudo invocation is
   logged with input and output capture.

## Contributing

See CONTRIBUTING.md. Bug reports, ideas and PRs welcome as GitHub issues and
pull requests. Report a security problem privately: see SECURITY.md.

## License

MIT. See LICENSE.
