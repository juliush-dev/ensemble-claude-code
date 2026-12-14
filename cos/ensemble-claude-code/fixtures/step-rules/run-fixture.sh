#!/usr/bin/env bash
# Regression fixture for hooks/inject-step-rules.sh (and its compaction/SessionEnd
# marker lifecycle in session-start-cue.sh and session-end-litter-flag.sh).
# Runs self-contained against a temp workspace; exits 0 on all-pass, 1 on failure.
# ASCII, LF.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
hook="$script_dir/../../hooks/inject-step-rules.sh"
cue_hook="$script_dir/../../hooks/session-start-cue.sh"
end_hook="$script_dir/../../hooks/session-end-litter-flag.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp/tmp"
mkdir -p "$TMPDIR"

# Seed synthetic project files
mkdir -p "$tmp/proj/inbox/interactions" "$tmp/proj/pursuits/live" "$tmp/proj/pursuits/closed"
printf '# Notes\nJust a regular doc.\n' > "$tmp/proj/notes.md"
printf '# Situation\nSnapshot as of 2026-12-14.\n' > "$tmp/proj/Situation.md"
printf '# Aim\nLive wish.\n' > "$tmp/proj/Aim.md"
printf '# Registry\n- unit-a: live.\n' > "$tmp/proj/Registry.md"
printf '# Constitution\nLiving bounds.\n' > "$tmp/proj/Constitution.md"
printf '# Handoff\nCurrent pickup.\n' > "$tmp/proj/Handoff.md"
printf '# Gaps\nOne open gap.\n' > "$tmp/proj/Gaps.md"
printf '# Contract\nstatus: live\n' > "$tmp/proj/pursuits/live/contract.md"
printf -- '---\nstatus: frozen\n---\n# Closed Contract\nEvidence.\n' > "$tmp/proj/pursuits/closed/contract.md"
printf '# Call 2026-12-11\nPrimary record.\n' > "$tmp/proj/inbox/interactions/2026-12-11_call.md"
printf '# Interactions README\nGuide.\n' > "$tmp/proj/inbox/interactions/README.md"

pass=0
fail=0

assert_empty() {
  local name=$1 out=$2
  if [ -z "$out" ]; then
    pass=$((pass + 1))
    printf 'PASS: %s\n' "$name"
  else
    fail=$((fail + 1))
    printf 'FAIL: %s (expected empty, got: %s)\n' "$name" "$out"
  fi
}

assert_contains() {
  local name=$1 out=$2 needle=$3
  if [[ "$out" == *"$needle"* ]]; then
    pass=$((pass + 1))
    printf 'PASS: %s\n' "$name"
  else
    fail=$((fail + 1))
    printf 'FAIL: %s (expected %s, got: %s)\n' "$name" "$needle" "$out"
  fi
}

assert_not_contains() {
  local name=$1 out=$2 needle=$3
  if [[ "$out" != *"$needle"* ]]; then
    pass=$((pass + 1))
    printf 'PASS: %s\n' "$name"
  else
    fail=$((fail + 1))
    printf 'FAIL: %s (expected NOT to contain %s, got: %s)\n' "$name" "$needle" "$out"
  fi
}

sid="sess-step-rules-1"

# 1. Non-watched file -> silent
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/notes.md"}}' "$sid" "$tmp" | bash "$hook")
assert_empty "non-watched file is silent" "$out"

# 2. Situation.md native Read -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Situation.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Situation.md Read injects contract" "$out" "[step-rule:Situation.md]"

# 3. Second chunked Read of Situation.md within TTL -> deduped (silent)
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Situation.md"}}' "$sid" "$tmp" | bash "$hook")
assert_empty "second Read within TTL is deduped" "$out"

