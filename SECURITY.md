# Security policy

## Project status

This skill is maintained by one person. There is no security team and no
response-time promise. Reports are welcome and read, and the response is
best-effort.

Only `main` and the latest release are supported. Older tags get no
backported fixes.

## Reporting a vulnerability

**Preferred: a private security advisory.**
<https://github.com/kevwillow/proxmox-manager-agent-skill/security/advisories/new>
If that form does not open, open a public issue that asks for a private
contact and holds no details of the problem.

**Low-severity issues: the public issue tracker.**
<https://github.com/kevwillow/proxmox-manager-agent-skill/issues>

Please include what you ran, what happened, what you expected, the commit
or release, and your Proxmox VE version.

## Disclosure

A confirmed vulnerability is fixed on `main` and released first. The
advisory is published after the release, with credit to the reporter
unless they ask otherwise. Please keep a report private until then.

## Verifying a release

Each release carries the source tarball, its SHA-256 and a signed
build-provenance attestation made by `.github/workflows/release.yml`.
v1.7.0 is the exception: its release has none of the three, so use v1.7.1.
Check a download with (GitHub CLI 2.49 or later):

```sh
gh attestation verify proxmox-manager-agent-skill-<tag>.tar.gz --repo kevwillow/proxmox-manager-agent-skill
```

## What counts

**Report here, privately:**

- A bug in the scripts in this repository: `install.sh`, `scripts/*.sh`
  (including `pve-api.sh`'s certificate pin and token handling), and
  `templates/*` (the sudoers file and its installer, the sshd snippet,
  `proximo-token-setup.sh`).
- Text in `SKILL.md`, `runbooks/` or `references/` that would lead an
  agent following it to do something the operator did not approve: a
  write without a confirmation, a token or password sent somewhere it
  should not go, or a step that widens access beyond what it says.
- A secret or a private host detail committed by mistake.
- The CI workflows under `.github/workflows/`.

**Use a public issue instead:**

- A runbook or script that fails, or gives a wrong answer without
  exposing or damaging anything.

**Report upstream:**

- Proximo, the MCP server the skill drives:
  <https://github.com/john-broadway/proximo>.
- Proxmox VE itself: <https://pve.proxmox.com/wiki/Security_Reporting>.
- The AI agent or client that loads the skill.
