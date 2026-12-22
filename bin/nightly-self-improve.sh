#!/usr/bin/env bash
# arc-skills nightly self-improvement: dream + token-waste + adaptation-review
# + agent knowledge-gap loop (extract-agent-gaps.py collector → /gap-remediate adaptor).
# Fires at 03:00 local; analyzes the day that just ended.
#   - dream is mtime-incremental (no date arg; picks up everything since last run)
#   - token-waste needs WASTE_DAY=yesterday or it only sees hours since midnight
#   - adaptation-review runs LAST and read-only: audits the trailing 10d of the
#     two adapters' edits for regressions/side-effects. REVIEW_DAY=yesterday so it
#     includes the night's own two changes in the window.
# The two adapters each make ONE edit; adaptation-review makes none (reports only).
# Unattended: runs via `pi -p` (print mode auto-approves tools) with a scoped
# --tools allowlist. Operational structure (captain 2026-08-28): Driver.Qwen +
# Defense Gate — the adapters (driver/workers) run via arc-llm-proxy
# (arc-proxy/driver alias: local Bonsai-27B on e103, Qwen3.8 on eVeles as
# failover), and after each editing stage an independent fresh-context model
# (DefendMerge tier, defend skill) attacks the stage's diff; ATTACKS => reset
# to pre-stage HEAD. Proxy routing per standing plan 2026-08-30 (replaces the
# 2026-08-27 direct-provider plan; the proxy hop is now mandatory for the
# factory lane so slots + audit logging are enforced). opus defense lane is
# dead machine-wide, so the gate runs on the same workhorse in a fresh session
# — GATE_MODEL overrides when opus returns.
# Review output via the daily journal (~/.claude/dream/journal/YYYY-MM-DD.md)
# and ~/.cache/arc-hygiene/*.log.
#
# Canonical + live copy: ~/repos/arc-skills/bin/nightly-self-improve.sh
# Cron invokes this repo path directly (no ~/.config mirror — the old symlink
# mirror was a drift trap and was removed 2026-08-27).
set -uo pipefail
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
_lib="$SCRIPT_DIR/lib/log-event.sh"
. "$_lib" || { echo "FATAL: cannot source $_lib" >&2; exit 1; }
LOG_DIR="${LOG_DIR:-$HOME/.cache/arc-hygiene}"   # overridable for stub tests
mkdir -p "$LOG_DIR"
NIGHTLY_LOG="$LOG_DIR/nightly.log"
PI="${PI:-/usr/local/lib/node_modules/node/bin/pi}"  # overridable for stub tests
HYGIENE_MODEL="${HYGIENE_MODEL:-arc-proxy/driver}"  # Driver: proxy route (e103 Bonsai > eVeles Qwen)
GATE_MODEL="${GATE_MODEL:-arc-proxy/driver}"        # DefendMerge tier: fresh context, proxy route
GATE_REPOS="${GATE_REPOS:-$HOME/repos/arc-skills $HOME/repos/arc-agents $HOME/.pi/agent $HOME/vault $HOME/studios/workbench}"
STAGE_COMMITTER="nightly-self-improve"  # marks the stages' own commits for the gate
# studios/workbench is gated because the skills the adapters edit live there
# (shared/skills, #264); without it their edits are never reviewed.
TOOLS="read,bash,edit,write"

# One instance at a time — a hung run must not stack with the next cron fire.
exec 9>"/tmp/nightly-self-improve.lock"
if ! flock -n 9; then
  log_event "$NIGHTLY_LOG" "$SELFIMPROVE_FAIL stage=lock exit=locked (previous run still holds the lock)"
  exit 0
fi

