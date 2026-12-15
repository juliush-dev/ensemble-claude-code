#!/usr/bin/env bash
# Ensemble (ensemble-claude-code) - session-level PreToolUse guard on the live
# tools: matcher mcp__playwright__.*|mcp__signed-in-browser.*|mcp__claude_ai_.*
# in settings.json.
# ASCII-only, LF line endings (the subtree's *.sh eol=lf attribute).
#
# Reads flow for the Operator, and clicking and typing on its signed-in-browser
# connection flow too on the human's word; everything else asks. A call passes
# silently only when top-level agent_type is exactly "operator" and tool_name
# is on one of the Operator's two exact-name lists below (16 signed-in-browser
# tools; 24 browser and connector read tools). A silent pass adds no allow:
# the call goes on to the ordinary permission flow (in auto mode, the
# classifier). Every other call is downgraded to an explicit ask: any write,
# any unlisted or future tool, any uncurated connector, any call from the main
# session or any other agent, and unparseable input. Never a hard block: the
# human may approve at the prompt.
#
# Fail-closed once it runs. Every path ends in ask except the two silent exits
# reached only after the input scans as one well-formed top-level JSON object
# whose top-level tool_name and agent_type each appear once as strings with no
# raw control character in any top-level string. Exact-name ask rules on known
# browser and connector writes in settings.json stay as a second layer.
#
# Top-level keys only: the awk JSON scanner tracks nesting and string state so
# keys inside tool_input cannot forge agent_type or tool_name. Re-verify the
# lists against the enumerated tool inventory on every version move.

set -u

ask() {
  cat <<JSON
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Live-reads guard: $1 Reads flow for the Operator, as do its clicks and typing in the signed-in browser; every other live call asks, and the prompt is the gate."}}
JSON
  exit 0
}

input="$(cat 2>/dev/null || true)"
[ -n "$input" ] || ask "no tool input reached the guard."

# The scanner prints three lines:
#   ok | bad                 one well-formed top-level JSON object, or not
#   tool <count> <value>     top-level tool_name keys seen, and the value
#   agent <count> <value>    top-level agent_type keys seen, and the value
# Values keep raw JSON escapes so an escaped spelling never matches a plain
# name. A raw control character in a top-level string fails closed.
parsed="$(printf '%s' "$input" | LC_ALL=C awk '
BEGIN { RS = "\001" }
{ s = s $0 }
END {
  bad = (NR > 1)
  n = length(s)
  sp = 0
  started = 0; ended = 0
  instr = 0; esc = 0; tok = ""
  inlit = 0
  expect = "key"
  strrole = ""
  curkey = ""; nkeys = 0
  nt = 0; na = 0; tv = ""; av = ""
  for (i = 1; i <= n && !bad; i++) {
    c = substr(s, i, 1)
    if (instr) {
      if (sp == 1 && c ~ /[\001-\037]/) { bad = 1; break }
      if (esc) { esc = 0; if (sp == 1) tok = tok c; continue }
      if (c == "\\") { esc = 1; if (sp == 1) tok = tok c; continue }
      if (c != "\"") { if (sp == 1) tok = tok c; continue }
      instr = 0
      if (sp == 1) {
        if (strrole == "key") { curkey = tok; nkeys++; expect = "colon" }
        else {
          if (curkey == "tool_name") tv = tok
          if (curkey == "agent_type") av = tok
          expect = "comma"
        }
      }
      tok = ""
      continue
    }
    if (inlit) {
      if (c ~ /[A-Za-z0-9.+-]/) continue
      inlit = 0
    }
    if (c == " " || c == "\t" || c == "\r" || c == "\n") continue
    if (ended) { bad = 1; break }
    if (!started) {
      if (c != "{") { bad = 1; break }
      started = 1; sp = 1; stack[1] = "{"; expect = "key"
      continue
    }
    if (sp == 1) {
      if (c == "\"") {
        if (expect == "key") strrole = "key"
        else if (expect == "value") strrole = "value"
        else { bad = 1; break }
        instr = 1; tok = ""
        continue
      }
      if (c == ":") {
        if (expect != "colon") { bad = 1; break }
        if (curkey == "tool_name") nt++
        if (curkey == "agent_type") na++
        expect = "value"
        continue
      }
      if (c == ",") {
        if (expect != "comma") { bad = 1; break }
        expect = "key"
        continue
      }
      if (c == "}") {
        if (!(expect == "comma" || (expect == "key" && nkeys == 0))) { bad = 1; break }
        sp = 0; ended = 1
        continue
      }
      if (c == "{" || c == "[") {
        if (expect != "value") { bad = 1; break }
        if (curkey == "tool_name") tv = "\002nonstring"
        if (curkey == "agent_type") av = "\002nonstring"
        sp++; stack[sp] = c
        continue
      }
      if (c ~ /[A-Za-z0-9.+-]/) {
        if (expect != "value") { bad = 1; break }
        if (curkey == "tool_name") tv = "\002nonstring"
        if (curkey == "agent_type") av = "\002nonstring"
        inlit = 1; expect = "comma"
        continue
      }
      bad = 1; break
    }
    if (c == "\"") { instr = 1; tok = ""; continue }
    if (c == "{" || c == "[") { sp++; stack[sp] = c; continue }
    if (c == "}" || c == "]") {
      if ((c == "}" && stack[sp] != "{") || (c == "]" && stack[sp] != "[")) { bad = 1; break }
      sp--
      if (sp == 1) expect = "comma"
      continue
    }
  }
  if (instr || !started || !ended || sp != 0) bad = 1
  print (bad ? "bad" : "ok")
  print "tool " nt " " tv
  print "agent " na " " av
}' 2>/dev/null)" || ask "the tool input could not be scanned."

