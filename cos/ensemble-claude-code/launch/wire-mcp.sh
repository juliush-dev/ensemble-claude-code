#!/usr/bin/env bash
# Ensemble (ensemble-claude-code) - one-time MCP wiring for the user-scope
# playwright server (the curated browser realization, browser live-control).
# Linux / macOS.
# ASCII-ONLY FILE with LF line endings, deliberately (a CRLF shebang breaks on
# Linux; keep pure ASCII, LF-only).
#
# WHY A SEPARATE HAND-RUN SCRIPT (not deploy-to-host.sh):
# Servers register at USER scope, which the harness stores in
# $CLAUDE_CONFIG_DIR/.claude.json - harness runtime state that deploy-to-host.sh
# deliberately never touches (same boundary as login/session state). The staged
# .mcp.json at the config-home root is NOT a harness-read location for user-scope
# MCP wiring; this script writes the user-scope entry instead. Run it ONCE, in
# your own shell, after deploy, and again after an update that changes an entry:
#   ./wire-mcp.sh
#
# Wiring is idempotent (any existing user-scope entry of that name is removed,
# then the entry is added again) and verifies its own footprint, by name and by
# its version string, failing loudly if the entry did not land where expected.
# NOTE: the self-verify confirms the version string only
# (@playwright/mcp@0.0.77); if you edit this script, extend the verify to also
# check playwright's --isolated and -y, or re-verify those by eye. jq is used
# for a structural check when present; without jq the script falls back to a
# grep-based check (no hard jq dependency).

set -euo pipefail

home="${CLAUDE_ENSEMBLE_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/ensemble-claude-code}"

if [ ! -f "$home/CLAUDE.md" ]; then
  echo "Ensemble home not found or incomplete at $home - run deploy-to-host.sh first." >&2
  exit 1
fi

config_file="$home/.claude.json"

# playwright: pinned to the audited artifact (@playwright/mcp@0.0.77); -y so npx
# never blocks on an install prompt in a non-interactive stdio child; --isolated
# for an ephemeral, credential-free browser profile. Plain single-quoted JSON -
# Bash passes it literally, so no PS-5.1-style \" escaping is needed.
playwright_json='{"type":"stdio","command":"npx","args":["-y","@playwright/mcp@0.0.77","--isolated"]}'

# NO provenance or other custom keys inside any entry - .claude.json is
# harness-owned; the rationale for this wiring lives in this script's header,
# never in-entry.

export CLAUDE_CONFIG_DIR="$home"

has_entry() {
  # has_entry <name>: 0 when this home's config carries mcpServers.<name>.
  [ -f "$config_file" ] || return 1
  if command -v jq >/dev/null 2>&1; then
    jq -e --arg n "$1" '.mcpServers[$n]' "$config_file" >/dev/null 2>&1
  else
    grep -q "\"$1\"" "$config_file" 2>/dev/null
  fi
}

wire() {
  # wire <name> <json> <version string the args must carry> <label>
  local name="$1" json="$2" want="$3" label="$4" args_text
  echo ""

  # Idempotence: remove any existing user-scope entry of this name first, so
  # the re-add is clean. Scoped to user, so a project-scope .mcp.json of the
  # same name in the current folder is never the one removed.
  if has_entry "$name"; then
    echo "Existing $name entry found; removing it first (idempotent re-wire)."
    claude mcp remove "$name" --scope user >/dev/null 2>&1 || true
  fi

  echo "Registering $name at user scope ($label)..."
  claude mcp add-json "$name" "$json" --scope user

  # --- Verify own footprint ---
  echo "Verifying the $name entry landed in $config_file ..."
  if [ ! -f "$config_file" ]; then
    echo "FOOTPRINT FAIL: $config_file does not exist." >&2
    echo "add-json may have written to the default ~/.claude.json instead of the" >&2
    echo "CLAUDE_CONFIG_DIR home. Check 'claude mcp list' and your ~/.claude.json, then report back." >&2
    exit 1
  fi

  if command -v jq >/dev/null 2>&1; then
    if ! jq -e --arg n "$name" '.mcpServers[$n]' "$config_file" >/dev/null 2>&1; then
      echo "FOOTPRINT FAIL: no mcpServers.$name entry in $config_file." >&2
      echo "The write did not land where expected." >&2
      exit 1
    fi
    args_text="$(jq -r --arg n "$name" '.mcpServers[$n].args | join(" ")' "$config_file")"
    case "$args_text" in
      *"$want"*) : ;;
      *) echo "FOOTPRINT FAIL: $name entry present but its args do not carry $want." >&2
         echo "  args: $args_text" >&2
         exit 1 ;;
    esac
  else
    # No jq: grep-based fallback against the whole config file. Less structural
    # certainty than jq (it matches the string anywhere in the file), but no hard
    # jq dependency; install jq for the exact structural check.
    if ! grep -q "\"$name\"" "$config_file" 2>/dev/null; then
      echo "FOOTPRINT FAIL: no $name entry found in $config_file." >&2
      exit 1
    fi
    if ! grep -qF "$want" "$config_file" 2>/dev/null; then
      echo "FOOTPRINT FAIL: $name entry present but $want is not in $config_file (grep check)." >&2
      exit 1
    fi
    args_text="(jq not installed; grep confirmed $want present in $config_file)"
  fi

  echo "OK: mcpServers.$name present and carrying $want."
  echo "  args: $args_text"
}

wire playwright "$playwright_json" '@playwright/mcp@0.0.77' 'pinned @playwright/mcp@0.0.77, --isolated'

echo ""
echo "claude mcp list (for your eyes - confirm 'playwright' shows connected):"
# For your eyes only: the verify above decided success, so a non-zero exit here
# must not end the script under set -e.
claude mcp list || echo "(claude mcp list exited non-zero; the entry above is verified regardless.)"
echo ""
echo "If playwright shows NOT connected, the npx stdio child may need adjusting for"
echo "your platform (re-check node/npx on PATH and the version pin); record what you changed."
