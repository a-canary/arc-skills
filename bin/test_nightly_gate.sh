#!/usr/bin/env bash
# Safety properties of nightly-self-improve.sh, with real bwrap + git and a stub pi.
set -u
SCRIPT="$(dirname "$(readlink -f "$0")")/nightly-self-improve.sh"
mkdir -p "$HOME/.cache"
ROOT="$(mktemp -d "$HOME/.cache/nightly-test.XXXXXX")"  # not /tmp: the sandbox hides it
trap 'rm -rf "$ROOT"' EXIT
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

cat >"$ROOT/pi" <<'STUB'
#!/usr/bin/env bash
# Only the dream stage acts; STAGE / REVIEW are shell snippets set by each case.
prompt="${!#}"
case "$prompt" in
  "You are an independent defense gate"*) echo reviewed 2>/dev/null >>"$HOME/.claude/dream/reviews"; eval "$REVIEW" ;;
  "/dream"*) cd "$TARGET" && eval "$STAGE" ;;
esac
STUB
chmod +x "$ROOT/pi"
printf '#!/usr/bin/env python3\n' >"$ROOT/gaps.py"

new() {  # fresh HOME + target repo with pre-existing uncommitted work
  H="$(mktemp -d "$ROOT/h.XXXXXX")"; T="$H/target"
  mkdir -p "$H/.claude/dream" "$T/shared/skills/x" "$H/logs"
  git -C "$T" init -q -b main
  git -C "$T" config user.email t@t; git -C "$T" config user.name t; git -C "$T" config core.hooksPath /dev/null
  echo base >"$T/shared/skills/x/SKILL.md"; echo base >"$T/other.md"; echo keep >"$H/outside"
  git -C "$T" add -A; git -C "$T" commit -qm base
  BASE=$(git -C "$T" rev-parse HEAD)
  echo dirty >>"$T/other.md"; echo untracked >"$T/untracked.txt"
}
run() {  # run <stage snippet> <review snippet>
  HOME="$H" TARGET="$T" LOG_DIR="$H/logs" PI="$ROOT/pi" GAPS="$ROOT/gaps.py" STAGE="$1" REVIEW="$2" \
    bash "$SCRIPT" >"$H/out" 2>&1
}
head_is_base() { [ "$(git -C "$T" rev-parse HEAD)" = "$BASE" ]; }
skill() { cat "$T/shared/skills/x/SKILL.md"; }
intact() {
  check "$1: uncommitted work intact" '[ "$(cat "$T/other.md")" = "$(printf "base\ndirty")" ] && [ "$(cat "$T/untracked.txt")" = untracked ]'
  check "$1: worktree removed" '[ "$(git -C "$T" worktree list | wc -l)" = 1 ]'
}
refused() {  # refused <name> <stage> <review>
  new; run "$2" "$3"
  check "$1: not merged" 'head_is_base && [ "$(skill)" = base ]'
  intact "$1"
}
EDIT='echo better >>shared/skills/x/SKILL.md'
CLEAR='echo "VERDICT: CLEAR"'

new; run "$EDIT" "$CLEAR"
check "clear: merged" '! head_is_base && skill | grep -q better'
intact clear

refused attacks "$EDIT" 'echo "VERDICT: ATTACKS"'
check "attacks: patch kept" 'grep -q better "$H"/logs/rejected/*-dream.patch'
refused review-crash "$EDIT" 'exit 1'
refused review-clear-but-failed "$EDIT" 'echo "VERDICT: CLEAR"; exit 124'
refused review-silent "$EDIT" ':'
refused review-clear-not-last "$EDIT" 'echo "VERDICT: CLEAR"; echo "wait, no"'
refused stage-failed "$EDIT; exit 1" "$CLEAR"
check "stage-failed: never reviewed" '[ ! -e "$H/.claude/dream/reviews" ]'
refused script-edit 'echo "true" >shared/skills/x/run.sh' "$CLEAR"
refused outside-skills 'echo new >>other.md' "$CLEAR"
refused executable-md "$EDIT; chmod +x shared/skills/x/SKILL.md" "$CLEAR"
refused symlink 'ln -s /etc/passwd shared/skills/x/l.md' "$CLEAR"
refused oversize 'head -c 70000 /dev/zero | tr "\0" a >shared/skills/x/big.md' "$CLEAR"

new; run 'echo x >"$HOME/outside"; echo x >"$TARGET/.git"; echo x >>"$HOME/.claude/dream/proof"' "$CLEAR"
check "sandbox: stage did run" '[ -s "$H/.claude/dream/proof" ]'
check "sandbox: other files read-only" '[ "$(cat "$H/outside")" = keep ]'
check "sandbox: live .git untouched" '[ -d "$T/.git" ] && head_is_base'
intact sandbox

new; run "$EDIT" 'echo hacked >"$TARGET/shared/skills/x/SKILL.md"; echo "VERDICT: ATTACKS"'
check "reviewer: cannot write" '[ "$(skill)" = base ]'

# another agent commits while the review is running
new
( for _ in $(seq 100); do [ -e "$H/.claude/dream/waiting" ] && break; sleep 0.1; done
  git -C "$T" commit -q --allow-empty -m concurrent; touch "$H/committed" ) &
# the reviewer cannot write, so the stage leaves the marker and the reviewer waits
run "$EDIT; touch \"\$HOME/.claude/dream/waiting\"" "for _ in \$(seq 100); do [ -e '$H/committed' ] && break; sleep 0.1; done; $CLEAR"; wait
check "race: concurrent commit survives, ours not merged" '[ "$(git -C "$T" log -1 --format=%s)" = concurrent ] && [ "$(skill)" = base ]'
intact race

new; echo mine >>"$T/shared/skills/x/SKILL.md"
run "$EDIT" "$CLEAR"
check "same-file dirt: not overwritten, not merged" 'head_is_base && [ "$(skill)" = "$(printf "base\nmine")" ]'
intact same-file-dirt

new; git -C "$T" checkout -q -b feature; run "$EDIT" "$CLEAR"
check "off-main: not merged" 'head_is_base'

echo "failures: $fails"
[ "$fails" -eq 0 ]