# 4. Different subagent (agent_id) reading Situation.md -> injects independently
out=$(printf '{"session_id":"%s","agent_id":"archivist-1","tool_name":"Read","tool_input":{"file_path":"%s/proj/Situation.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "different agent_id gets independent injection" "$out" "[step-rule:Situation.md]"

# 5. Aim.md -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Aim.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Aim.md Read injects contract" "$out" "[step-rule:Aim.md]"

# 6. Registry.md -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Registry.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Registry.md Read injects contract" "$out" "[step-rule:Registry.md]"

# 7. Constitution.md -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Constitution.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Constitution.md Read injects contract" "$out" "[step-rule:Constitution.md]"

# 8. Handoff.md -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Handoff.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Handoff.md Read injects contract" "$out" "[step-rule:Handoff.md]"

# 9. Gaps.md -> injects
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Gaps.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "Gaps.md Read injects contract" "$out" "[step-rule:Gaps.md]"

# 10. Live contract.md -> injects live contract rule
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/pursuits/live/contract.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "live contract.md injects contract rule" "$out" "[step-rule:contract.md]"

# 11. Frozen contract.md -> injects frozen rule (takes precedence)
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/pursuits/closed/contract.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "frozen contract.md injects frozen rule" "$out" "[step-rule:frozen]"

# 12. inbox/interactions record -> injects interaction-record rule
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/inbox/interactions/2026-12-11_call.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "interaction record injects contract" "$out" "[step-rule:interaction-record]"

# 13. inbox/interactions/README.md -> silent
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/inbox/interactions/README.md"}}' "$sid" "$tmp" | bash "$hook")
assert_empty "inbox/interactions/README.md is silent" "$out"

# 14. TTL expiry (ENSEMBLE_STEP_RULE_TTL=0) -> re-injects immediately
out=$(ENSEMBLE_STEP_RULE_TTL=0 bash "$hook" <<< "$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Situation.md"}}' "$sid" "$tmp")")
assert_contains "TTL=0 re-injects Situation.md" "$out" "[step-rule:Situation.md]"

# 15. Compaction via session-start-cue.sh clears markers so next Read re-injects
ENSEMBLE_LEAD_APPENDED=1 bash "$cue_hook" <<< "$(printf '{"session_id":"%s","source":"compact","cwd":"%s/proj"}' "$sid" "$tmp")" >/dev/null
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Situation.md"}}' "$sid" "$tmp" | bash "$hook")
assert_contains "post-compaction Read re-injects Situation.md" "$out" "[step-rule:Situation.md]"

# 16. SessionEnd via session-end-litter-flag.sh cleans up marker files
printf '{"session_id":"%s","cwd":"%s/proj"}' "$sid" "$tmp" | bash "$end_hook" >/dev/null
leftover=$(ls "$TMPDIR/ensemble-step-rules/$sid".* 2>/dev/null || true)
assert_empty "SessionEnd removes step-rule markers" "$leftover"

# 17. Clean Aim.md emits contract WITHOUT pre-existing drift warning
sid_clean="sess-step-rules-clean"
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/proj/Aim.md"}}' "$sid_clean" "$tmp" | bash "$hook")
assert_not_contains "clean Aim.md has no drift warning" "$out" "Pre-existing drift signal"

# 18. Drifted Aim.md emits contract PLUS pre-existing drift + scope-split guidance
mkdir -p "$tmp/bloated"
printf '# Aim\n- Old entry *(superseded 2026-10-01)*\n' > "$tmp/bloated/Aim.md"
sid_drift="sess-step-rules-drift"
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/bloated/Aim.md"}}' "$sid_drift" "$tmp" | bash "$hook")
assert_contains "drifted Aim.md includes Pre-existing drift signal" "$out" "Pre-existing drift signal"
assert_contains "drifted Aim.md includes scope-split nomination cue" "$out" "nominate a bounded re-form pass"

# 19. Native Read on drifted Registry.md (>1500 chars) detects oversized line
long_line=$(printf 'x%.0s' $(seq 1 1600))
printf '# Registry\n- unit: %s\n' "$long_line" > "$tmp/bloated/Registry.md"
out=$(printf '{"session_id":"%s","tool_name":"Read","tool_input":{"file_path":"%s/bloated/Registry.md"}}' "$sid_drift" "$tmp" | bash "$hook")
assert_contains "Read detects drifted Registry.md (>1500 chars)" "$out" "Pre-existing drift signal"

printf '\nSummary: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
