# Using a Proxmox MCP server with this skill

Read this when the session has a Proxmox MCP server connected, or when the
user asks to set one up. The MCP server makes the API calls; this skill still
supplies the rules (survey first, own a VMID range, confirm anything
irreversible) and the pitfalls.

These notes and the runbooks are for **Proximo 0.60.0 or later**. That release
renamed the commands and tools, moved the connection settings into a sites file
and changed the runbook header, so neither works on 0.59 or older. For 0.58 or
0.59, use this skill's 1.6.4 release.

What was measured, and where:

- **Proximo 0.60.0, on 2027-01-01, against a stand-in API and a stand-in ssh,
  not a PVE host:** the install, config, `doctor`, registration and arming steps
  below, the tools, the exit codes, and how a hidden backup list looks.
- **A single PVE 9.2 host, on 2027-01-01, with 0.60.0:** `doctor` with the node
  certificate pinned, what comes back when a token may not see a backup, a disk
  or a guest, and 12 of the 13 runbooks followed by a script on throwaway guests
  (restores, clones, snapshots, deletes). `redteam_lab` was not.
- **A PVE 9.2.2 host, on 2026-11-22, with Proximo 0.56.0:** the rest of how PVE
  behaves (restore identity, clone rights, the pool fence).
- `templates/proximo-token-setup.sh` last ran on a host on 2026-10-23, and
  ProxmoxMCP-Plus was last looked at in October 2026.

## Choosing one

| | Proximo | ProxmoxMCP-Plus |
|---|---|---|
| Repo | github.com/john-broadway/proximo (AGPL-3.0-or-later) | github.com/RekklesNA/ProxmoxMCP-Plus (MIT) |
| Before a change | Every mutation can be planned first; the MCP tool only plans unless `confirm=true` | Optional static approval token |
| Write access | A read token by default; `proximo-shell arm` is a login by the user (a two-hour ticket), `proximo-shell disarm` serves the read token again | One token |
| Audit | Keyed, hash-chained ledger; `proximo_ledger_verify` checks it | Job history in SQLite |
| Coverage | Every published PVE, PBS, PMG and PDM API path, behind six tools (a few, such as logins, are always refused) | VM/LXC lifecycle, snapshots, backup/restore, jobs, logs (54 tools on 2026-10-08) |
| Self-signed PVE certificate | Pins the node certificate (`ca_bundle`) or `fingerprint` | TLS on/off only |

Both were active in October 2026. Proximo was chosen here for its plan-first
design, its read/write token split and its coverage. It has one maintainer and
changes fast (0.46.2 in October to 0.60.0 on 1 January, with breaking changes):
pin a version and re-check this file after upgrading. Report defects upstream as
issues; its CONTRIBUTING asks for an issue before anything non-trivial.

## Setting up Proximo

1. **Install, pinned, on the agent's machine** (not on the PVE host; it talks
   to the API on port 8006). It needs Python 3.13 or later. Check that PyPI's
   provenance names the project's own release workflow before installing:

   ```bash
   P=$(curl -sS --fail --max-time 30 -H 'Accept: application/vnd.pypi.integrity.v1+json' \
     https://pypi.org/integrity/proximo-proxmox/<version>/proximo_proxmox-<version>-py3-none-any.whl/provenance) &&
     jq -es 'length == 1 and ([.[0].attestation_bundles[].publisher | "\(.repository) \(.workflow)"] | unique) == ["john-broadway/proximo release-pypi.yml"]' <<<"$P" &&
     uv tool install 'proximo-proxmox[mcp-stdio]==<version>'
   ```

   It prints `true` and installs only for `john-broadway/proximo release-pypi.yml`.
   That checks who published the version, not the bytes `uv` then downloads.
   Without `[mcp-stdio]` the shell commands work but the MCP server won't start.

