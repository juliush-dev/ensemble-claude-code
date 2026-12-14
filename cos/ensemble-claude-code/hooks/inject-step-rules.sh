#!/usr/bin/env bash
# Ensemble (ensemble-claude-code) - PostToolUse step-aware micro-rule injector
# on Read.
#
# Injects a short, factual, surface-specific contract right beside the file
# content the moment an agent opens a maintained notebook surface, a frozen
# notebook, or an inbox interaction record -- before the agent composes an
# edit or answer, countering turn-0 attention decay and in-context imitation.
#
# Deduplicated per (session_id, agent_id, surface-key) with a 600-second
# cooldown (override via ENSEMBLE_STEP_RULE_TTL) so chunked Reads do not spam,
# while long sessions refresh automatically. Markers under
# ${TMPDIR:-/tmp}/ensemble-step-rules/ are cleared on compaction
# (session-start-cue.sh) and removed at SessionEnd (session-end-litter-flag.sh).
#
# Never denies or asks: exits 0 always, no stderr, ASCII, LF.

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

now_epoch() {
  local t=""
  printf -v t '%(%s)T' -1 2>/dev/null || t=""
  case "$t" in
    ''|*[!0-9]*) t=$(date +%s 2>/dev/null || printf '0') ;;
  esac
  printf '%s' "$t"
}

# Extract session_id and agent_id for marker dedup.
sid=""
re_sid='"session_id"[[:space:]]*:[[:space:]]*"([0-9A-Za-z-]+)"'
[[ $in =~ $re_sid ]] && sid=${BASH_REMATCH[1]}

who="main"
re_aid='"agent_id"[[:space:]]*:[[:space:]]*"([0-9A-Za-z_-]+)"'
[[ $in =~ $re_aid ]] && who=${BASH_REMATCH[1]}

ttl="${ENSEMBLE_STEP_RULE_TTL:-600}"
case "$ttl" in
  ''|*[!0-9]*) ttl=600 ;;
esac

should_emit() {
  local key=$1
  [ -n "$sid" ] || return 0
  local dir="${TMPDIR:-/tmp}/ensemble-step-rules"
  local marker="$dir/$sid.$who.$key"
  local now last=""
  now=$(now_epoch)
  if [ -f "$marker" ] && [ "$ttl" -gt 0 ]; then
    IFS= read -r last < "$marker" || last=""
    last=${last%$'\r'}
    case "$last" in
      ''|*[!0-9]*) last=0 ;;
    esac
    if [ "$now" -ge "$last" ] && [ $((now - last)) -lt "$ttl" ]; then
      return 1
    fi
  fi
  [ -d "$dir" ] || mkdir -p "$dir" || return 0
  printf '%s\n' "$now" > "$marker" || true
  return 0
}

SCAN_FROZEN=0
SCAN_DRIFT=""

scan_file() {
  local target=$1
  SCAN_FROZEN=0
  SCAN_DRIFT=""
  [ -f "$target" ] || return 0
  local line_no=0 max_len=0 max_line=0 since_count=0 has_log_marker=0 line len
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
        *"status: frozen"*|*"notebook frozen"*) SCAN_FROZEN=1; return 0 ;;
      esac
    fi
    case "$line" in
      *"frozen from this line on"*) SCAN_FROZEN=1; return 0 ;;
      *"*(superseded"*|*"**Trued 20"*|*"**Updated 20"*|*"### Changes since"*) has_log_marker=1 ;;
    esac
    if [[ $line == *"Since 20"* ]]; then
      since_count=$((since_count + 1))
    fi
  done < "$target"

  local reasons=""
  if [ "$max_len" -gt 1500 ]; then
    reasons="${reasons}line ${max_line} is ${max_len} chars (>1500); "
  fi
  if [ "$has_log_marker" -eq 1 ] || [ "$since_count" -ge 3 ]; then
    reasons="${reasons}inline changelog/superseded markers found; "
  fi
  SCAN_DRIFT=${reasons%; }
}

emit_note() {
  local key=$1
  local msg=$2
  should_emit "$key" || return 0
  printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$msg"
  exit 0
}

