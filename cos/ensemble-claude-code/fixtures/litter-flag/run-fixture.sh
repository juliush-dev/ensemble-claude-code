#!/usr/bin/env bash
# run-fixture.sh: the fixture for hooks/session-end-litter-flag.sh. The session
# marker cleanup in the same hook is covered by fixtures/cross-shell-nudge.
#
# ASCII-ONLY, LF line endings, like everything else in this deploy set.
#
# Run it by hand, from anywhere:   bash run-fixture.sh [another copy of the hook]
# Exit 0 PASS, exit 1 FAIL. It stages a copy of the hook and throwaway
# projects in a temp directory it removes on the way out, and never touches a
# deployed home. On Windows run it from Git Bash: a bare 'bash' typed in
# PowerShell may start WSL's bash.
#
# THE CASES. Whose pass an open record is: the ending session's own, another
# session's, nobody's provable one, and near misses of the id. Clearing: a
# settled flag goes whoever ends next, an unsettled one stays. The flag text:
# which records it names, and that no path of the ending session's folder is in
# it. Two hundred records inside the 1.5 seconds Claude Code gives a
# SessionEnd hook by default. The flag at a repository's root, which earlier
# copies of the hook wrote for uncommitted changes: never written now, and one
# that stands is left as it is.

set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK_SRC="${1:-$HERE/../../hooks/session-end-litter-flag.sh}"
BUDGET_MS=1500
[ -f "$HOOK_SRC" ] || { echo "FAIL (setup): hook not found at $HOOK_SRC"; exit 1; }

PASSED=0
FAILED=0

TMPBASE="$(mktemp -d 2>/dev/null)" || { echo "FAIL (setup): mktemp -d failed"; exit 1; }
trap 'rm -rf "$TMPBASE"' EXIT
mkdir -p "$TMPBASE/cfg/hooks" "$TMPBASE/tmp" || { echo "FAIL (setup): mkdir"; exit 1; }
cp "$HOOK_SRC" "$TMPBASE/cfg/hooks/session-end-litter-flag.sh" || { echo "FAIL (setup): copy hook"; exit 1; }
HOOK="$TMPBASE/cfg/hooks/session-end-litter-flag.sh"

A=aaaa1111-0000-4000-8000-000000000001
B=bbbb2222-0000-4000-8000-000000000002
N=0

bad() { echo "FAIL ($1): $2"; FAILED=$((FAILED + 1)); }
good() { echo "PASS ($1)"; PASSED=$((PASSED + 1)); }

# A fresh project per case, with one route: $P the project, $R the route.
fresh() {
  N=$((N + 1))
  P="$TMPBASE/p$N"
  R="$P/pursuits/unit/routes/main way"
  mkdir -p "$R/iterations"
  F="$R/LITTER-FLAG.md"
}

# rec <number> <open|frozen> [session line, whole]
rec() {
  { printf -- '---\ntype: iteration\nstatus: %s\n' "$2"
    [ -z "${3:-}" ] || printf '%s\n' "$3"
    printf -- '---\n\n# Pass %s\n' "$1"
  } > "$R/iterations/iteration-$1.md"
}

# end_raw <raw stdin JSON>; end_session <session id> [cwd]
end_raw() {
  local err
  err="$(printf '%s' "$1" | env TMPDIR="$TMPBASE/tmp" "$BASH" "$HOOK" 2>&1)"
  RC=$?
  [ "$RC" -eq 0 ] && [ -z "$err" ] || bad "run $N" "exit $RC, output: $err"
}
end_session() {
  end_raw "{\"session_id\":\"$1\",\"transcript_path\":\"t.jsonl\",\"cwd\":\"${2:-$P}\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"other\"}"
}

# names <case> <expected listed records, space-separated; empty for no flag>
names() {
  local got=""
  [ -f "$F" ] && got="$(sed -n 's/^- `\(.*\)`$/\1/p' "$F" | sort | tr '\n' ' ')" && got="${got% }"
  [ -f "$F" ] && [ -z "$got" ] && got="<a flag naming nothing>"
  if [ "$got" = "$2" ]; then good "$1"; else bad "$1" "want [$2], got [$got]"; fi
}

R1=iterations/iteration-01.md
R2=iterations/iteration-02.md

# --- Whose pass it is -------------------------------------------------------
fresh; rec 01 open "session: $A"
end_session $B; names "another session's open record is not flagged" ""
end_session $A; names "the own abandoned record is flagged" "$R1"

fresh; rec 01 open "session: $B"; rec 02 open "session: $A"
end_session $A; names "two sessions on one route: only the own record is named" "$R2"

fresh; rec 01 frozen "session: $A"
end_session $A; names "an own frozen record is not flagged" ""

fresh; rec 01 open
end_session $A; names "a record with no session line is not flagged" ""

fresh; rec 01 open "session: \${CLAUDE_SESSION_ID}"
end_session $A; names "an unfilled placeholder is not flagged" ""

fresh; rec 01 open "session: ${A}9"; rec 02 open "session: 9$A"
end_session $A; names "an id that only contains the own id is not flagged" ""

fresh; rec 01 open "session: \"$A\""
end_session $A; names "a quoted id is recognized" "$R1"