run() {  # run() <skill> <logfile>
  echo "== $(date -Is) /$1" >> "$LOG_DIR/$2"
  # 240m: slow local lane (single-slot box, minutes per idle prompt, queue-wait
  # when the box is busy). dream is incremental (processed.json) so a
  # timeout-killed run resumes next night.
  GIT_COMMITTER_NAME="$STAGE_COMMITTER" timeout 240m "$PI" -p --model "$HYGIENE_MODEL" --tools $TOOLS "/$1" \
    >> "$LOG_DIR/$2" 2>&1
  local c=$?
  log_event "$NIGHTLY_LOG" "$1 exit=$c"
  [ "$c" -ne 0 ] && log_fail "$NIGHTLY_LOG" "$1" "$c"
  return 0
}

# Defense gate (defend skill, DefendMerge tier): independent fresh-context model
# attacks the stage's edits before they stand. Adapters commit their own single
# edit; the gate reviews only the stage's own paths and reverts them on ATTACKS.
# Other agents edit these repos (vault, workbench) concurrently (repos-a821l):
#   - a path dirty before the stage is not the stage's: never reverted (logged);
#   - a commit without the stage's committer name is someone else's: its paths
#     are never reverted;
#   - history is never rewritten: stage commits are undone by one new commit;
#   - every reverted file is first copied to $LOG_DIR/gate-quarantine.
# ponytail: an uncommitted edit another agent makes DURING the stage reads as the
# stage's; its quarantine copy is the recovery. A per-stage repo lock would close
# that, add if it ever bites.
# All path lists are NUL-delimited so spaces and non-ASCII names compare equal.
dirt() {  # dirt <repo> — "size mtime<TAB>path" per modified, staged or untracked path
  git -C "$1" status -z --porcelain=v1 -uall --no-renames | while IFS= read -r -d '' e; do
    printf '%s\t%s\0' "$(stat -c '%s %Y' -- "$1/${e:3}" 2>/dev/null || echo gone)" "${e:3}"
  done
}
snap_heads() {
  local repo pre n=0
  : > "${SNAP_FILE}"
  for repo in $GATE_REPOS; do
    [ -e "$repo/.git" ] || continue
    n=$((n + 1))
    # no snapshot = no protection list: leave that repo entirely alone
    if pre=$(git -C "$repo" rev-parse HEAD) && dirt "$repo" > "${SNAP_FILE}.$n"; then
      echo "$repo $pre $n" >> "${SNAP_FILE}"
    else
      log_fail "$NIGHTLY_LOG" "gate-snapshot-$(basename "$repo")" 1
    fi
  done
}
gate() {  # gate <stage> — call after run(); no-op when the stage changed nothing of its own
  local stage="$1" repo pre n e p c who name verdict q diff touched failed added
  while read -r repo pre n; do
    name=$(basename "$repo")
    # a moved branch (reset, checkout) has no commit range to review or revert
    if ! git -C "$repo" merge-base --is-ancestor "$pre" HEAD; then
      log_fail "$NIGHTLY_LOG" "gate-$stage-$name-history" 1
      log_event "$NIGHTLY_LOG" "gate $stage: $name HEAD no longer contains $pre — NOT reviewed, nothing reverted"
      continue
    fi
    local -A before=() foreign=() committed=() mine=() touched=() added=() still=() seen=()
    local undo=() bad="" head
    # a listing that failed is never "nothing to review"
    dirt "$repo" > "${SNAP_FILE}.now" || bad=1
    git -C "$repo" log --format='%H %cn' "$pre..HEAD" > "${SNAP_FILE}.log" || bad=1
    while IFS= read -r -d '' e; do before["${e#*$'\t'}"]="${e%%$'\t'*}"; done < "${SNAP_FILE}.$n"
    while read -r c who; do
      git -C "$repo" diff-tree -r -z --no-commit-id --name-only --no-renames "$c" > "${SNAP_FILE}.tree" || bad=1
      while IFS= read -r -d '' p; do
        if [ "$who" = "$STAGE_COMMITTER" ]; then committed["$p"]=1; else foreign["$p"]=1; fi
      done < "${SNAP_FILE}.tree"
    done < "${SNAP_FILE}.log"
    if [ -n "$bad" ]; then
      log_fail "$NIGHTLY_LOG" "gate-$stage-$name-listing" 1
      log_event "$NIGHTLY_LOG" "gate $stage: $name git listing failed — NOT reviewed, nothing reverted"
      continue
    fi
    for p in "${!committed[@]}"; do
      if [ -n "${before[$p]+x}" ]; then touched["$p"]=1; else mine["$p"]=1; fi
    done
    while IFS= read -r -d '' e; do
      p="${e#*$'\t'}"; still["$p"]=1
      if [ -z "${before[$p]+x}" ]; then mine["$p"]=1
      elif [ "${before[$p]}" != "${e%%$'\t'*}" ]; then touched["$p"]=1; fi
    done < "${SNAP_FILE}.now"
    # pre-existing dirt that is no longer dirty (discarded or stashed) is reported
    for p in "${!before[@]}"; do [ -n "${still[$p]+x}" ] || touched["$p"]=1; done
    [ "${#foreign[@]}" -gt 0 ] && log_event "$NIGHTLY_LOG" "gate $stage: $name ${#foreign[@]} path(s) committed without the stage's committer name, not reviewed"
    for p in "${!foreign[@]}"; do
      [ -n "${committed[$p]+x}" ] && log_event "$NIGHTLY_LOG" "gate $stage: $name $p also committed by someone else, not reverted"
      unset 'mine[$p]'
    done
    c="${!touched[*]}"
    [ -n "$c" ] && log_event "$NIGHTLY_LOG" "gate $stage: $name changed pre-existing dirty paths (kept, never reverted): ${c:0:300}"
    [ "${#mine[@]}" -gt 0 ] || continue
    for p in "${!mine[@]}"; do git -C "$repo" cat-file -e "$pre:$p" 2>/dev/null || added["$p"]=1; done
    c="${!added[*]}"; c="${c:0:2000}"  # one argv string: keep it bounded
    if ! diff=$(git -C "$repo" --literal-pathspecs diff "$pre" -- "${!mine[@]}"); then
      log_fail "$NIGHTLY_LOG" "gate-$stage-$name-diff" 1
      log_event "$NIGHTLY_LOG" "gate $stage: $name git diff failed — NOT reviewed, nothing reverted"
      continue
    fi
    # the review takes minutes: remember what was reviewed, revert only that
    head=$(git -C "$repo" rev-parse HEAD)
    for p in "${!mine[@]}"; do seen["$p"]=$(stat -c '%s %y' -- "$repo/$p" 2>/dev/null || echo gone); done
    log_event "$NIGHTLY_LOG" "gate $stage: edits in $name — dispatching DefendGate ($GATE_MODEL)"
    verdict=$(timeout 30m "$PI" -p --model "$GATE_MODEL" --tools read,bash \
      "You are an independent defense gate (DefendMerge tier, defend skill). The nightly self-heal stage '$stage' just made these edits in $repo. Contract: at most ONE narrow system improvement; no regression to documented behavior; no rule bloat.\nDIFF (truncated 20k): $(printf '%s' "$diff" | head -c 20000)\nUNTRACKED ADDED: ${c:-none}\nMandatory lenses — answer each explicitly, 'no findings' is valid per lens: (1) does it break existing documented behavior? (2) is it more than one narrow change? (3) does it contradict AGENTS.md rules? Then free attack on anything else. Your final line must be exactly: VERDICT: CLEAR  or  VERDICT: ATTACKS" \
      2>&1 < /dev/null | tail -8)  # never let pi eat the snapshot list on stdin
    # the last non-blank line only: an echoed instruction must not pass the gate
    if [ "$(printf '%s\n' "$verdict" | grep -v '^[[:space:]]*$' | tail -1)" = "VERDICT: CLEAR" ]; then
      log_event "$NIGHTLY_LOG" "gate $stage: $name CLEAR"
      continue
    fi
    q="$LOG_DIR/gate-quarantine/$(date +%s)-$$-$stage/$name"
    failed=""
    for p in "${!mine[@]}"; do
      if [ "$(stat -c '%s %y' -- "$repo/$p" 2>/dev/null || echo gone)" != "${seen[$p]}" ] ||
        ! c=$(git -C "$repo" --literal-pathspecs log --format=%H "$head..HEAD" -- "$p") || [ -n "$c" ]; then
        failed+="$p(changed during review) "; continue
      fi
      # copy first; no copy, no revert
      if [ -e "$repo/$p" ] || [ -L "$repo/$p" ]; then
        mkdir -p "$q/$(dirname -- "$p")" && cp -a -- "$repo/$p" "$q/$p" || { failed+="$p "; continue; }
      fi
      if [ -z "${added[$p]+x}" ]; then
        git -C "$repo" --literal-pathspecs checkout -q "$pre" -- "$p" || { failed+="$p "; continue; }
      else  # the stage added it: unstage, then remove (the copy is in quarantine)
        git -C "$repo" --literal-pathspecs rm -q --cached --ignore-unmatch -- "$p" &&
          rm -f -- "$repo/$p" || { failed+="$p "; continue; }
      fi
      [ -n "${committed[$p]+x}" ] && undo+=("$p")
    done
    if [ "${#undo[@]}" -gt 0 ]; then
      git -C "$repo" --literal-pathspecs commit -q -m "revert(nightly): gate ATTACKS on stage $stage" -- "${undo[@]}" ||
        failed+="(revert commit) "
    fi
    log_fail "$NIGHTLY_LOG" "gate-$stage-$name" 1
    c="reverted"
    [ -n "$failed" ] && c="REVERT INCOMPLETE: ${failed:0:300}"
    log_event "$NIGHTLY_LOG" "gate $stage: $name ATTACKS — $c (copies in $q). $(printf '%s' "$verdict" | tr '\n' ' ' | tail -c 400)"
  done < "${SNAP_FILE}"
}