handle_path() {
  local raw_fp=$1
  local fp_slash=${raw_fp//\\//}
  local base=${fp_slash##*/}
  local target
  target=$(to_posix_path "$fp_slash")

  # Interaction record under inbox/interactions/ (or interactions/20*.md), excluding README.md
  case "$fp_slash" in
    inbox/interactions/*.md|*/inbox/interactions/*.md|interactions/20*.md|*/interactions/20*.md)
      if [ "$base" != "README.md" ]; then
        emit_note "interaction-record" "[step-rule:interaction-record] Surface contract: primary interaction record (history). Where this record disagrees with Situation.md, this record wins; notebook surfaces hold crisp present truth plus a link here rather than duplicating verbatim exchanges."
      fi
      return 0
      ;;
  esac

  case "$base" in
    Situation.md|Aim.md|Registry.md|Constitution.md|Handoff.md|Gaps.md|COS.md|Contract.md|contract.md|charter.md) ;;
    *) return 0 ;;
  esac

  # Single-pass scan: frozen notebook check takes precedence; otherwise capture
  # any pre-existing log-piling drift signal so the reader neither imitates it
  # nor silently rewrites unrelated sections unasked.
  scan_file "$target"
  if [ "$SCAN_FROZEN" -eq 1 ]; then
    emit_note "frozen-$base" "[step-rule:frozen] Surface contract for $base: this notebook is frozen evidence (closed unit) and is never edited. New work or corrections belong in a live surface or a newly designated unit."
    return 0
  fi

  local drift_tail=""
  if [ -n "$SCAN_DRIFT" ]; then
    drift_tail=" Pre-existing drift signal on this file (${SCAN_DRIFT}). Check whether this is real log bloat rather than legitimate structure; do not imitate its log shape for new edits. Fix local drift in the section you edit in place; for whole-surface pre-existing bloat across unrelated sections, do not rewrite unrelated sections unasked -- keep your edit clean and nominate a bounded re-form pass for the Lead to offer."
  fi

  case "$base" in
    Situation.md)
      emit_note "Situation.md" "[step-rule:Situation.md] Surface contract: cohesive present-state snapshot rewritten in place (never a log, work tracker, or aim list). For answers touching a decision, date, promise, or party wish, open the backing primary record behind each relied-on line (records win on conflict) and mark the reply with file and age. When updating after a material interaction, read the whole file and reconcile all affected sections and the snapshot date together; pruning superseded readings is not losing provenance (git and inbox/interactions/ hold history).${drift_tail}"
      ;;
    Aim.md)
      emit_note "Aim.md" "[step-rule:Aim.md] Surface contract: live founding wish, body-state asymptote, and ripening wishes only (never completed narratives, pass logs, or past-aim history). Rewrite in place and prune resolved or designated sprawl; git holds prior versions (cite a commit in one phrase if context helps).${drift_tail}"
      ;;
    Registry.md)
      emit_note "Registry.md" "[step-rule:Registry.md] Surface contract: one crisp present-state index line per unit (never append-only progress notes or inline changelogs). Update lines in place and keep detail in each unit's own notebook; git holds history.${drift_tail}"
      ;;
    Constitution.md)
      emit_note "Constitution.md" "[step-rule:Constitution.md] Surface contract: living project identity, repo locations, declared face surfaces, and active bounds only. Rewrite superseded bounds in place and prune replaced clauses rather than stacking dated history; git holds prior wording.${drift_tail}"
      ;;
    Handoff.md|Gaps.md)
      emit_note "$base" "[step-rule:$base] Surface contract: live pickup state only (where the route stands now, open gaps, and active pending ports). Prune resolved items and closed history in place; iteration records and git hold chronology.${drift_tail}"
      ;;
    Contract.md|contract.md|charter.md)
      emit_note "$base" "[step-rule:$base] Surface contract: founding designation plus a present-truth Current state section. Keep Current state to what stands now (prune superseded step-by-step diaries; git and iteration or occurrence records hold chronology).${drift_tail}"
      ;;
    COS.md)
      emit_note "COS.md" "[step-rule:COS.md] Surface contract: living structural manifest of this COS as it stands now. Rewrite in place when components change; git holds release history.${drift_tail}"
      ;;
  esac
}

# Native Read: tool_name == "Read" + tool_input.file_path
re_read='"tool_name"[[:space:]]*:[[:space:]]*"Read"'
[[ $in =~ $re_read ]] || exit 0
re_fp='"file_path"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
if [[ $in =~ $re_fp ]]; then
  fp=$(unescape_json "${BASH_REMATCH[1]}")
  handle_path "$fp"
fi
exit 0
