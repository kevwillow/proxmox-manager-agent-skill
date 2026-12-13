#!/bin/bash
# install.sh — Install the proxmox-manager-agent skill into one or more
# agent skill directories.
#
# Usage:
#   ./install.sh                          # install for current user, all agents
#   ./install.sh --agent hermes           # install for Hermes only
#   ./install.sh --agent hermes,claude    # install for multiple agents
#   ./install.sh --agent all              # same as no --agent: skips agents not on this machine
#   ./install.sh --agent claude --prefix /opt   # install to /opt/.claude/skills/... (not OpenClaw: see next line)
#   ./install.sh --openclaw-workspace /path/to/openclaw/workspace  # override OpenClaw path
#   ./install.sh --uninstall              # remove from all agents
#   ./install.sh --uninstall --agent hermes  # remove from one agent
#   ./install.sh --list                   # show what would be installed where
#
# Agents and their skill paths (user-level):
#   hermes    -> ~/.hermes/skills/proxmox-manager-agent/
#   claude    -> ~/.claude/skills/proxmox-manager-agent/
#   codex     -> ~/.codex/skills/proxmox-manager-agent/
#   opencode  -> ~/.config/opencode/skills/proxmox-manager-agent/
#   openclaw  -> $OPENCLAW_WORKSPACE/skills/proxmox-manager-agent/  (default ~/.openclaw/workspace)
#   cursor    -> ~/.cursor/skills/proxmox-manager-agent/
#
# What gets installed:
#   SKILL.md                              -> the skill itself
#   references/, scripts/, templates/, runbooks/ -> supporting files
#   README.md is NOT installed (skill loaders don't need it)
#   A re-install replaces the old copy whole, so files removed upstream go too.
#
# With no --agent, an OpenClaw that isn't set up is skipped with a note; the
# other agents still install. Any agent that fails makes the exit status 1.

set -euo pipefail

# --- Defaults ---
AGENTS="hermes,claude,codex,opencode,openclaw,cursor"
ACTION="install"
PREFIX="$HOME"
EXPLICIT_AGENTS=0

# Try to auto-detect the actual OpenClaw workspace from its config.
# Falls back to the default path if not configured or the config isn't readable.
# Common config locations: top-level "workspace", "agent.workspace",
# "agents.defaults.workspace", "agents.<name>.workspace".
OPENCLAW_WORKSPACE=""
if [[ -f "$HOME/.openclaw/openclaw.json" ]]; then
    oc_cfg="$HOME/.openclaw/openclaw.json"
    # On Windows (Git Bash, Cygwin) a native Python can't open a /c/... or
    # /tmp/... path: hand it a Windows path, and turn the answer back.
    case "${OSTYPE:-}" in msys*|cygwin*)
        command -v cygpath >/dev/null && oc_cfg=$(cygpath -w "$oc_cfg") ;;
    esac
    # The path goes in as an argument, never into the Python source.
    detected=$(python3 -c '
import json, sys
def find_ws(obj):
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == "workspace" and isinstance(v, str) and v:
                return v
            r = find_ws(v)
            if r:
                return r
    if isinstance(obj, list):
        for item in obj:
            r = find_ws(item)
            if r:
                return r
    return None
try:
    with open(sys.argv[1]) as f:
        cfg = json.load(f)
    ws = find_ws(cfg)
    if ws:
        print(ws, end="")   # no newline: on Windows print ends lines in CRLF
except Exception:
    pass
' "$oc_cfg" 2>/dev/null) || detected=""
    case "${OSTYPE:-}" in msys*|cygwin*)
        if [[ -n "$detected" ]] && command -v cygpath >/dev/null; then
            detected=$(cygpath -u "$detected") || detected=""
        fi ;;
    esac
    if [[ -n "$detected" && -d "$detected" ]]; then
        OPENCLAW_WORKSPACE="$detected"
    fi
fi
OPENCLAW_WORKSPACE="${OPENCLAW_WORKSPACE:-$HOME/.openclaw/workspace}"

# --- Parse args ---
while [[ $# -gt 0 ]]; do
    case "$1" in
        --agent|--prefix|--openclaw-workspace)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "ERROR: $1 needs a value" >&2
                exit 1
            fi
            case "$1" in
                --agent)  AGENTS="$2"; [[ "$2" == all ]] || EXPLICIT_AGENTS=1 ;;
                --prefix) PREFIX="$2" ;;
                *)        OPENCLAW_WORKSPACE="$2" ;;
            esac
            shift 2 ;;
        --uninstall) ACTION="uninstall"; shift 1 ;;
        --list)    ACTION="list"; shift 1 ;;
        -h|--help)
            sed -n '2,32p' "$0"
            exit 0 ;;
        *)
            echo "ERROR: unknown arg: $1" >&2
            exit 1 ;;
    esac
done

