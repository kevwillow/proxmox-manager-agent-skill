# Changelog

## 1.7.1 (2027-01-02)

- **The signed files are back on releases.** 1.7.0 went out without its tarball,
  checksum and build attestation. GitHub locks this repo's releases once they're
  published, and `release.yml` only added the files after that. It now makes a
  draft with the files in it when a version tag is pushed, and a person publishes
  the draft. No change to the skill, the scripts or the runbooks.

## 1.7.0 (2027-01-02)

- **Four runbook fixes from live tests on Proximo 0.60.0.** A script followed 12
  of the 13 runbooks on a real, single-node PVE 9.2 host, and four things in the
  text needed fixing:
  - **A right listed as 0 still counts for that guest or storage.**
    `GET /access/permissions` puts a number beside each right, and a right that
    comes through a pool shows as 0. That looks like "no", and our own test script
    read it that way. `backup_coverage`, `decommission_guest`, `storage_capacity`
    and `references/mcp-servers.md` now say so.
  - **Every runbook that runs a task now asks for `wait=600`.** Proximo stops
    waiting after 60 seconds unless told, and the runbooks stop on a timeout. So a
    slow restore or shutdown would end the runbook while Proxmox carried on.
  - **`ct_restore_test` works on a container with no network card.** It told the
    agent to read the network and mount point settings by name. With none to name,
    Proximo refuses the read, and the runbook says to stop on a failed read.
  - **`snapshot_hygiene` says when its guest list may be short.** A token without
    audit rights on `/` got 4 of 31 guests, with no error.

  After the fixes, an AI agent followed `backup_coverage`, `restore_test`,
  `ct_restore_test` and `decommission_guest` on that host on its own. Root checked
  that the right guests were gone and their backups were still there. A few words
  in `backup_coverage` changed after that.

  Not tried on 0.60.0: `redteam_lab`, anything on a cluster, and an agent on a
  container with no network card (a script did that one). Known and not fixed: a
  restore test that stops before step 5 leaves the copy behind, powered off but
  with its network card still connected.

- **The runbooks and Proximo notes now need Proximo 0.60.0 or later.** That
  release refuses a runbook that says `plane: pve`, so none of ours loaded on it.
  0.59 refuses the new `product: pve`, so one file can't serve both. If you're
  on Proximo 0.58 or 0.59, stay on release 1.6.4 of this skill.
  - **An empty backup list no longer counts as "no backup".** Proxmox answers
    with an empty list when a token may not see the backups, and Proximo 0.60.0
    passes that on with no warning. `backup_coverage` now calls those guests
    unknown, `decommission_guest` counts the list as unread, and both restore
    tests stop and say it may be hidden.
  - `storage_capacity` had the same hole with disks. Without the right to see
    them all, it now gives overcommit as a minimum.
  - `references/mcp-servers.md` has the new setup (the `[mcp-stdio]` extra, the
    sites file, `proximo-shell`, `proximo-mcp-stdio`), the new tool names and exit
    codes, and a table of what each runbook needs. It now makes the config folder
    and names the token files, which the old steps left out. It also warns that
    the two rights that let a token see backups let it delete them too.
  - `templates/proximo-token-setup.sh` changes in its comments only.

  Checked on 0.60.0 against a stand-in API: the new setup, the exit codes and
  loading all 13 runbooks. Checked on a real PVE 9.2 host, reads only: `doctor`
  and the hidden backup and disk lists. The live runbook tests came after this
  change; see the entry above.

- **Proximo notes brought up to 0.59.0.** `references/mcp-servers.md` still
  described 0.56.0, and four of its notes were wrong. Three had gone out of
  date; the `--plan` one was wrong on 0.56.0 too:
  - It said a failed task, a wait that ran out and a failed command in a guest
    all exit 0. From 0.57 they exit 5 or 6, and the note now lists every code.
  - It said an explicit `--plan` exits 0. That holds only when the plan is
    allowed; refused, as it is while disarmed, it exits 2 and still prints.
  - It warned that long answers are cut and told the user to raise
    `PROXIMO_RAW_MAX_BYTES`. From 0.58 answers are whole and nothing reads that
    setting.
  - It said a VM command from the shell takes only a program. From 0.59 it takes
    arguments, and the note gives one form that works for VMs and containers.

  Each was run on 0.56.0, 0.57.0, 0.57.1, 0.58.0 and 0.59.0 against a stand-in API and a
  stand-in ssh, not a PVE host. `tests/checks.test.sh` holds the new wording.
  Nothing under `scripts/` or `runbooks/` changed.

