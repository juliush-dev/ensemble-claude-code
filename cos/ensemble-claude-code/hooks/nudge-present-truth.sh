#!/usr/bin/env bash
# Ensemble (ensemble-claude-code) - PostToolUse nudge on Edit and Write.
# Watches maintained in-place present-truth surfaces (Aim.md, Registry.md,
# Constitution.md, Situation.md, Handoff.md, Gaps.md, COS.md, Contract.md,
# contract.md) for log-piling drift: oversized single lines (>1500 chars),
# inline superseded/changelog markers, or Situation.md edited without updating
# its snapshot date. Frozen notebooks are skipped. Never denies or asks:
# exits 0 always, no stderr, ASCII, LF.

set -u
exec 2>/dev/null
trap 'exit 0' EXIT

IFS= read -r -d '' in || true

unescape_json() {
  local s=$1
  s=${s//\\\\/\\}
  s=${s//\\\"/\"}
  printf '%s' "$s"
}

to_posix_path() {
  local p=${1//\\//}
  if [ ! -e "$p" ] && [[ $p =~ ^([A-Za-z]):/(.*)$ ]]; then
    local drv=${BASH_REMATCH[1],,}
    p="/$drv/${BASH_REMATCH[2]}"
  fi
  printf '%s' "$p"
}

check_file() {
  local raw_fp=$1
  local fp_slash=${raw_fp//\\//}
  local base=${fp_slash##*/}
  case "$base" in
    Aim.md|Registry.md|Constitution.md|Situation.md|Handoff.md|Gaps.md|COS.md|Contract.md|contract.md) ;;
    *) return 0 ;;
  esac

  local target
  target=$(to_posix_path "$fp_slash")
  [ -f "$target" ] || return 0

  local max_len=0 max_line=0 since_count=0 has_log_marker=0 is_frozen=0
  local today="" has_today=0 line_no=0 line len

  if [ "$base" = "Situation.md" ]; then
    today=$(date +%Y-%m-%d 2>/dev/null || true)
  fi

  while IFS= read -r line || [ -n "$line" ]; do
    line_no=$((line_no + 1))
    line=${line%$'\r'}
    len=${#line}
    if [ "$len" -gt "$max_len" ]; then
      max_len=$len
      max_line=$line_no
    fi
    if [ "$line_no" -le 30 ]; then
      case "$line" in
        *"status: frozen"*|*"notebook frozen"*) is_frozen=1 ;;
      esac
    fi
    case "$line" in
      *"frozen from this line on"*) is_frozen=1 ;;
      *"*(superseded"*|*"**Trued 20"*|*"**Updated 20"*|*"### Changes since"*) has_log_marker=1 ;;
    esac
    if [[ $line == *"Since 20"* ]]; then
      since_count=$((since_count + 1))
    fi
    if [ -n "$today" ] && [ "$line_no" -le 15 ] && [[ $line == *"$today"* ]]; then
      has_today=1
    fi
  done < "$target"

  [ "$is_frozen" -eq 1 ] && return 0

  local reasons=""
  if [ "$max_len" -gt 1500 ]; then
    reasons="${reasons}line ${max_line} is ${max_len} chars (>1500); "
  fi
  if [ "$has_log_marker" -eq 1 ] || [ "$since_count" -ge 3 ]; then
    reasons="${reasons}inline changelog/superseded markers found; "
  fi
  if [ "$base" = "Situation.md" ] && [ -n "$today" ] && [ "$has_today" -eq 0 ]; then
    reasons="${reasons}snapshot anchor in top 15 lines does not carry today (${today}); "
  fi

  [ -z "$reasons" ] && return 0
  reasons=${reasons%; }

  printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"[present-truth-nudge] %s shows a log-piling or partial-patch signal (%s). Check whether this is real drift rather than legitimate structure. Fix local drift in the section you edited in place (prune superseded text, reconcile affected sections); if the bloat is pre-existing across unrelated sections, do not rewrite the whole surface unasked -- keep your edit clean and nominate a bounded re-form pass for the Lead to offer."}}\n' "$base" "$reasons"
  exit 0
}

# Native Edit / Write: tool_input.file_path
re_fp='"file_path"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
if [[ $in =~ $re_fp ]]; then
  fp=$(unescape_json "${BASH_REMATCH[1]}")
  check_file "$fp"
fi
exit 0