fresh; printf -- '---\r\nstatus: open\r\nsession: %s\r\n---\r\n' "$A" > "$R/iterations/iteration-01.md"
end_session $A; names "a CRLF record is recognized" "$R1"

fresh; mkdir -p "$R/iterations/iteration-01-evidence/routes/x/iterations"
rec 01 frozen "session: $A"
printf 'status: open\nsession: %s\n' "$A" > "$R/iterations/iteration-01-evidence/routes/x/iterations/iteration-01.md"
end_session $A
if [ -z "$(find "$P" -name LITTER-FLAG.md)" ]; then good "a record kept as evidence is not flagged"
else bad "a record kept as evidence is not flagged" "a flag was written"; fi

fresh; rec 01 open "session: "
end_raw "{\"cwd\":\"$P\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"other\"}"
names "an input with no session id flags nothing, an empty session line included" ""

fresh; rec 01 open "session: $A"
end_session '.*'; names "an id with other characters is refused, never a pattern" ""

# --- Clearing ---------------------------------------------------------------
fresh; rec 01 open "session: $A"
end_session $A
end_session $B; names "another session's end keeps an unsettled flag" "$R1"
rec 02 open "session: $B"
end_session $B; names "a second abandoned pass joins the standing flag" "$R1 $R2"
rec 01 frozen "session: $A"
end_session $B; names "a refresh drops the settled record" "$R2"
rec 02 frozen "session: $B"; rec 03 open "session: $B"
end_session $A; names "a settled flag clears though another session's pass is open" ""

fresh; rec 01 open
{ echo '<!-- ensemble-litter-flag -->'; echo '- `old-folder/pursuits/unit/routes/main way/iterations/iteration-01.md`'; } > "$F"
end_session $B; names "a flag in the earlier path form stays while its record is open" "old-folder/pursuits/unit/routes/main way/$R1"
rec 01 frozen
end_session $B; names "a flag in the earlier path form clears once settled" ""

fresh; rec 01 frozen; printf 'written by hand\n- `%s`\n' "$R1" > "$F"
end_session $A; names "a flag without the hook's marker is left alone" "$R1"

# --- The folder the session ran in ------------------------------------------
fresh; rec 01 open "session: $A"
end_session $A "$TMPBASE"; names "ended in a folder above: the named path is the route's own" "$R1"

if command -v cygpath >/dev/null 2>&1; then
  fresh; rec 01 open "session: $A"
  end_session $A "$(cygpath -w "$P" | sed 's/\\/\\\\/g')"
  names "a Windows cwd with escaped backslashes" "$R1"
else
  echo "SKIP (a Windows cwd with escaped backslashes): no cygpath"
fi

# --- The time budget --------------------------------------------------------
fresh
i=100
while [ $i -lt 300 ]; do rec $i frozen "session: $B"; i=$((i + 1)); done
rec 300 open "session: $A"
t0="$(date +%s%N)"; end_session $A; t1="$(date +%s%N)"
ms=$(((t1 - t0) / 1000000))
names "201 records: the own one is found" "iterations/iteration-300.md"
if [ "$ms" -lt "$BUDGET_MS" ]; then good "201 records in $ms ms, under $BUDGET_MS"
else bad "201 records under $BUDGET_MS ms" "took $ms ms"; fi

# --- The flag at a repository's root ----------------------------------------
# same <case> <text>: the root flag holds exactly that text
same() {
  if [ -f "$F" ] && [ "$(cat "$F")" = "$2" ]; then good "$1"; else bad "$1" "rewritten or gone"; fi
}
OLD="$(printf '<!-- ensemble-litter-flag -->\n# LITTER FLAG \342\200\224 dirty working tree at session end (2026-01-01)\n\nA session ended with uncommitted changes in this tree.')"

if command -v git >/dev/null 2>&1; then
  fresh; F="$P/LITTER-FLAG.md"
  git -C "$P" init -q; echo x > "$P/file"
  end_session $A
  if [ ! -f "$F" ]; then good "a session ending in a dirty tree writes no root flag"
  else bad "a session ending in a dirty tree writes no root flag" "a flag was written"; fi
  printf '%s\n' "$OLD" > "$F"
  end_session $A; same "an earlier copy's root flag is left as it is in a dirty tree" "$OLD"
  rm -f "$P/file"; echo LITTER-FLAG.md > "$P/.git/info/exclude"
  end_session $A; same "and in a clean one" "$OLD"
  echo x > "$P/file"; echo 'written by hand' > "$F"
  end_session $A; same "a root flag written by hand is left as it is" "written by hand"
else
  echo "SKIP (a repository's root): no git"
fi

fresh; F="$P/LITTER-FLAG.md"; printf '%s\n' "$OLD" > "$F"
end_session $B "$TMPBASE"; same "a nested repository's root flag survives a session ending above it" "$OLD"

# --- The hook's settings entry ----------------------------------------------
if grep -A 2 'session-end-litter-flag\.sh' "$HERE/../../settings.json" | grep -q '"timeout": 5[[:space:]]*$'; then
  good "settings.json gives the hook 5 seconds"
else bad "settings.json gives the hook 5 seconds" "no such timeout on its entry"; fi

echo ""
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