- **The one-time Mode A setup and the sudoers allowlist move out of `SKILL.md`.**
  The bootstrap (pin the certificate, create the agent user and token, install
  the root SSH key) is now `references/mode-a-bootstrap.md`, and the sudoers
  whitelist is `references/sudoers-allowlist.md`, both moved word for word.
  `SKILL.md` keeps every rule of the bootstrap as a short list and tells the
  agent to follow the file step by step. A few path names in prose (the
  architecture box, a `visudo` hint, an `rm -rf /` table row) are reworded
  without changing what they say. Three command blocks change a little. The
  cloud-init template recipe reads the public key from a file named in
  `PUBFILE` (the agent asks the user which) instead of assuming one default
  key file, and stops before creating anything if it is unset. The network
  revert block sets `RH=/root` and uses `$RH/` for its backup and marker
  paths, which the host receives unchanged. The container example's
  `--ssh-public-keys` takes a placeholder for a file on the host. The tests that
  run the bootstrap's blocks now read them from the new file, and a new test
  covers an unset `PUBFILE`. No change to any script or runbook.

- **Repository hygiene for OpenSSF Scorecard.** A `SECURITY.md` (private
  advisory first, what counts, what goes upstream), Dependabot for the pinned
  Actions, a CodeQL workflow over the workflow files (CodeQL has no shell
  support; `shellcheck` in CI still covers the scripts), and a Scorecard
  workflow that publishes the repo's score on each push to `main` and weekly.
  CI's checkouts no longer keep the job token in the git config. No change to
  the skill, the scripts or the runbooks.