# Expand --agent all to the full list
if [[ "$AGENTS" == "all" ]]; then
    AGENTS="hermes,claude,codex,opencode,openclaw,cursor"
fi

# --- Resolve agent paths ---
agent_path() {
    local agent="$1"
    case "$agent" in
        hermes)   echo "$PREFIX/.hermes/skills/proxmox-manager-agent" ;;
        claude)   echo "$PREFIX/.claude/skills/proxmox-manager-agent" ;;
        codex)    echo "$PREFIX/.codex/skills/proxmox-manager-agent" ;;
        opencode) echo "$PREFIX/.config/opencode/skills/proxmox-manager-agent" ;;
        openclaw) echo "$OPENCLAW_WORKSPACE/skills/proxmox-manager-agent" ;;
        cursor)   echo "$PREFIX/.cursor/skills/proxmox-manager-agent" ;;
        *)
            echo "ERROR: unknown agent: $agent (valid: hermes, claude, codex, opencode, openclaw, cursor)" >&2
            return 1
            ;;
    esac
}

# --- Split agent list, and check every name before touching anything ---
IFS=',' read -ra AGENT_LIST <<< "$AGENTS"
for agent in "${AGENT_LIST[@]}"; do
    agent_path "$agent" >/dev/null || exit 1
done

# --- Resolve repo root (this script's directory) ---
REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
SKILL_SRC="$REPO_ROOT/SKILL.md"
REFS_SRC="$REPO_ROOT/references"
SCRIPTS_SRC="$REPO_ROOT/scripts"
TEMPLATES_SRC="$REPO_ROOT/templates"
RUNBOOKS_SRC="$REPO_ROOT/runbooks"

# --- Validate source files exist ---
if [[ "$ACTION" != "list" && ! -f "$SKILL_SRC" ]]; then
    echo "ERROR: SKILL.md not found at $SKILL_SRC"
    echo "Run this script from inside the proxmox-manager-agent-skill repo."
    exit 1
fi

# Without --agent, install only for agents this machine has.
not_here() {  # not_here AGENT TARGET
    [[ $EXPLICIT_AGENTS -eq 0 && "$1" != "openclaw" && ! -d "${2%/skills/*}" ]]
}

# A run killed mid-install must not leave a second copy of the skill, or no
# copy at all. The staging and old copies are dot folders, so a loader that
# scans skills/*/ skips them, and this puts things back on Ctrl-C or kill.
CUR_TARGET="" CUR_STAGE="" CUR_OLD=""
undo_partial() {
    [[ -n "$CUR_STAGE" ]] && rm -rf "$CUR_STAGE"
    if [[ -n "$CUR_OLD" && -e "$CUR_OLD" ]]; then
        if [[ -e "$CUR_TARGET" ]]; then rm -rf "$CUR_OLD"; else mv "$CUR_OLD" "$CUR_TARGET"; fi
    fi
}
trap 'undo_partial; echo "Interrupted; the install in progress was rolled back." >&2; exit 130' INT TERM
INSTALLED=0

# --- do_install: install one agent ---
do_install() {
    local agent="$1"
    local target
    target="$(agent_path "$agent")" || return 1

    # OpenClaw's workspace is made by `openclaw onboard`; don't invent one.
    if [[ "$agent" == "openclaw" && ! -d "$OPENCLAW_WORKSPACE" ]]; then
        echo "[$agent] Workspace not found at $OPENCLAW_WORKSPACE"
        echo "[$agent] Run 'openclaw onboard' first, or pass --openclaw-workspace to specify another path."
        if [[ $EXPLICIT_AGENTS -eq 0 ]]; then
            echo "[$agent] Skipped."
            return 0
        fi
        return 1
    fi

    if not_here "$agent" "$target"; then
        echo "[$agent] ${target%/skills/*} not found. Skipped (pass --agent $agent to install anyway)."
        return 0
    fi

    echo "[$agent] Installing to $target ..."
    # Build the new copy beside the old one, then swap, so files removed
    # upstream don't linger and a failed copy leaves the old install intact.
    local stage="${target%/*}/.${target##*/}.new.$$"
    CUR_TARGET="$target" CUR_STAGE="$stage" CUR_OLD=""
    mkdir -p "${target%/*}" || return 1
    rm -rf "$stage"
    mkdir -p "$stage/references" "$stage/scripts" "$stage/templates" "$stage/runbooks" || return 1
    if ! { cp "$SKILL_SRC" "$stage/SKILL.md" &&
           cp -r "$REFS_SRC/." "$stage/references/" &&
           cp -r "$SCRIPTS_SRC/." "$stage/scripts/" &&
           cp -r "$TEMPLATES_SRC/." "$stage/templates/" &&
           cp -r "$RUNBOOKS_SRC/." "$stage/runbooks/"; }; then
        echo "[$agent] ERROR: copy failed; the old install is unchanged"
        rm -rf "$stage"
        return 1
    fi
    chmod +x "$stage/scripts"/*.sh "$stage/templates"/*.sh 2>/dev/null || true
    # Move the old copy aside, not delete it, until the new one is in place.
    local old="${target%/*}/.${target##*/}.old.$$"
    CUR_OLD="$old"
    rm -rf "$old"
    if [[ -e "$target" ]] && ! mv "$target" "$old"; then
        echo "[$agent] ERROR: could not move the old install aside; it is unchanged"
        rm -rf "$stage"; return 1
    fi
    if ! mv "$stage" "$target"; then
        [[ -e "$old" ]] && mv "$old" "$target"
        echo "[$agent] ERROR: could not put the new copy in place; the old install is back"
        rm -rf "$stage"; return 1
    fi
    rm -rf "$old"
    CUR_STAGE="" CUR_OLD=""
    INSTALLED=$((INSTALLED + 1))

    echo "[$agent] Installed:"
    echo "  $target/SKILL.md ($(wc -c < "$target/SKILL.md") bytes)"
    echo "  $target/references/ ($(ls "$target/references" 2>/dev/null | wc -l) files)"
    echo "  $target/scripts/   ($(ls "$target/scripts" 2>/dev/null | wc -l) files)"
    echo "  $target/templates/ ($(ls "$target/templates" 2>/dev/null | wc -l) files)"
    echo "  $target/runbooks/  ($(ls "$target/runbooks" 2>/dev/null | wc -l) files)"
}