2. **Mint the two tokens on the PVE host** (the user runs it as root):
   `templates/proximo-token-setup.sh`. It makes `proximo@pve!read`
   (`PVEAuditor` on `/`) and `proximo@pve!write` (full control only of guests
   in pool `agent`, clone rights on a `templates` pool, disk space on the VM
   and backup storages, `SDN.Use` on the bridge). Secrets go straight to
   mode-600 files and are never printed. Use it instead of
   `proximo-shell mint pve --write --scope /pool/agent`, whose write token cannot
   clone a template (see *Gotchas*). The user copies both files to the agent's
   machine, then deletes them on the host:

   ```bash
   mkdir -p -m 700 ~/.config/proximo
   scp root@<host>:/root/proximo-read.token ~/.config/proximo/pve-read.token
   scp root@<host>:/root/proximo-write.token ~/.config/proximo/pve-write.token
   chmod 600 ~/.config/proximo/pve-read.token ~/.config/proximo/pve-write.token
   ```

3. **Pin the node certificate and write the config** (no secrets in it):

   ```bash
   scp root@<host>:/etc/pve/local/pve-ssl.pem ~/.config/proximo/pve-node.pem
   install -m 600 ~/.config/proximo/pve-read.token ~/.config/proximo/pve.served
   cat > ~/.config/proximo/sites.toml <<'EOF'
   [sites.home.main]
   product = "pve"
   base_url = "https://<host>:8006/api2/json"
   token_path = "<home>/.config/proximo/pve.served"
   readonly_source = "<home>/.config/proximo/pve-read.token"
   arm_source = "<home>/.config/proximo/pve-write.token"
   verify_tls = true
   ca_bundle = "<home>/.config/proximo/pve-node.pem"
   EOF
   echo 'PROXIMO_SITES=<home>/.config/proximo/sites.toml' > ~/.config/proximo/proximo.env
   chmod 600 ~/.config/proximo/sites.toml ~/.config/proximo/proximo.env
   ```

   `home` and `main` are names you pick: a site, and one Proxmox in it. With
   only one in the file, no call has to name it. `token_path` is the file
   Proximo reads: `arm` writes the user's login ticket into it and `disarm`
   writes the read token back. `arm_source` is for an unattended job that is
   served the write token by configuration. Compare the pinned certificate's
   fingerprint with the live one (`openssl s_client ... | openssl x509
   -fingerprint -sha256`) before trusting it. Every Proximo command loads
   `proximo.env` itself, so the MCP client entry needs no `env` block.

   Coming from 0.59: a connection setting left over from the old `proximo.env`
   stops the MCP server and every call with exit 3, and the message names the
   sites-file field that replaced it. `proximo-shell doctor` still runs and lists
   them under `retired`.

4. **Prove the boundary before any model sees it:** `proximo-shell doctor`.
   Under your site, expect `"usable": true`, PVE's version under `reach`, and
   `"arm": {"armed": false, "enforced": true, ...}`. The ledger should say
   `"chain": "ok"`.

5. **Register it.** Claude Code: `claude mcp add --scope user proximo -- <path-to>/proximo-mcp-stdio`.
   Tools appear only in a NEW session. Proximo reads its settings when it
   starts, so reconnect it after you change `proximo.env`.

6. **Arming is the user's act.** The agent works disarmed (read-only). When a
   change is needed, the user runs `proximo-shell arm --user proximo@pve` in
   their own terminal, and `proximo-shell disarm` after. A ticket carries that
   login's own rights, so a root login is not limited to the pool. The setup
   script's user has no password, so set one first, as root on the host:
   `pveum passwd proximo@pve` (not run here).
   Planning works disarmed (the plan says `"allowed": false, "needs": "arm"`);
   a `confirm=true` call is refused until the user arms.

Optional hardening Proximo leaves off: `PROXIMO_CONSENT_DIR` (single-use
approval files only the user can write), `PROXIMO_CONTAIN_TRIP_PATH` (kill
switch) and `PROXIMO_RATE_MAX` (mutations per window). `proximo-shell doctor`
lists the ones you haven't set under `flags`.