- **Signed releases.** `.github/workflows/release.yml` attaches the source
  tarball, its SHA-256 and a signed build-provenance attestation (Sigstore,
  through GitHub's OIDC token) to each published release. Run by hand with a
  tag, it adds them to an older release. `SECURITY.md` says how to verify one.

- **Contributing.** `CONTRIBUTING.md` now states the test policy: every
  change in behaviour comes with a test. The README points at `SECURITY.md`
  for security reports.

## 1.6.4 (2026-12-13)

- **Tests stop when `mktemp` fails.** `tests/checks.test.sh` and
  `tests/pve-api.test.sh` used `mktemp`'s output unchecked, so a failed
  `mktemp` made `$T/bin` into `/bin` and the stubs were written and removed
  there. Both now exit 1 and run nothing.

- **Two new runbooks.**
  - `runbooks/redteam_lab.md`: clone an attack box and targets onto a
    bridge with no ports and no host address, re-point every NIC before the
    first start, snapshot them `clean`, then reset or tear down. Tested on
    nested PVE 9.3.1 and PVE 8.4.21 hosts: 25 of 25 scripted on each, including proof from inside
    the attack box that it reaches its target but not the host, even with an
    address in the host's own subnet; and 7 of 7 with an AI agent following
    it unaided.
  - `runbooks/load_watch.md` (read-only): baseline and peak for a guest and
    its node while the operator runs a load, with PVE 9's pressure fields and
    the tasks that could skew it. Tested on PVE 9.2.32: 16 of 16 scripted
    (a 4-minute load on every vCPU showed as a guest cpu peak of 1.0) and 7
    of 7 with an AI agent. On PVE 8.4.21 the node status has no
    `memory.available`, so the stop rule reads memory as total minus used
    (the same number PVE 9 calls available); 15 of 15 scripted there, with
    no pressure fields, as the runbook expects.
  Both pass Proximo 0.58.0's own runbook check, at 1,800 characters or under,
  and had a cross-model claim check (Codex): three fixes came from it.

- **Runbooks match Proximo 0.58.0.** Proximo 0.58.0 hands every answer whole,
  so the lines that handled a cut answer are gone (the "cut" stops, the
  per-guest fallback reads, and the warning against reading a guest's address
  list). The eleven are now the same text as Proximo's own
  `packaging/runbooks` at v0.58.0. Live-tested on PVE 9.2.32 through Proximo
  0.58.0: 51 of 52. The 52nd was the test's own case expecting a cut
  snapshot list; on 0.58.0 all 61 snapshots came back whole and the runbook
  went on, which is now what that case checks. Use Proximo 0.58.0
  or later with them; on 0.57.x keep 1.6.3's copies.

## 1.6.3 (2026-12-13)

From a Codex cold review, each item checked against the code first:

- **SKILL.md, Mode A bootstrap:** the pin was read over the same unchecked
  connection that then received the root password, so whoever answered on port
  8006 during setup could supply their own key and collect the password. The
  user now reads the pin on the host's own console, and the ticket request sends
  no password unless the saved pin matches it. The pin is saved in that step,
  not after the token.

## 1.6.2 (2026-12-13)

From an audit of 1.6.1, each item checked against the code first:

- **`vm-from-iso.sh`, `lxc-from-template.sh`:** bridge, storage, ISO, template,
  IP and gateway values go into Proxmox's comma-separated option strings, where a
  `,` or `=` adds an option of its own (`--bridge vmbr0,firewall=0` turned the
  firewall off). They must now be plain names or addresses.
- **`iso-import.sh`:** only regular files are copied. A symlink on the stick (an
  untrusted disk) could name a host file, which `cp` would have copied into the
  ISO store.
- **`add-nvme-storage.sh`:** the same storage name given twice is refused before
  anything is written.
- **SKILL.md, `proxmox-status.sh`, `cluster-info.sh`:** scripts are copied into a
  fresh `mktemp -d` folder, not a fixed `/tmp/<name>.sh` another local user could
  plant first. README already did this.

## 1.6.1 (2026-12-12)

Fixes from six blind reviews (2026-12-12). Each finding was checked against the code
before it was fixed, and each new test was seen to fail on the code before its fix.
Not every change has a test: the read-only mount, `.ISO` matching, trailing-`/` strip,
failed-mount clean-up, same-name check on the stick and `df -P` in `iso-import.sh`, `hostname -s` in
`proxmox-status.sh`, and the sshd hint in `install-sudoers.sh` have none, and the
Windows `jq -b` shim is exercised only by the Windows CI job. Two API facts were checked on PVE 9.2.32
(`type=ct` is refused with 400; a task log reports its `total`).

- **`install.sh`:** a default run no longer aborts on a missing OpenClaw workspace
  (it skips it, so Cursor installs); a re-install replaces the old copy whole, so
  removed files go; unknown agent names stop the run before anything is written;
  `$HOME` is passed to Python as an argument, not pasted into its source; a flag
  without a value is a clean error.
- **`pve-api.sh`:** `pve_api` refuses to connect without a host, a `sha256//` pin or
  a token (with `-k`, an empty pin was no TLS check at all), and adds the
  `PVEAPIToken=` prefix when the file lacks it, so `proximo-token-setup.sh`'s files
  work. A failed task's log is read from its end. `pve_isolate_copy` refuses a disk
  that is a host path (`/dev/...`), as `restore_test.md` already did.
- **`proximo-token-setup.sh`:** `WRITE_EXPIRE_HOURS=08` silently made a write token
  that never expired; spaces in `TEMPLATE_IDS` broke the pool add; a failed token
  create left an empty token file, or a token on PVE whose secret was lost. All fixed.
- **`iso-import.sh`:** mounts the stick read-only, finds `.ISO`, refuses to overwrite
  an ISO of the same name, handles a trailing `/` on the target, and cleans up after
  a failed mount.
- **`add-nvme-storage.sh`:** checks the mount prefix and storage names (ext4 labels
  hold 16 bytes), asks for content types instead of always `images,rootdir`.
- **`lxc-from-template.sh`:** no `--password` (it showed in the process list).
  `proxmox-status.sh` uses
  the short host name for the node.
- **SKILL.md:** the soft-blacklist rows for `vzdump --remove 0` and
  `qm snapshot --vmstate 0` were backwards; `pvesm remove --nostart` does not exist;
  `/cluster/resources --type ct` is refused; the root SSH key step had no input and
  would answer a host-key prompt with the password (now the user checks the host
  key's fingerprint before any password is sent); the firewall check accepted any
  rule from the subnet, and the "dead-man revert" it pointed to does not cover the
  firewall (a firewall revert is given); the cloud-init recipe replaced `local`'s
  content types instead of adding to them, and its template now uses an ID in the
  agent's range (8900); `qm monitor` lacked `sudo -n`; pitfall #11 was wrong;
  rollback joins the soft blacklist; the blocklists are called instructions, not
  controls.
- **References:** `pveum user token remove` (not `delete`); firewall group rules live
  at `/cluster/firewall/groups/<group>`; `pvecm addlink` and `corsync` do not exist;
  `pvesr` job IDs are `<vmid>-<n>`, and it replicates ZFS only, not Ceph; a single node needs no `pvecm create`;
  `lvcreate -l` (not `-L`) takes a percentage; disk-creating commands are the user's
  as root, not `sudo -n`.

Second pass, from two more cold reviews of 1.6.0:

- **`templates/zen-agent-sudoers`:** the header no longer implies the list contains
  the agent. It names the rules that give root (`find -exec`, `ip netns exec`,
  `mount`, `qemu-img`, `pct exec` and hookscripts) and points to Mode A-narrow for
  real containment. The rules themselves are unchanged.
- **`templates/install-sudoers.sh`:** installs the file with `install -m 0440 -o root
  -g root`, so it is never in place with the wrong mode or owner.
- **`install.sh`:** a run without `--agent` installs only for agents whose home
  folder exists (`~/.hermes`, `~/.codex`, ...), instead of creating folders for
  agents the machine doesn't have. `--agent NAME` still installs regardless.
- **`scripts/add-nvme-storage.sh`:** a storage name already in
  `/etc/pve/storage.cfg` is refused at the prompt, before anything is partitioned
  or written to `/etc/fstab`.
- **`scripts/vm-from-iso.sh`, `scripts/lxc-from-template.sh`:** the VMID/CTID,
  memory, cores and disk size must be positive whole numbers.
  `lxc-from-template.sh` no longer overwrites bash's `HOSTNAME` variable.
- **`scripts/iso-import.sh`:** the free-space check uses `df -P`, so a long device
  name can't wrap the line and shift the columns.
- **`scripts/pve-api.sh`:** on Windows (Git Bash, MSYS2, Cygwin) the helpers call
  `jq -b`, so `-r` output has no stray carriage returns. Found by the new Windows CI.
- **CI:** `.github/workflows/ci.yml` runs shellcheck and both test suites on Linux,
  and both test suites under Git Bash on Windows.

Third pass, from Opus and Sonnet reviews (cold and warm) of the merged fixes:

- **`install.sh`:** OpenClaw's workspace was never read from its config: the
  Python's `'workspace'` closed the shell's single quotes (a regression in this
  release). On Windows it also handed a native Python a Unix-style path it can't
  open, and kept a stray carriage return; both found by the Windows CI. `--agent all` now skips agents the machine lacks, like no `--agent`, and
  `--list` says which ones a default run skips. Finding no agent at all is an error,
  not "Done". A run killed mid-install rolls back: the staging and old copies are
  hidden dot folders, and a trap puts the old copy back, so no second copy of the
  skill is left for an agent to load. `--uninstall` clears any such leftovers.
- **`proximo-token-setup.sh`:** whether a token exists is decided from the user's
  token list. Before, any failed read counted as "absent", so a brief pmxcfs error
  on a re-run could lead the failed-create clean-up to remove a token in use. An
  unreadable list now stops the script before anything is created or removed.
- **`pve-api.sh`:** `pve_isolate_copy` also refuses a passed-through host CD drive
  (`ide2: cdrom`). The Windows `jq -b` shim is used only when that jq accepts `-b`.
- **`lxc-from-template.sh`:** `--help` no longer stops mid-sentence.
- **`install-sudoers.sh`:** the printed sshd step says so when the drop-in already
  exists instead of doing nothing silently, quotes the template path, and no longer
  removes a valid file when only `systemctl reload` fails.
- **Tests:** the sudoers install is checked for `-m 0440 -o root -g root`; the
  create scripts' argument checks, `--password` refusal and `--help` are covered;
  the ISO clash test checks that the clash check is what refused.

## 1.6.0 (2026-11-25)

Measured on PVE 9.2.2 with Proximo 0.56.0, and re-run on PVE 9.2.32 and 8.4.21.
All eleven runbooks were also followed by an AI agent on 9.2.32 and 8.4.21. On PVE 8,
listing pending updates needs `Sys.Modify` on the node, so with an audit-only token
`update_check.md` reports them unread.

- **Multi-node, measured on a two-node PVE 9.2.41 cluster:** the test guests on one
  node, Proximo talking to the other. The scripted suite passed (52/52) and an AI agent
  followed all eleven runbooks clean. `backup_failures` and `backup_coverage` read every
  node, as written; `cert_expiry` and `storage_capacity` were given one node and
  read only that one.
- **The restore test's host-device stop, measured on 9.2.41:** a restore to a new id
  never kept a disk path starting with `/`. With the default, PVE backed up the
  passed-through disk and restored it as a new volume of the same size; with
  `backup=0` the copy had no such disk. The stop stays as a guard. Not run on PVE 8,
  and multi-node not run on PVE 8 or with shared storage, HA or live migration.
- **Wording fixes in nine runbooks from a last proofread,** each with a check that fails on
  the old text: the dev VM clean-up runs only after a failed step; `net0` is checked in the key
  list; the snapshot restart applies only after a rollback; an offline node makes no-backup
  unknown; the update report names repository warnings; `proximo_` snapshots match by prefix;
  the restore copy's stop and delete read as two steps; and two grammar slips. On the final
  text a fresh Claude Code session, with only Proximo's tools, followed all eleven on nested
  PVE 9.3.1. Every check passed after two harness fixes (one check misread the agent's
  "not every backup succeeded", so that report was re-scored; one trial lacked the
  operator's answer for an unreadable storage, so it was re-run).

- Three Proximo runbooks, each run live on PVE 9.2.32:
  - `runbooks/ct_restore_test.md`: the restore test for containers. Container
    backups leave out the system temp folders, so the known file must be
    elsewhere. A task ending `WARNINGS` (the Debian 13 container tested warned
    about nesting on restore and on each start) counts as finished and is reported.
  - `runbooks/backup_coverage.md`, read-only: guests in no backup job, guests
    with no recent backup, and storages that could not be read. A guest is
    "unknown", never "none", while any storage is unread.
  - `runbooks/update_check.md`, read-only: subscription, the last package index
    refresh and whether it worked, repository problems, pending updates.
  - Both read-only ones read lists plain first: Proximo refuses `fields=` on an
    empty list, and an over-cap list can come back summarized with no data.

- Five Proximo runbooks, each run live on PVE 9.2.32 with an AI agent
  following it unaided and root checking the result:
  - `runbooks/backup_failures.md`, read-only: backups in a window that failed
    or warned (job runs cover many guests, so it reads each log, in pages),
    and enabled jobs with no run seen.
  - `runbooks/storage_capacity.md`, read-only: storage and thin pools nearly
    full (data and metadata), and overcommitted thin pools. Proxmox lists a
    guest's disks only with `VM.Config.Disk` on it or `Datastore.Allocate` on
    the storage, so an audit-only token reports overcommit as unknown.
  - `runbooks/cert_expiry.md`, read-only: days left per certificate, the one
    the web UI serves, and whether ACME is set up for it (set up, not proven
    to renew).
  - `runbooks/snapshot_hygiene.md`: old snapshots and leftover `proximo_` ones;
    deletes only what the operator picks, each re-read first.
  - `runbooks/decommission_guest.md`: remove a guest for good. Stops on
    protection or a lock, reports the backup kept, its HA entry and backup
    jobs, and re-reads its identity before the stop and the delete.
- **Safety: the restore test recipe could boot a copy on the network.** Run as
  written on a VM with two NICs it left `net1` up, kept `onboot=1` and
  `protection=1`, failed silently when the restore was still running, and
  gave the copy the original's MAC when `net0` was taken from the original.
  It now waits, calls the new `pve_isolate_copy` (every NIC down with the
  copy's own MAC, both flags cleared, read back) and starts only if that
  passes. Run as written: both links down, no address, the known file read,
  the original unchanged.
- **Safety: `add-nvme-storage.sh` could offer to wipe the boot drive.** It
  compared the typed serial with sysfs, which pads NVMe serials and has none
  for SATA. It also accepted a typo, an empty answer or a partition. All are
  refused now, and so is any disk that is not blank: the script no longer
  repurposes used disks; the user clears those by hand.
- **`pve_wait` counted a task that ended `WARNINGS: <n>` as failed.** Found by
  running the network dead-man recipe on a host whose interfaces file has no
  SDN `source` line: the apply warns, so the chain stopped before disarming
  and the timer rolled back a good change. `pve_wait` and `pve_task` now
  also return 0 on exactly `WARNINGS: <number>` and print the task's log to
  stderr; anything else still fails.
- **Runbook fixes from an AI agent following each one unaided** (Codex, with
  only Proximo's tools): the restore tests now take the copy's links down in
  their own step and start it only after the read-back (one agent run started
  the copy with the gate buried mid-step); the dev VM runbook never reads the guest's
  address list, which Proximo always cuts (with DHCP the operator matches
  net0's MAC to a lease).
- **A failed, empty or cut check no longer reads as success:**
  - `pve_api` returns non-zero on a refused request (curl 7.76+); new
    `pve_task` sends and waits. Checks hold on jq 1.6, where `-e` passes on
    empty input.
  - Recipes with several writes stop at the first failed one, so a refused
    create never leads to changes on someone else's guest, pool or user, and
    a firewall is never switched on after its allow rule was refused.
  - fstab entries are proven by remounting from them.
  - **Safety: firewall recipes created their allow rules switched off.** PVE
    defaults a new rule to `enable 0` and exits 0; every one now says
    `--enable 1`.
  - Bootstrap saves no pin made from empty input.
  - The restore test exits 0 only when the data matched.
  - The status scripts show failed reads and exit non-zero; `lxc-from-template`
    checks the container is running; `iso-import` compares bytes; the sudoers
    smoke test runs a real command.
  - An empty guest list is no longer called proof of no guests.
  - The cluster "tag all" loop is gone: it never worked, and if fixed it would
    have overwritten every guest's tags.
- The `proximo arm` notes now describe the ticket login (0.52+).
- Examples use stock storage names (`local-lvm`, `local`) or neutral ones
  (`data`), and the token setup starts with an empty template list.
- `runbooks/snapshot_change.md`: change a VM with a snapshot to fall back on,
  as a Proximo operator runbook. Every path run on Proximo 0.56.0.
- `runbooks/clone_dev_vm.md`: build a dev VM from a cloud-init template
  (full clone, user, key and address, boot, hostname read back; the identity,
  with net0's MAC, is re-read before the stop and before the delete).
  Every path run on Proximo 0.56.0, and the login checked by SSH.
- **Safety:** the restore test needs an accepted write and a matching
  read-back before it starts the copy, compares the file exactly, and removes
  the copy only while that ID still holds it. The API token is no longer in
  curl's arguments, and requests time out.
- `runbooks/restore_test.md`: the same test as a Proximo operator runbook,
  installed by `install.sh`.
- Corrected for 0.56.0: `proximo-core` needs `--confirm` to change anything;
  the restore plan notes `unique=1`; `proximo_read` takes `args`; an empty
  backup list while disarmed is refused with a reason; the license is
  AGPL-3.0-or-later.
- New gotchas: exit 0 on failure, lost guest-exec output, how each lane spells
  a command's arguments, capped config reads, token secrets left by deleting
  the user first.

## 1.5.2 (2026-10-24)

Re-checked every Proximo note against the Proximo 0.46.2 source (still the
newest release).

- The read-token backup gotcha and the setup script's header now name both
  rights PVE wants before it lists a backup: `Datastore.AllocateSpace` on the
  storage and `VM.Backup` on the guest (Proximo's SETUP.md, *Seeing backups*).

## 1.5.1 (2026-10-23)

From a cross-model review (codex, Gemini) of 1.5.0, each finding checked
before it was acted on; the script changes were re-run on PVE 9.2.2.

- `templates/proximo-token-setup.sh`: the write token also gets `PVEAuditor`
  on its narrower paths (it lacked `Pool.Audit` there, measured); refuses an
  existing `privsep=0` token; rejects a non-integer expiry instead of minting
  a token that never expires; allows an empty template list; lists what is
  already in pool `agent`; says how to re-mint an existing token.
- `unique=1` is for a restore that makes a copy, not for rebuilding a lost
  guest in place.
- The read token does not see backup archives; an empty listing while
  disarmed proves nothing.
- Planning works disarmed; only a confirmed call needs `proximo arm`.
- Removed `PROXIMO_NODE` from the example config: Proximo 0.45+ never reads it.

## 1.5.0 (2026-10-23)

Measured on PVE 9.2.2 with Proximo 0.46.2.

Changed:
- `references/mcp-servers.md`: rewritten for Proximo 0.45+ (six tools over
  raw API paths, read/write token pair with `proximo arm`/`disarm`); common
  work as API paths; `proximo-core` runs a mutation without `--plan`.
- `templates/proximo-token-setup.sh`: mints `proximo@pve!read` and
  `proximo@pve!write`; gives the user and the write token `PVEAuditor` on each
  narrower path so both keep `Pool.Audit`; refuses an existing `privsep=0`
  token; validates the expiry; allows an empty template list; re-runs cleanly;
  lists what is already in pool `agent`; undo removes the tokens before the
  user.
- SKILL.md: plan every change, pass `unique=1` on a restore that makes a copy,
  work disarmed.

Measured:
- A raw-API restore without `unique=1` keeps the original's MAC and SMBIOS
  UUID; with it both are new.
- `proximo mint pve --write`'s token cannot clone a template (403 `VM.Clone`).
- `pveum user delete` with tokens present leaves their ACL lines in
  `/etc/pve/user.cfg`; removing the tokens first leaves none.
- After its guest is destroyed, a backup is invisible to the pool token.

Removed: the 0.44 tool map and the `kind` and guest-firewall notes (those
tools no longer exist).

## 1.4.0 (2026-10-08)

Measured on PVE 9.2.2 through Proximo 0.44.1 over the MCP protocol.

Added:
- `references/mcp-servers.md`: Proximo vs ProxmoxMCP-Plus, Proximo setup
  (pinned install with provenance check, pool-scoped token, pinned node
  certificate, `proximo doctor`, Claude Code registration), tool map, and
  measured gotchas: plan-then-confirm, the pool fence (403 outside it),
  "submitted" is not "done", `kind` defaults to `lxc`, QEMU restore duplicates
  the original's MAC and SMBIOS UUID, delete backups before their guest.
- `templates/proximo-token-setup.sh`: the pool-scoped token, parameterised;
  its command trace matches the run that was tested live.
- SKILL.md: a short *Using a Proxmox MCP server* section.

Changed:
- Mode A-narrow is now measured end to end (was "not measured").

## 1.3.0 (2026-10-07)

Every item below was run on a PVE 9.2.2 host or, for Mode B, on Debian 13.

Added:
- Backup checking table: `zstd -t` catches bit rot in the stored file;
  `zstd -dc | vma verify -` catches truncation and header damage but passed
  4 of 4 archives with corrupted data; only a restore proves the data.
- Restore test with `unique=1` plus `link_down=1`, read through the guest
  agent. A restored copy shares `/etc/machine-id`, so its DHCP client ID
  matches the original's and it took the original's IP even with a new MAC.
- Mode B rehearsal notes: no sudo on stock PVE 9, IP lock via `from=` on the
  key, root-equivalence shown (`find -exec` runs as uid 0), audit via
  `journalctl _COMM=sudo` and `sudoreplay`.
- `qm monitor` `screendump` to see a console-only VM's screen.
- `lxc-from-template.sh --ssh-key`.
- Pitfall 24 (OpenSSH `PerSourcePenalties` blocks an agent after failed
  logins) and 25 (thin-pool overcommit).

Fixed:
- `vm-from-iso.sh` and `lxc-from-template.sh` reported existing ISOs and
  templates as missing (unsupported `--content` option, bare filename, and
  `sudo`, which stock PVE lacks). The LXC script also forced CTID 200 even
  when taken, and the VM script booted the installer again after install.
- Firewall: every enable/disable command lacked `/options` and failed; a VM's
  rules also need `firewall=1` on its NIC and the datacenter switch on; SSH
  and 8006 are allowed through the `local_network` alias, not an IPSet.
- `install-sudoers.sh` blamed "syntax errors" when sudo was not installed.
- The sshd template claimed an IP restriction it did not have, and its
  "optional" `Match Address` block restricts nothing (tested).
- README Mode B setup: `ssh-copy-id` cannot work for a locked account; root
  now installs the key with `from=`. Removed `resolvectl` (not on PVE) from
  the allowlist, and `/var/log/auth.log` (not on PVE 9) from the audit notes.
- `vma verify` recipe no longer decompresses into `/tmp`, a tmpfs on PVE 9.
- Boot order uses `;` between devices (pitfall 10 used `,`).

## 1.2.0 (2026-10-07)

Added:
- `scripts/pve-api.sh`: sourceable `pve_api`, `pve_wait` (returns non-zero on a
  failed task, prints its log, times out) and `pve_vm_ip`. Offline test in
  `tests/pve-api.test.sh`.
- Mode A-narrow: a pool-scoped API token built from four built-in roles, with
  the 403 messages measured on PVE 9.2.2 (`SDN.Use` on
  `/sdn/zones/localnetwork/<bridge>` is required even without SDN).
- Operating rules: survey first, own a VMID range, respect `protection` and
  `keep`, read the API schema from the host with `pvesh usage`, wait for every
  task, keep secrets in files.
- Cloud-init lessons: `ciupgrade` defaults to a full upgrade and lives in user
  data, grow the imported 3.5 GB disk before templating, guest agent per distro
  family, password login, EOL mirrors, linked vs full clones.
- Snapshot and rollback behaviour: no-RAM snapshots roll back to a stopped VM;
  retry `can't lock file` after a rollback.
- Dead-man revert timer for host network changes (`AccuracySec=1s` matters).
- Drive inventory and staging through the API (`/disks/list`, `wearout` is life
  remaining, `/disks/lvmthin` and `/disks/directory`).
- Pitfalls 18-23: dash on the host, laptop lid suspend, VPN DNS, VM disks on the
  boot drive, guest NIC order, serial console output.
- PVE 9 notes: HA rules replace HA groups, `VM.Monitor` removed,
  `VM.GuestAgent.*` added, deb822 repository files.

Fixed:
- `scripts/iso-import.sh` copied ISOs to the storage root, where Proxmox does
  not list them; it now copies to `template/iso/`. It also exited with status 1
  after the first verified copy (`((x++))` under `set -e`), never detected an
  already-mounted source, and ran a false `--is_mountpoint` "re-index".
- `install.sh` never printed the OpenClaw workspace line (compared a literal
  string), and a plain `./install.sh` skipped Cursor.
- `references/proxmox-api-token.md`: `--expire` takes a Unix timestamp, not days;
  `pvesh` cannot use a token; privsep defaults; removed `VM.Monitor`.
- `references/cluster.md`: removed the nonexistent `ha-manager fence-add`;
  fencing is watchdog-based.
- `references/vm-creation-cheatsheet.md`: the cloud-init drive is
  `<storage>:cloudinit`, not a seed ISO; Python's `crypt` module is gone.
- Verification table: `qm listsnapshot`, not `qm snapshot`.
- README: the safety model no longer claims a leaked Mode B key cannot harm the
  host; agent count and file list corrected.
- Removed the dependency on a skill that is not published.

## 1.1.0 (2026-10-03)

- Add admin API-token plus root SSH access mode and retain the scoped SSH mode.
- Correct sudoers Defaults syntax and PVE 9 binary paths.
- Document the scoped allowlist as root-equivalent rather than containment.
- Mark unsupported Mode B workflows as root-only and fix the fstab append.
- Use `template/iso/` for dir storage and remove the false re-index guidance.
- Correct the fresh-install firewall default to OFF at datacenter level.
- Replace unsupported `vzdump --verify` with `vma verify` guidance.
- Correct the PVE 9 binary table and path pitfalls.
- Promote the cloud-init template and clone workflow, with API commands verified on PVE 9.2.2.

## 1.0.2 (2026-06-26)

- Add Cursor support to `install.sh` (`--agent cursor`).
  Cursor skills live at `~/.cursor/skills/<name>/SKILL.md`.
- Bump version to 1.0.2.
- Update SKILL.md and README.md Cross-Agent Compatibility tables.

## 1.0.1 (2026-06-26)

- Add OpenClaw support to `install.sh` (`--agent openclaw`,
  `--openclaw-workspace <path>`). OpenClaw workspace path defaults to
  `~/.openclaw/workspace`; users on the literal Windows-style path
  (`C:\Users\<you>\.openclaw\workspace`) can override with the flag.
- Update SKILL.md Cross-Agent Compatibility table with OpenClaw notes.
- Update README.md manual install section with OpenClaw example.
- Verified OpenClaw picks the skill up via `openclaw skills list`.

## 1.0.0 (2026-06-26)

Initial public release.

**Coverage:**
- VM lifecycle (create, start, stop, shutdown, snapshot, rollback, destroy)
- LXC container lifecycle (create, start, stop, snapshot, restore)
- Storage management (dir, lvmthin, zfspool, nfs, cephfs)
- ISO import with pre-flight size check
- Backup and restore (vzdump, qmrestore)
- Firewall management (pve-firewall cluster/node/VM, security groups)
- Cluster operations (multi-node, HA, live migration, replication)
- Read-only status, observation, and audit-friendly reporting

**Safety:**
- Explicit whitelist and blacklist sections in SKILL.md
- Drop-in sudoers template (templates/zen-agent-sudoers)
- Drop-in sshd Match block (templates/99-zen-agent-sshd.conf)
- Hard agent blocklist (mkfs, dd, fdisk, etc. — agent never runs these)
- Soft agent blocklist (qm destroy, pct destroy, etc. — agent asks first)
- Full audit logging via sudoers LOG_INPUT LOG_OUTPUT defaults

**Scripts:**
- vm-from-iso.sh — qm create wrapper with sensible defaults
- lxc-from-template.sh — pct create wrapper with network/password handling
- iso-import.sh — Ventoy USB → Proxmox storage with size pre-flight
- add-nvme-storage.sh — full pipeline with serial-based drive identification
- proxmox-status.sh — one-shot node health snapshot
- cluster-info.sh — multi-node cluster summary

**References:**
- storage-layouts.md — when to pick dir/lvmthin/zfspool/nfs
- iso-workflow.md — full Ventoy-to-Proxmox example
- vm-creation-cheatsheet.md — Ubuntu/Debian/cloud-init/Windows 11 recipes
- firewall-basics.md — pve-firewall hierarchy and patterns
- proxmox-api-token.md — alternative to SSH + sudo
- cluster.md — multi-node, HA, live migration

**Cross-agent:**
- Single SKILL.md format works in Hermes, Claude Code, Codex, OpenCode, OpenClaw
- install.sh handles all 5 agents (--agent hermes|claude|codex|opencode|openclaw|all)
- Validated against Hermes skill conventions, OpenAI agent-skills spec, and OpenClaw skills list
