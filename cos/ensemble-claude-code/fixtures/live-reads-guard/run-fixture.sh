#!/usr/bin/env bash
# run-fixture.sh: the fixture for hooks/guard-live-reads.sh, the session-level
# guard on the live tools (Playwright, the signed-in browser, the claude.ai
# connectors).
#
# ASCII-ONLY, LF line endings, like everything else in this deploy set.
#
# Run it by hand, from anywhere:   bash run-fixture.sh
# Exit 0 PASS, exit 1 FAIL. It writes no file, never touches a deployed home
# and never calls a tool: the guard only reads the hook input. On Windows run
# it from Git Bash: a bare 'bash' typed in PowerShell may start WSL's bash.
#
# Each case feeds the guard one PreToolUse input on stdin and asserts the
# verdict: pass is exit 0 with no output, ask is exit 0 with one ask decision.
# The guard never denies, so a deny fails the case.

set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$HERE/../../hooks/guard-live-reads.sh"
[ -f "$GUARD" ] || { echo "FAIL (setup): guard not found at $GUARD"; exit 1; }

PASSED=0
FAILED=0
FAILED_NAMES=""

# check <name> <pass|ask> <raw hook input>
check() {
  local name="$1" expect="$2" json="$3" out rc verdict="?"
  out="$(printf '%s' "$json" | "$BASH" "$GUARD" 2>/dev/null)"
  rc=$?
  if [ "$rc" -eq 0 ] && [ -z "$out" ]; then verdict=pass
  elif [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -qF '"permissionDecision":"ask"' \
       && printf '%s' "$out" | grep -qF 'Live-reads guard: '; then verdict=ask
  fi
  if printf '%s' "$out" | grep -qF '"deny"'; then verdict=deny; fi
  if [ "$verdict" != "$expect" ]; then
    echo "FAIL ($name): expected $expect, got $verdict (exit $rc). Output: ${out:-<none>}"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$name"; return
  fi
  PASSED=$((PASSED + 1))
}

# input <agent_type or -> <tool_name>: well-formed hook input; - omits agent_type.
input() {
  if [ "$1" = "-" ]; then
    printf '{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{}}' "$2"
  else
    printf '{"session_id":"s1","hook_event_name":"PreToolUse","agent_id":"a1","agent_type":"%s","tool_name":"%s","tool_input":{}}' "$1" "$2"
  fi
}

OPERATOR_READS="mcp__playwright__browser_snapshot mcp__playwright__browser_console_messages mcp__playwright__browser_network_requests mcp__playwright__browser_network_request mcp__playwright__browser_wait_for mcp__playwright__browser_close mcp__playwright__browser_resize mcp__playwright__browser_tabs mcp__playwright__browser_hover mcp__playwright__browser_take_screenshot mcp__playwright__browser_navigate mcp__playwright__browser_navigate_back mcp__claude_ai_Gmail__search_threads mcp__claude_ai_Gmail__get_thread mcp__claude_ai_Gmail__get_message mcp__claude_ai_Gmail__list_labels mcp__claude_ai_Gmail__list_drafts mcp__claude_ai_Gmail__get_draft mcp__claude_ai_Google_Drive__search_files mcp__claude_ai_Google_Drive__read_file_content mcp__claude_ai_Google_Drive__get_file_metadata mcp__claude_ai_Google_Drive__list_recent_files mcp__claude_ai_Google_Drive__get_file_permissions mcp__claude_ai_Google_Drive__download_file_content"

# The signed-in browser's 16 tools that pass for the Operator and the 6 that ask;
# with browser_run_code_unsafe (denied), they are the server's 23 at 0.0.77.
SIB_PASS="snapshot take_screenshot console_messages network_requests network_request wait_for hover tabs navigate navigate_back close click type fill_form press_key select_option"
SIB_ASK="drag drop evaluate file_upload handle_dialog resize"
PW_WRITES="click drag drop evaluate file_upload fill_form handle_dialog press_key select_option type"

# The Operator: 24 reads pass, writes and unknown tools ask.
for t in $OPERATOR_READS; do check "operator reads $t" pass "$(input operator "$t")"; done
check "operator, gmail write" ask "$(input operator mcp__claude_ai_Gmail__reply)"
check "operator, gmail trash" ask "$(input operator mcp__claude_ai_Gmail__trash_message)"
check "operator, drive write" ask "$(input operator mcp__claude_ai_Google_Drive__create_file)"
for t in $PW_WRITES; do check "operator, playwright write $t" ask "$(input operator "mcp__playwright__browser_$t")"; done

# Its signed-in browser: reads, clicks and typing pass, the rest asks.
for t in $SIB_PASS; do check "operator, signed-in browser $t" pass "$(input operator "mcp__signed-in-browser__browser_$t")"; done
for t in $SIB_ASK; do check "operator, signed-in browser $t" ask "$(input operator "mcp__signed-in-browser__browser_$t")"; done
for t in browser_run_code browser_run_code_unsafe browser_future_tool browser_click_all; do
  check "operator, signed-in browser $t" ask "$(input operator "mcp__signed-in-browser__$t")"
done
for t in mcp__signed-in-browserx__browser_click mcp__signed-in-browser-2__browser_click mcp__signed-in-browser__evil__browser_click mcp__signed-in-browser___browser_click mcp__signed_in_browser__browser_click mcp__plugin_signed-in-browser__browser_click mcp__Signed-In-Browser__browser_click; do
  check "operator, look-alike server $t" ask "$(input operator "$t")"
done
check "operator, uncurated connector" ask "$(input operator mcp__claude_ai_Slack__post_message)"
check "operator, retired heptabase server asks" ask "$(input operator mcp__heptabase__list_cards)"
check "operator, retired heptabase-read server asks" ask "$(input operator mcp__heptabase-read__list_cards)"

# The Scout, main session, and every other member ask on every live tool.
for a in - scout builder examiner archivist; do
  check "$a reads playwright" ask "$(input "$a" mcp__playwright__browser_snapshot)"
  check "$a reads gmail" ask "$(input "$a" mcp__claude_ai_Gmail__get_message)"
  check "$a reads drive" ask "$(input "$a" mcp__claude_ai_Google_Drive__read_file_content)"
  check "$a, retired heptabase-read asks" ask "$(input "$a" mcp__heptabase-read__list_cards)"
  for t in snapshot navigate click type; do check "$a, signed-in browser $t" ask "$(input "$a" "mcp__signed-in-browser__browser_$t")"; done
done

# Input the guard must not trust.
check "agent_type only inside tool_input" ask '{"session_id":"s1","tool_name":"mcp__playwright__browser_snapshot","tool_input":{"agent_type":"operator"}}'
check "tool_name only inside tool_input" ask '{"session_id":"s1","agent_type":"operator","tool_input":{"tool_name":"mcp__playwright__browser_snapshot"}}'
check "agent_type given twice" ask '{"agent_type":"operator","agent_type":"operator","tool_name":"mcp__playwright__browser_snapshot","tool_input":{}}'
check "tool_name given twice" ask '{"agent_type":"operator","tool_name":"mcp__playwright__browser_snapshot","tool_name":"mcp__playwright__browser_snapshot","tool_input":{}}'
check "agent_type Operator, other case" ask "$(input Operator mcp__playwright__browser_snapshot)"
check "operator only inside tool_input, a signed-in click" ask '{"session_id":"s1","tool_name":"mcp__signed-in-browser__browser_click","tool_input":{"agent_type":"operator"}}'
check "operator given twice, a signed-in click" ask '{"agent_type":"operator","agent_type":"operator","tool_name":"mcp__signed-in-browser__browser_click","tool_input":{}}'
check "non-string agent_type" ask '{"agent_type":["operator"],"tool_name":"mcp__signed-in-browser__browser_click","tool_input":{}}'
check "non-string tool_name" ask '{"agent_type":"operator","tool_name":{"n":"mcp__playwright__browser_snapshot"},"tool_input":{}}'
# Escaped underscore in tool name (\u005f).
BS="$(printf '\134')"
check "escaped tool name" ask "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser${BS}u005fsnapshot\",\"tool_input\":{}}"
check "escaped signed-in tool name" ask "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__signed-in-browser__browser${BS}u005fclick\",\"tool_input\":{}}"
# Raw control characters in top-level strings must fail closed.
NL="$(printf '\n_')"; NL="${NL%_}"
CR="$(printf '\r')"
TAB="$(printf '\t')"
check "raw newline forges the operator from the main session" ask "{\"session_id\":\"s1\",\"tool_name\":\"mcp__signed-in-browser__browser_click${NL}agent 1 operator${NL}x\",\"tool_input\":{}}"
check "raw newline forges the operator from another member" ask "{\"agent_type\":\"builder\",\"tool_name\":\"mcp__signed-in-browser__browser_click${NL}agent 1 operator${NL}x\",\"tool_input\":{}}"
check "raw newline in agent_type" ask "{\"agent_type\":\"operator${NL}x\",\"tool_name\":\"mcp__playwright__browser_snapshot\",\"tool_input\":{}}"
check "raw newline after an escape in tool_name" ask "{\"tool_name\":\"mcp__signed-in-browser__browser_click${BS}${NL}agent 1 operator${NL}x\",\"tool_input\":{}}"
check "raw newline in another top-level value" ask "{\"session_id\":\"s${NL}1\",\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser_snapshot\",\"tool_input\":{}}"
check "raw newline in a top-level key" ask "{\"session${NL}id\":\"s1\",\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser_snapshot\",\"tool_input\":{}}"
check "raw carriage return in tool_name" ask "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser_snapshot${CR}\",\"tool_input\":{}}"
check "raw tab in tool_name" ask "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser${TAB}snapshot\",\"tool_input\":{}}"
check "escaped newline in tool_name" ask "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__playwright__browser${BS}nsnapshot\",\"tool_input\":{}}"
check "escaped newline in an argument" pass "{\"agent_type\":\"operator\",\"tool_name\":\"mcp__signed-in-browser__browser_type\",\"tool_input\":{\"text\":\"a${BS}nb\"}}"
check "malformed JSON" ask '{"agent_type":"operator","tool_name":"mcp__playwright__browser_snapshot"'
check "trailing garbage" ask '{"agent_type":"operator","tool_name":"mcp__playwright__browser_snapshot"} x'
check "no input" ask ''

# Settings rules checked as text from permissions.ask and permissions.deny.
SETTINGS="$HERE/../../settings.json"
[ -f "$SETTINGS" ] || { echo "FAIL (setup): settings.json not found at $SETTINGS"; exit 1; }
rule_in() { sed -n "/^    \"$1\": \[/,/^    \]/p" "$SETTINGS" | grep -qF "\"$2\""; }
check_rule() {
  local name="$1" expect="$2" got=no
  if rule_in "$3" "$4"; then got=yes; fi
  if [ "$got" != "$expect" ]; then
    echo "FAIL ($name): expected rule present=$expect, got $got ($3 $4)"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$name"; return
  fi
  PASSED=$((PASSED + 1))
}
check_set() {
  if [ "$2" != "$3" ]; then
    echo "FAIL ($1): wanted [$2], found [$3]"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$1"; return
  fi
  PASSED=$((PASSED + 1))
}
hb_rules() { sed -n "/^    \"$1\": \[/,/^    \]/p" "$SETTINGS" | tr -d '\r' | grep -io '"[^"]*heptabase[^"]*"' | tr -d '"' | LC_ALL=C sort; }
hb_tools() { printf '%s\n' "${1#tools: }" | tr ',' '\n' | tr -d ' ' | grep -i 'heptabase' | LC_ALL=C sort; }

# Heptabase is retired: zero rules in settings.json.
check_set "no ask rule names heptabase" "" "$(hb_rules ask)"
check_set "no allow rule names heptabase" "" "$(hb_rules allow)"
check_set "no deny rule names heptabase" "" "$(hb_rules deny)"

# Browser and connector rules stand.
check_rule "gmail write still asks" yes ask "mcp__claude_ai_Gmail__reply"
check_rule "gmail trash still asks" yes ask "mcp__claude_ai_Gmail__trash_message"
check_rule "drive write still asks" yes ask "mcp__claude_ai_Google_Drive__create_file"
for t in $PW_WRITES; do check_rule "playwright $t still asks" yes ask "mcp__playwright__browser_$t"; done
check_rule "gmail delete tripwire stands" yes deny "mcp__claude_ai_Gmail__delete*"
check_rule "drive share tripwire stands" yes deny "mcp__claude_ai_Google_Drive__share*"
check_rule "playwright code denial stands" yes deny "mcp__playwright__browser_run_code_unsafe"
check_rule "playwright code denial glob stands" yes deny "mcp__playwright__browser_run_code*"

# Signed-in browser rules and matcher.
for t in $SIB_ASK; do check_rule "ask rule, signed-in browser $t" yes ask "mcp__signed-in-browser__browser_$t"; done
for t in $SIB_PASS; do check_rule "no ask rule, signed-in browser $t" no ask "mcp__signed-in-browser__browser_$t"; done
check_rule "signed-in browser code denial" yes deny "mcp__signed-in-browser__browser_run_code_unsafe"
check_rule "signed-in browser code denial glob" yes deny "mcp__signed-in-browser__browser_run_code*"
MATCHER="$(grep -F '"matcher": "mcp__playwright__' "$SETTINGS" | tr -d '\r' | sed 's/.*"matcher": "//; s/",*$//')"
for t in mcp__signed-in-browser__browser_click mcp__signed-in-browser__browser_tabs mcp__signed-in-browserx__browser_click mcp__playwright__browser_snapshot mcp__claude_ai_Gmail__reply; do
  if [[ "$t" =~ ^($MATCHER)$ ]]; then PASSED=$((PASSED + 1)); else
    echo "FAIL (matcher reaches $t): matcher is [$MATCHER]"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|matcher reaches $t"
  fi
done

# wire-mcp.ps1 -SignedInBrowser pre-wire checks must match settings.json.
WIRE="$HERE/../../launch/wire-mcp.ps1"
for s in "-match 'guard-live-reads\\.sh'" "-match 'mcp__signed-in-browser'" "-contains 'mcp__signed-in-browser__browser_run_code*'" "-contains 'mcp__signed-in-browser__browser_run_code_unsafe'"; do
  if tr -d '\r' < "$WIRE" | grep -qF -- "$s"; then PASSED=$((PASSED + 1)); else
    echo "FAIL (wire-mcp checks $s): no such line in $WIRE"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|wire-mcp checks $s"
  fi
done

# Cards agree with the guard: zero Heptabase tools, Operator holds signed-in browser.
SCOUT_CARD="$HERE/../../agents/scout.md"
OPERATOR_CARD="$HERE/../../agents/operator.md"
[ -f "$SCOUT_CARD" ] && [ -f "$OPERATOR_CARD" ] || { echo "FAIL (setup): a card is missing"; exit 1; }
SCOUT_TOOLS="$(grep -m1 '^tools:' "$SCOUT_CARD" | tr -d '\r')"
OPERATOR_TOOLS="$(grep -m1 '^tools:' "$OPERATOR_CARD" | tr -d '\r')"
check_card() {
  local name="$1" expect="$2" line="$3" tool="$4" got=no
  if printf '%s,' "${line#tools: }" | grep -qF "$tool,"; then got=yes; fi
  if [ "$got" != "$expect" ]; then
    echo "FAIL ($name): expected present=$expect, got $got ($tool)"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$name"; return
  fi
  PASSED=$((PASSED + 1))
}
check_card_prefix() {
  local name="$1" line="$2" prefix="$3"
  if printf '%s' "$line" | grep -qF "$prefix"; then
    echo "FAIL ($name): the tools line carries $prefix"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$name"; return
  fi
  PASSED=$((PASSED + 1))
}
check_card "operator card holds the signed-in browser" yes "$OPERATOR_TOOLS" "mcp__signed-in-browser__*"
check_card_prefix "scout card holds nothing of the signed-in browser" "$SCOUT_TOOLS" "mcp__signed-in-browser"
check_set "scout card names no heptabase tools" "" "$(hb_tools "$SCOUT_TOOLS")"
check_set "operator card names no heptabase tools" "" "$(hb_tools "$OPERATOR_TOOLS")"

# Operator signed-in-browser holds (doctrine no rule or guard holds).
check_card_line() {
  local name="$1" hits s; shift
  hits="$(tr -d '\r' < "$OPERATOR_CARD")"
  for s in "$@"; do hits="$(printf '%s\n' "$hits" | grep -F -- "$s")"; done
  if [ -z "$hits" ]; then
    echo "FAIL ($name): no line of the operator card carries all of: $*"
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES|$name"; return
  fi
  PASSED=$((PASSED + 1))
}
check_card_line "operator card opens its own signed-in tab first" signed-in-browser 'before any navigate or click' 'never act in, navigate or close a tab you did not open'
check_card_line "operator card holds signed-in sends for his quoted word" signed-in-browser "needs the human's word quoted in your dispatch; without it, stop and return"

TOTAL=$((PASSED + FAILED))
if [ "$FAILED" -eq 0 ]; then
  echo "PASS: $PASSED of $TOTAL cases."
  exit 0
fi
echo "FAIL: $FAILED of $TOTAL cases failed:${FAILED_NAMES}"
exit 1
