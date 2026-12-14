#!/usr/bin/env bash
# Regression fixture for hooks/nudge-present-truth.sh.
# Pure Bash, ASCII, LF. Runs against a temp directory and cleans up on exit.

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
hook="$script_dir/../../hooks/nudge-present-truth.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0
today=$(date +%Y-%m-%d)

run_case() {
  local name=$1
  local expect=$2   # "silent" or substring expected in output
  local payload=$3
  local out rc=0
  out=$(printf '%s' "$payload" | bash "$hook") || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "FAIL [$name]: exit $rc (must always exit 0)"
    fail=$((fail + 1))
    return
  fi
  if [ "$expect" = "silent" ]; then
    if [ -z "$out" ]; then
      echo "PASS [$name]"
      pass=$((pass + 1))
    else
      echo "FAIL [$name]: expected silent, got: $out"
      fail=$((fail + 1))
    fi
  else
    if [[ $out == *"$expect"* ]]; then
      echo "PASS [$name]"
      pass=$((pass + 1))
    else
      echo "FAIL [$name]: expected substring '$expect', got: $out"
      fail=$((fail + 1))
    fi
  fi
}

# 1. Non-watched file -> silent even if huge
long=$(printf 'x%.0s' {1..1800})
printf '%s\n' "$long" > "$tmp/notes.md"
run_case "non-watched-file" "silent" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/notes.md\"}}"

# 2. Clean Aim.md -> silent
printf '# Aim\n\n## Ripening\n- Short present item.\n' > "$tmp/Aim.md"
run_case "clean-aim" "silent" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Aim.md\"}}"

# 3. Oversized line in Registry.md -> nudges
printf '# Registry\n\n- %s\n' "$long" > "$tmp/Registry.md"
run_case "oversized-registry-line" "line 3 is 1802 chars (>1500)" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Registry.md\"}}"

# 4. Inline superseded marker in Constitution.md -> nudges
printf '# Constitution\n\n- Rule *(superseded 2026-10-24)* still inline.\n' > "$tmp/Constitution.md"
run_case "superseded-marker" "inline changelog/superseded markers found" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Constitution.md\"}}"

# 5. Three "Since 20" blocks in COS.md -> nudges
printf '# COS\nSince 2026-10-01 a\nSince 2026-10-02 b\nSince 2026-10-03 c\n' > "$tmp/COS.md"
run_case "three-since-blocks" "inline changelog/superseded markers found" "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$tmp/COS.md\"}}"

# 6. Frozen Contract.md with long line + superseded -> silent
printf '# Contract\nStatus: discharged 2026-10-08, notebook frozen\n%s\n*(superseded 2026-10-01)*\n' "$long" > "$tmp/Contract.md"
run_case "frozen-contract-skipped" "silent" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Contract.md\"}}"

# 7. Situation.md with today's anchor -> silent
printf '# Situation\nSnapshot as of **%s**.\nClean content.\n' "$today" > "$tmp/Situation.md"
run_case "situation-fresh-date" "silent" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Situation.md\"}}"

# 8. Situation.md with stale date -> nudges
printf '# Situation\nSnapshot as of **2026-11-01**.\nClean content.\n' > "$tmp/Situation.md"
run_case "situation-stale-date" "does not carry today ($today)" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$tmp/Situation.md\"}}"

# 9. Native Write on oversized Aim -> nudges with scope-split cue
printf '# Aim\n\n- %s\n' "$long" > "$tmp/Aim.md"
run_case "write-oversized-aim" "Aim.md shows a log-piling" "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$tmp/Aim.md\"}}"
run_case "write-scope-split-cue" "nominate a bounded re-form pass" "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$tmp/Aim.md\"}}"

echo "=== Summary: $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