## Calling tools

| Tool | Use |
|---|---|
| `proximo_find` | Plain words to an API path ("clone vm", "guest status") |
| `proximo_plan` | What a call would do and the path's published parameters. Changes nothing |
| `proximo_read` | A GET, answered whole. `fields=a,b` keeps only those keys. A file download is saved on this machine, not shown |
| `proximo_call` | A POST, PUT or DELETE. Plans only unless `confirm=true`; then runs armed and waits on the task. `method=undo` restores a captured record |
| `proximo_ledger_entries`, `proximo_ledger_verify` | Read and check the ledger |

API parameters go in `args` on `proximo_plan`, `proximo_call` and
`proximo_read`. Measured over MCP on a PVE host (with 0.56.0): a `proximo_call`
without `confirm` returned `"status": "plan"` and created nothing; with
`confirm=true` a clone, backup,
`unique=1` restore, backup delete and two guest deletes each returned
`exitstatus: OK`, and the ledger check returned `ok`.

Common paths (node name is case-sensitive):

| Workflow | Method and path |
|---|---|
| What exists | `GET /cluster/resources` (`type=vm`) |
| Clone a template | `POST /nodes/<node>/qemu/<template>/clone` (`newid`, `name`, `pool=agent`) |
| Power | `POST /nodes/<node>/qemu/<vmid>/status/start` (or `stop`, `shutdown`, `reboot`) |
| Snapshot | `POST /nodes/<node>/qemu/<vmid>/snapshot` (`snapname`) |
| Back up | `POST /nodes/<node>/vzdump` (`vmid`, `storage`, `mode=snapshot`, `compress=zstd`) |
| List backups | `GET /nodes/<node>/storage/<storage>/content` (`content=backup`) |
| Restore | `POST /nodes/<node>/qemu` (`vmid`, `archive`, `pool=agent`, `storage`, **`unique=1`** for a copy) |
| Delete a backup | `DELETE /nodes/<node>/storage/<storage>/content/<volid with / as %2F>` |
| Delete a guest | `DELETE /nodes/<node>/qemu/<vmid>` (`purge=1`) |

The same engine runs from a shell: `proximo-shell GET /cluster/resources`.
A mutation there runs only with `--confirm`; without it the plan is printed.
If the plan is allowed, that exits 3 and an explicit `--plan` exits 0. If Proximo
refuses it, both exit 2 and the plan still prints; disarmed, it says
`"needs": "arm"`. A wrong parameter name exits 3 instead, and the plan says
`"needs": "arguments"`. Read `--plan` first, then repeat the call with `--confirm`.

## Running the runbooks

For a restore test follow `runbooks/restore_test.md` (a container:
`runbooks/ct_restore_test.md`), for a change to a VM `runbooks/snapshot_change.md`,
for a new dev VM `runbooks/clone_dev_vm.md`, and to remove a guest
`runbooks/decommission_guest.md`. Read-only checks: `backup_coverage.md`,
`backup_failures.md`, `storage_capacity.md`, `cert_expiry.md`,
`snapshot_hygiene.md` and `update_check.md`, all in `runbooks/`.
`runbooks/redteam_lab.md` builds a sealed lab and `runbooks/load_watch.md` watches
a load test. To have Proximo serve them as prompts, set `PROXIMO_RUNBOOKS_DIR` to
that folder in `proximo.env`; `proximo-shell runbook list` shows what it found.

The read token is enough for most of the read-only ones. The rest need more, and
all of it is the user's to open and close. The `PROXIMO_*` lines go in
`proximo.env`. **Reconnect the MCP server after opening a lane, and again after
closing it:** it reads them only when it starts, so a lane you closed in the file
stays open until then.

