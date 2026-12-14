#!/usr/bin/env bash
# Ensemble (ensemble-claude-code): SessionEnd litter-flag hook.
# Structural remedy for the pass-litter scar: at session end, flag open pass
# state where the next session's binding pickup read already looks. Uncommitted
# changes are not its business: the next session's own `git status` shows them.
# Zero per-turn cost: fires only at SessionEnd. Footprint-verified at deploy,
# never trusted from this file's existence.

set -u

input="$(cat 2>/dev/null || true)"
cwd="$(printf '%s' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
# JSON escapes backslashes; collapse them so Windows paths resolve.
cwd="$(printf '%s' "$cwd" | sed 's/\\\\/\\/g')"

# Session-scoped grant cleanup: the grant file the path guard may have
# consulted for this session (hooks/guard-archivist-paths.sh's
# session-roots/<session_id>.txt) is scoped to the session's own lifetime, so
# it is removed here unconditionally of cwd being usable - unlike the litter
# flags below, a stray or missing cwd must never leave a grant behind. Parsed
# and validated from the same stdin JSON, same charset as the guard's own
# check (non-empty, [0-9A-Za-z-]+ only).
session_id="$(printf '%s' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
case "$session_id" in
  ''|*[!0-9A-Za-z-]*) session_id="" ;;
esac
[ -n "$session_id" ] && rm -f "$(dirname "$0")/session-roots/$session_id.txt"
# The cross-shell nudge's once-per-agent markers (hooks/nudge-cross-shell.sh)
# and the step-aware micro-rule injector's cooldown markers
# (hooks/inject-step-rules.sh) are scoped to the session too, and go with it.
[ -n "$session_id" ] && rm -f "${TMPDIR:-/tmp}/ensemble-cross-shell-nudge/$session_id".* "${TMPDIR:-/tmp}/ensemble-step-rules/$session_id".*

[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0
cd "$cwd" || exit 0

stamp="$(date +%Y-%m-%d)"
marker="<!-- ensemble-litter-flag -->"

# --- The ending session's own iteration records left open.
# A record under routes/<route>/iterations/ still carrying `status: open` when
# its own session ends means a pass ended without its stop duties
# (pass-discipline runbook). Sessions work one project in parallel, so a record
# counts only when its `session:` line, written at pickup, holds the ending
# session's id. A record of another session, or with no such line, is left
# alone: its pass may still be running.
# The flag lands beside the route's Handoff.md, where the binding pickup
# read already looks. It names records relative to the route folder, so it
# reads the same whatever folder the ending session ran in.
#
# One find with one grep, and Bash builtins for the rest: Claude Code gives
# SessionEnd hooks 1.5 seconds by default, 5 through this hook's `timeout` in
# settings.json, and in Git Bash a process per record outruns either.

open_recs=""
flags=""
while IFS= read -r f; do
  case "$f" in
    */LITTER-FLAG.md) flags+="$f"$'\n' ;;
    ?*) open_recs+="$f"$'\n' ;;
  esac
done <<< "$(find . -name .git -prune -o -type f \( \
    -path '*/routes/*/iterations/iteration-*.md' -not -path '*-evidence/*' \
    -exec grep -l '^status: open' {} + \
    -o -name 'LITTER-FLAG.md' -print \) 2>/dev/null)"

# read_flag <folder>: ours=1 when it holds a route flag this hook wrote, and
# named = the records that flag names that are still open, one a line. A
# dirty-tree flag, which a home's earlier copy of this hook writes at a
# repository's root, is not a route flag.
read_flag() {
  local text="" rec
  ours="" named=""
  [ -f "$1/LITTER-FLAG.md" ] || return 0
  IFS= read -r -d '' text < "$1/LITTER-FLAG.md"
  [[ "$text" == *"$marker"* && "$text" != *"dirty working tree at session end"* ]] || return 0
  ours=1
  while IFS= read -r rec; do
    [ "${rec%/*}" = "$1/iterations" ] || continue
    [[ "$text" == *"/${rec##*/}\`"* ]] && named+="iterations/${rec##*/}"$'\n'
  done <<< "$open_recs"
}

# Clear flags this hook wrote whose condition no longer holds: none of the
# records the flag names is open any more. Any session's end may clear one;
# another record open on the same route does not keep it.
while IFS= read -r f; do
  d="${f%/*}"
  # This folder's own flag is not a route's it can judge; skip it here.
  [ -n "$f" ] && [ "$d" != "." ] || continue
  read_flag "$d"
  [ -n "$ours" ] && [ -z "$named" ] && rm -f "$f"
done <<< "$flags"

# Write the flag for each record this session left open, keeping the records
# the route's standing flag already names.
own=$'(^|\n)session:[ \t]*["\']?'"$session_id"$'["\']?[ \t\r]*(\n|$)'
while IFS= read -r rec; do
  [ -n "$session_id" ] && [ -n "$rec" ] || continue
  text=""
  IFS= read -r -d '' text < "$rec"
  [[ "$text" =~ $own ]] || continue
  d="${rec%/*}"; d="${d%/*}"
  read_flag "$d"
  entry="iterations/${rec##*/}"
  [[ $'\n'"$named" == *$'\n'"$entry"$'\n'* ]] || named+="$entry"$'\n'
  {
    echo "$marker"
    echo "# LITTER FLAG — open pass state at session end ($stamp)"
    echo
    echo "A session ended while iteration records it had opened on this route were still marked \`status: open\`:"
    echo
    while IFS= read -r entry; do
      [ -n "$entry" ] && printf -- '- `%s`\n' "$entry"
    done <<< "$named"
    echo
    echo "The pass may have ended without its stop duties. Before new work on this route, run the pass-discipline runbook's stop moment for the litter (complete the record, update and prune the handoff, freeze), then delete this flag. An open record not listed here may belong to a session still working: leave it alone."
  } > "$d/LITTER-FLAG.md"
done <<< "$open_recs"

exit 0