status="$(printf '%s\n' "$parsed" | sed -n '1p')"
[ "$status" = "ok" ] || ask "the tool input is not one well-formed JSON object."

tool_line="$(printf '%s\n' "$parsed" | sed -n '2p')"
agent_line="$(printf '%s\n' "$parsed" | sed -n '3p')"

case "$tool_line" in
  "tool 1 "*) tool="${tool_line#tool 1 }" ;;
  *) ask "the tool name is missing or given more than once." ;;
esac
case "$agent_line" in
  "agent 1 "*) agent="${agent_line#agent 1 }" ;;
  *) ask "the call does not come from the Operator." ;;
esac

[ "$agent" = "operator" ] || ask "the call does not come from the Operator."

# The Operator's signed-in browser: 16 tools pass (reads, tabs, navigate,
# close, click, type, fill_form, press_key, select_option). The Operator's card
# holds irreversible acts for the human's word. drag, drop, handle_dialog,
# file_upload, evaluate, resize and any unlisted tool ask.
case "$tool" in
  mcp__signed-in-browser__browser_snapshot|\
  mcp__signed-in-browser__browser_take_screenshot|\
  mcp__signed-in-browser__browser_console_messages|\
  mcp__signed-in-browser__browser_network_requests|\
  mcp__signed-in-browser__browser_network_request|\
  mcp__signed-in-browser__browser_wait_for|\
  mcp__signed-in-browser__browser_hover|\
  mcp__signed-in-browser__browser_tabs|\
  mcp__signed-in-browser__browser_navigate|\
  mcp__signed-in-browser__browser_navigate_back|\
  mcp__signed-in-browser__browser_close|\
  mcp__signed-in-browser__browser_click|\
  mcp__signed-in-browser__browser_type|\
  mcp__signed-in-browser__browser_fill_form|\
  mcp__signed-in-browser__browser_press_key|\
  mcp__signed-in-browser__browser_select_option)
    exit 0 ;;
esac

# The Operator's read list: 24 read-shaped browser and connector tools, exact
# names. Anything not named asks.
case "$tool" in
  mcp__playwright__browser_snapshot|\
  mcp__playwright__browser_console_messages|\
  mcp__playwright__browser_network_requests|\
  mcp__playwright__browser_network_request|\
  mcp__playwright__browser_wait_for|\
  mcp__playwright__browser_close|\
  mcp__playwright__browser_resize|\
  mcp__playwright__browser_tabs|\
  mcp__playwright__browser_hover|\
  mcp__playwright__browser_take_screenshot|\
  mcp__playwright__browser_navigate|\
  mcp__playwright__browser_navigate_back|\
  mcp__claude_ai_Gmail__search_threads|\
  mcp__claude_ai_Gmail__get_thread|\
  mcp__claude_ai_Gmail__get_message|\
  mcp__claude_ai_Gmail__list_labels|\
  mcp__claude_ai_Gmail__list_drafts|\
  mcp__claude_ai_Gmail__get_draft|\
  mcp__claude_ai_Google_Drive__search_files|\
  mcp__claude_ai_Google_Drive__read_file_content|\
  mcp__claude_ai_Google_Drive__get_file_metadata|\
  mcp__claude_ai_Google_Drive__list_recent_files|\
  mcp__claude_ai_Google_Drive__get_file_permissions|\
  mcp__claude_ai_Google_Drive__download_file_content)
    exit 0 ;;
esac

ask "this tool is not on the Operator's lists (a write, or a tool no curation has classed)."