| Runbook | Also needs |
|---|---|
| Any that changes something | The user arms |
| `backup_coverage`, `decommission_guest`, `restore_test`, `ct_restore_test` | A token that can see backups (*Gotchas*). Without one they report unknown or stop |
| `storage_capacity` | `Datastore.Allocate` on a thin storage to rule out overcommit. Without it, that part stays unknown |
| `restore_test`, `clone_dev_vm`, and `snapshot_change` when a file is the proof | The guest agent lane: `PROXIMO_ENABLE_AGENT=1`, and the VMID in `PROXIMO_AGENT_ALLOWLIST` |
| `ct_restore_test` | The container lane: `PROXIMO_ENABLE_EXEC=1`, the VMID in `PROXIMO_CT_ALLOWLIST`, and the node's ssh destination in the sites file (`[sites.home.main.nodes]`, then `<node> = "<ssh alias>"`). That login runs `pct exec` with no prompt, so in practice it's root with a key |

A guest's address is in `GET .../qemu/<vmid>/agent/network-get-interfaces`, once
the guest agent lane is open for it. Until then the read is refused: take a DHCP
address from the DHCP server, or give the guest a static one.

## Gotchas (measured)

- **Restore copies the original's identity unless you pass `unique=1`.** A
  QEMU restore without it came back with the original's MAC address and SMBIOS
  UUID; with `unique=1` both were new. The restore plan has a note about it. Use it
  for any copy that may run beside its original; leave it off only to rebuild a
  lost guest in place, where the old MAC (DHCP reservations, licences) is
  wanted. Even
  with `unique=1` the disk is copied as-is, including `/etc/machine-id`, so a
  copy started next to its original can still get the original's DHCP lease.
  For a test restore, also set `link_down=1` on every NIC, from the copy's own
  values, and clear `onboot` and `protection` (`runbooks/restore_test.md`).
  (Proximo 0.44.2 fixed this in its old `pve_restore` tool; that tool was
  removed in 0.45.0.)
- **The read token does not see backups, and the answer looks like there are
  none.** PVE lists a backup only to a token holding `Datastore.AllocateSpace` on
  the storage and `VM.Backup` on its guest (or `Datastore.Allocate` on the
  storage). Without them PVE answers 200 and an empty list. The storage right
  alone isn't enough: on a real host, a token that had it but not `VM.Backup`
  got an empty list from a storage that held a backup. Proximo 0.59 refused some
  of those empty lists; 0.60.0 passes them all on with no warning. Disks are
  hidden the same way, by `VM.Config.Disk` on the guest. So before you say a
  guest has no backup, read `GET /access/permissions` with
  `path=/storage/<storage>`, then with `path=/vms/<vmid>`. **A right that's listed
  counts, even with a 0 beside it.** The number says whether the right passes
  down to the paths below, and a right that comes through a pool shows as 0. On a
  real host a token that did see a guest's backup showed `"VM.Backup": 0` for
  that guest. On a parent path such as `/vms` the number matters: it has to be 1
  to cover the guests. Ways to see backups:
  - Armed, the setup script's user and write token hold both rights for guests
    in pool `agent`.
  - The user lists them as root on the node: `pvesm list <storage> --content backup`.
  - Grant both rights to the read token and its user (Proximo's SETUP.md,
    *Seeing backups*, has the commands). **The same two rights let that token
    delete those backups** and make new ones: PVE's API schema says so (not
    tried here). Proximo still refuses while disarmed, but PVE no longer stops
    anyone else who gets hold of the token file. Grant it per guest, not on
    `/vms`, and only if you accept that.
- **A token from `proximo-shell mint pve --write --scope /pool/<name>` cannot
  clone a template kept outside the pool.** Its rights to change anything stop at
  that pool; a clone of a template outside it returned
  `403 Permission check failed (/vms/<template>, VM.Clone)`. Cloning also needs
  disk space on the target storage and `SDN.Use` on the bridge.
  `templates/proximo-token-setup.sh` grants all three.