# --- do_uninstall: remove one agent's installation ---
do_uninstall() {
    local agent="$1"
    local target
    target="$(agent_path "$agent")" || return 1

    # Also clears copies left by a run killed mid-install (older versions left them visible).
    rm -rf "$target".new.* "$target".old.* "${target%/*}/.${target##*/}".new.* "${target%/*}/.${target##*/}".old.*
    if [[ -d "$target" ]]; then
        echo "[$agent] Removing $target ..."
        rm -rf "$target"
        echo "[$agent] Removed."
    else
        echo "[$agent] Not installed at $target, nothing to do."
    fi
}

# --- do_list: show what would be installed where ---
do_list() {
    echo "Source: $REPO_ROOT"
    echo
    echo "Targets:"
    for agent in "${AGENT_LIST[@]}"; do
        local target
        target="$(agent_path "$agent" 2>/dev/null)" || continue
        if [[ -d "$target" ]]; then
            echo "  [$agent] $target (INSTALLED)"
        elif not_here "$agent" "$target"; then
            echo "  [$agent] skipped: ${target%/skills/*} not found"
        else
            echo "  [$agent] $target (will install)"
        fi
    done
    if [[ " ${AGENT_LIST[*]} " == *" openclaw "* ]]; then
        echo "  OpenClaw workspace: $OPENCLAW_WORKSPACE"
    fi
    echo
    echo "Files to install:"
    echo "  SKILL.md ($(wc -c < "$SKILL_SRC" 2>/dev/null || echo 'MISSING') bytes)"
    echo "  references/  ($(ls "$REFS_SRC" 2>/dev/null | wc -l) files)"
    echo "  scripts/     ($(ls "$SCRIPTS_SRC" 2>/dev/null | wc -l) files)"
    echo "  templates/   ($(ls "$TEMPLATES_SRC" 2>/dev/null | wc -l) files)"
    echo "  runbooks/    ($(ls "$RUNBOOKS_SRC" 2>/dev/null | wc -l) files)"
}

# --- Dispatch ---
case "$ACTION" in
    install)
        FAILED=()
        for agent in "${AGENT_LIST[@]}"; do
            do_install "$agent" || FAILED+=("$agent")
        done
        if [[ ${#FAILED[@]} -gt 0 ]]; then
            echo
            echo "FAILED: ${FAILED[*]}. The others installed."
            exit 1
        fi
        if [[ $INSTALLED -eq 0 ]]; then
            echo
            echo "Nothing installed: none of these agents was found here. Pass --agent NAME to install for one anyway."
            exit 1
        fi
        echo
        echo "Done. Next steps:"
        echo "  1. Restart your agent session so it picks up the new skill"
        echo "  2. Test by asking: 'what can you tell me about my Proxmox host?'"
        echo
        echo "If the agent asks for the Proxmox host's SSH details:"
        echo "  - User: zen-agent (or whichever you created)"
        echo "  - SSH key: ~/.ssh/<agent>-<host> on the agent's host"
        echo "  - See templates/zen-agent-sudoers for the sudoers file to install"
        ;;
    uninstall)
        for agent in "${AGENT_LIST[@]}"; do
            do_uninstall "$agent"
        done
        echo "Done."
        ;;
    list)
        do_list
        ;;
esac