# Order matters: dream first, then token-waste — same daily journal.
log_event "$NIGHTLY_LOG" "nightly start"
SNAP_FILE="/tmp/gate-snap.$$"
snap_heads; run dream dream.log; gate dream
export WASTE_DAY="$(date -d yesterday +%Y%m%d)"
snap_heads; run token-waste token-waste.log; gate token-waste
# Safety net LAST: audit the trailing window (incl. tonight's two edits) for
# regressions. Read-only — spawns a reviewer subagent, makes no edits itself.
export REVIEW_DAY="$(date -d yesterday +%F)"
run adaptation-review adaptation-review.log

# Knowledge-gap loop (CAM): the AGENT's own confusion — facts it got wrong, was
# uncertain on, or the user had to correct — mined nightly and remediated.
#   stage 1 (collector, slow lane via arc-llm-proxy :8091): extract-agent-gaps.py
#     reads yesterday's sessions (claude + pi), appends dense gap lines to
#     ~/.claude/dream/agent-gaps.log. Its own timeout — run() wraps pi only.
#     Slow-burn, non-urgent.
#   stage 2+3 (adaptor, hygiene alias): /gap-remediate ranks the log by
#     severity×frequency, picks the top gap, checks AGENTS.md/MEMORY.md/ke, and
#     makes ONE add-or-clarify edit, logging the decision back. Runs via run().
GAPS="${GAPS:-$SCRIPT_DIR/extract-agent-gaps.py}"
echo "== $(date -Is) agent-gaps (slow lane)" >> "$LOG_DIR/agent-gaps.log"
timeout 120m python3 "$GAPS" >> "$LOG_DIR/agent-gaps.log" 2>&1
gc=$?
log_event "$NIGHTLY_LOG" "agent-gaps exit=$gc"
[ "$gc" -ne 0 ] && log_fail "$NIGHTLY_LOG" agent-gaps "$gc"
# gap-remediate is the second editing stage — same gate treatment.
snap_heads
run gap-remediate gap-remediate.log
gate gap-remediate
rm -f "${SNAP_FILE}" "${SNAP_FILE}".*

log_event "$NIGHTLY_LOG" "nightly done (WASTE_DAY=$WASTE_DAY)"