- **A narrower grant hides the pool from both tokens.** A grant on a deeper
  path replaces the inherited one for that principal. With `PVEVMAdmin` on
  `/pool/agent` for the user, the read token's rights there (an intersection
  with the user) shrank to `VM.Audit` and `VM.GuestAgent.Audit`, and
  `GET /pools/agent` returned `403 ... (/pool/agent, Pool.Audit)`. The write
  token, holding `PVEVMAdmin` there itself, lacked `Pool.Audit` too. The setup
  script also gives the user and the write token `PVEAuditor` on each narrower
  path, which adds audit rights only.
- **The pool fence holds.** Cloning into `pool=agent` worked; cloning without
  a pool returned HTTP 403.
- **Proximo waits on tasks now.** `proximo_call` with `confirm=true` (and
  `proximo-shell`, 60 s by default, `--wait` up to 600) returns only after the
  task ends, with `exitstatus`. Check `timed_out`: a task that outlives the
  wait is still running.
- **Delete backups before their guest.** Once the guest was destroyed, the
  write token could no longer see its backup at all (an empty listing), and a
  delete was refused because Proximo could not read the record first. Only
  root could remove it.
- **A volume id goes in the path with `/` as `%2F`**
  (`<storage>:backup%2Fvzdump-...`); a literal `/` is refused as an unknown path.
- **Deleting the token user leaves ACL lines behind.** `pveum user delete`
  with tokens still present left their ACL lines in `/etc/pve/user.cfg` (PVE
  logs `ignore invalid acl token`), and their secrets stayed in
  `/etc/pve/priv/token.cfg`. Remove the tokens first, then the user.
- **`proximo-shell`'s exit code says how the work ended.**

  | Exit | Meaning |
  |---|---|
  | 0 | It worked: a read, a change, an allowed `--plan`, or a task submitted with `--wait 0` |
  | 2 | Refused by Proximo |
  | 3 | The caller's mistake, or an allowed change given neither `--confirm` nor `--plan` |
  | 4 | PVE answered with an error, or could not be reached |
  | 5 | It ran and failed: a failed task, or a command in a guest that exited non-zero |
  | 6 | Not known to have finished: the wait ran out, the status could not be read, the connection dropped after a change was sent, or a container command exited 255 (ssh uses 255 too) |

  After a 2, a 4 or a 6, read stderr and look at the target before you send a
  change again: it may have run, or may still be running. A completed
  read exits 0 whatever it found, except a task-status read with `--wait`, which
  exits the way the task did.
  Over MCP there is no exit code. Read the JSON: success is `task.succeeded` true
  for a task, `exec.exited` true with `exitcode` 0 for a VM command,
  `data.returncode` 0 for a container command.
- **A good plan doesn't mean good values.** A parameter name PVE doesn't publish
  exits 3, even with `--plan`. A wrong value passes the plan, and PVE refuses it
  when you send it (exit 4). Check values against `published_parameters` in the plan.
- **Answers are whole.** A guest's config, its address list, a command's output
  and `agent/file-read` all come back uncut (measured: 50,000 characters of
  command output). A key that holds a credential, such as `cipassword`, is left
  out, and the answer names it under `withheld`. The guest agent can also cut a
  command's output itself; `out-truncated` in the answer says so.
- **`fields=` lists what it didn't find.** PVE leaves out a key that isn't set.
  A name no row has comes back under `fields_absent`, and the read is refused
  (exit 2) only when none of the names are there. An empty list is answered as `[]`.
- **Write a command as a JSON list from the shell.**
  `'command=["/usr/bin/id","-u"]'` works for a VM (`POST .../qemu/<vmid>/agent/exec`)
  and for a container (`POST .../lxc/<vmid>/exec`). A bare `command=id` is refused
  for a container (exit 3). A repeated `key=value` is sent as a list where the
  parameter is a list, and refused everywhere else (exit 3). Over MCP, both take a list.
