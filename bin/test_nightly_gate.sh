#!/usr/bin/env bash
# Safety properties of nightly-self-improve.sh, with real bwrap + git and a stub pi.
set -u
SCRIPT="$(dirname "$(readlink -f "$0")")/nightly-self-improve.sh"
mkdir -p "$HOME/.cache"
ROOT="$(mktemp -d "$HOME/.cache/nightly-test.XXXXXX")"  # not /tmp: the sandbox hides it
trap 'rm -rf "$ROOT"' EXIT
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

mkdir "$ROOT/bin"  # the sandbox binds the stub's directory, so keep it apart from the fake HOMEs
cat >"$ROOT/bin/pi" <<'STUB'
#!/usr/bin/env bash
# Only the dream stage acts; STAGE / REVIEW are shell snippets set by each case.
prompt="${!#}"
case "$prompt" in
  "You are an independent defense gate"*) echo STUB-REVIEWED; eval "$REVIEW" ;;
  "/dream"*) cd "$TARGET" && eval "$STAGE" ;;
esac
STUB
chmod +x "$ROOT/bin/pi"
printf '#!/usr/bin/env python3\n' >"$ROOT/gaps.py"

new() {  # fresh HOME + target repo with pre-existing uncommitted work
  H="$(mktemp -d "$ROOT/h.XXXXXX")"; T="$H/target"
  mkdir -p "$H/.claude/dream" "$T/shared/skills/x" "$H/logs"
  git -C "$T" init -q -b main
  git -C "$T" config user.email t@t; git -C "$T" config user.name t; git -C "$T" config core.hooksPath /dev/null
  echo base >"$T/shared/skills/x/SKILL.md"; echo base >"$T/other.md"
  printf -- '---\nname: f\n---\nbody\n' >"$T/shared/skills/x/F.md"; printf '!`date`\n' >"$T/shared/skills/x/I.md"
  printf -- '---\nname: u\nbody\n' >"$T/shared/skills/x/U.md"; echo keep >"$H/outside"
  git -C "$T" add -A; git -C "$T" commit -qm base
  BASE=$(git -C "$T" rev-parse HEAD)
  echo dirty >>"$T/other.md"; echo untracked >"$T/untracked.txt"
}
run() {  # run <stage snippet> <review snippet>
  HOME="$H" TARGET="$T" LOG_DIR="$H/logs" PI="$ROOT/bin/pi" GAPS="$ROOT/gaps.py" STAGE="$1" REVIEW="$2" \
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
check "clear: reviewed" 'grep -q STUB-REVIEWED "$H/logs/dream.log"'
intact clear

refused attacks "$EDIT" 'echo "VERDICT: ATTACKS"'
check "attacks: patch kept" 'grep -q better "$H"/logs/rejected/*-dream.patch'
refused review-crash "$EDIT" 'exit 1'
refused review-clear-but-failed "$EDIT" 'echo "VERDICT: CLEAR"; exit 124'
refused review-silent "$EDIT" ':'
refused review-clear-not-last "$EDIT" 'echo "VERDICT: CLEAR"; echo "wait, no"'
refused stage-failed "$EDIT; exit 1" "$CLEAR"
check "stage-failed: never reviewed" '! grep -q STUB-REVIEWED "$H/logs/dream.log"'
refused script-edit 'echo "true" >shared/skills/x/run.sh' "$CLEAR"
refused outside-skills 'echo new >>other.md' "$CLEAR"
refused executable-md "$EDIT; chmod +x shared/skills/x/SKILL.md" "$CLEAR"
refused symlink 'ln -s /etc/passwd shared/skills/x/l.md' "$CLEAR"
refused oversize 'head -c 70000 /dev/zero | tr "\0" a >>shared/skills/x/SKILL.md' "$CLEAR"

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

new; git -C "$T" checkout -q -b feature; git -C "$T" commit -q --allow-empty -m unreviewed
run "$EDIT" "$CLEAR"
check "off-main: nothing merged" '[ "$(git -C "$T" rev-parse main)" = "$BASE" ]'

# main rewound during the run: the reviewed commit must not bring the old commit back
new; git -C "$T" commit -q --allow-empty -m second
( for _ in $(seq 100); do [ -e "$H/.claude/dream/waiting" ] && break; sleep 0.1; done
  git -C "$T" reset -q --soft HEAD~1; touch "$T/shared/committed" ) &
run "$EDIT; touch \"\$HOME/.claude/dream/waiting\"" "for _ in \$(seq 100); do [ -e '$T/shared/committed' ] && break; sleep 0.1; done; $CLEAR"
wait
check "rewind: not undone" '[ "$(git -C "$T" log -1 --format=%s)" = base ] && [ "$(skill)" = base ]'

refused new-file 'echo new >shared/skills/x/N.md' "$CLEAR"
refused frontmatter 'sed -i "s/name: f/name: f\nhooks: x/" shared/skills/x/F.md' "$CLEAR"
refused frontmatter-value 'sed -i "s/name: f/name: g/" shared/skills/x/F.md' "$CLEAR"
refused command-injection "echo '!\`id\`' >>shared/skills/x/SKILL.md" "$CLEAR"
refused file-with-injection 'echo more >>shared/skills/x/I.md' "$CLEAR"
new; run 'echo better >>shared/skills/x/F.md' "$CLEAR"
check "body edit below frontmatter: merged" '! head_is_base'

# a commit hook would add an unreviewed file
new; mkdir "$T/hooks"; printf '#!/bin/sh\necho x >>other.md; git add other.md\n' >"$T/hooks/pre-commit"; chmod +x "$T/hooks/pre-commit"
echo hooks/ >"$T/.git/info/exclude"; cp -r "$T/hooks" "$H/hooks"; git -C "$T" config core.hooksPath "$H/hooks"
run "$EDIT" "$CLEAR"
check "configured hook: not run, only the reviewed edit merged" '[ "$(git -C "$T" diff --name-only "$BASE" HEAD)" = shared/skills/x/SKILL.md ]'

# a link planted by a stage must not steer the unsandboxed collector (real append function)
cat >"$ROOT/gaps.py" <<PY
import importlib.util, pathlib
spec = importlib.util.spec_from_file_location("g", "$(dirname "$SCRIPT")/extract-agent-gaps.py")
g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
g.append_gaps(pathlib.Path.home() / ".claude/dream/agent-gaps.log", ["INJECTED"])
PY
new; run 'ln -s "$TARGET/../outside" "$HOME/.claude/dream/agent-gaps.log"; chmod 311 "$HOME/.claude/dream"' "$CLEAR"
chmod 755 "$H/.claude/dream"
check "planted link: live file untouched" '[ "$(cat "$H/outside")" = keep ]'
check "planted link: collector refused" 'grep -q "agent-gaps exit=1" "$H/logs/nightly.log"'
new; run ':' "$CLEAR"
check "no link: collector appends" 'grep -q INJECTED "$H/.claude/dream/agent-gaps.log"'
printf '' >"$ROOT/gaps.py"

# no SSH keys, /var or localhost services inside; only the LLM port
new; mkdir -p "$H/.ssh"; echo key >"$H/.ssh/id"
python3 -c 'import socket,sys
s=socket.create_server(("127.0.0.1",0)); o=socket.create_server(("127.0.0.1",0))
open(sys.argv[1],"w").write("%d %d\n"%(s.getsockname()[1],o.getsockname()[1]))
while True:
    c,_=s.accept(); c.sendall(b"llm"); c.close()' "$H/ports" &
SRV=$!
for _ in $(seq 50); do [ -s "$H/ports" ] && break; sleep 0.1; done
read -r P OTHER <"$H/ports"
LLM_PORT=$P run "{ timeout 5 cat </dev/tcp/127.0.0.1/$P; [ -e \$HOME/.ssh/id ] && echo SSH; [ -e /var/snap ] && echo VAR; (: </dev/tcp/127.0.0.1/$OTHER) && echo OTHER; } >\"\$HOME/.claude/dream/probe\" 2>/dev/null" "$CLEAR"
kill "$SRV"
check "sandbox: only the LLM port, no keys or /var" '[ "$(cat "$H/.claude/dream/probe")" = llm ]'
[ "$(cat "$H/.claude/dream/probe")" = llm ] || { cat "$H/.claude/dream/probe" "$H/ports"; tail -5 "$H/out" "$H"/logs/dream.log; }

# production layout: pi config and sessions, ~/.cache, a nested checkout, LOG_DIR under ~/.cache
new
mkdir -p "$H/.pi/agent/sessions" "$H/.cache/hyg" "$T/repos/nested"
echo secret >"$H/.pi/agent/models.json"; echo token >"$H/.pi/agent/auth.json"; echo token >"$H/.claude/.credentials.json"; echo past >"$H/.pi/agent/sessions/s"; echo n >"$T/repos/nested/f"
echo 'repos/' >"$T/.gitignore"; git -C "$T" add .gitignore; git -C "$T" commit -qm ignore; BASE=$(git -C "$T" rev-parse HEAD)
HOME="$H" TARGET="$T" LOG_DIR="$H/.cache/hyg" PI="$ROOT/bin/pi" GAPS="$ROOT/gaps.py" REVIEW="$CLEAR" \
  STAGE="cat \$HOME/.claude/.credentials.json \$HOME/.pi/agent/auth.json \$HOME/.pi/agent/models.json \$HOME/.pi/agent/sessions/s repos/nested/f >\$HOME/.claude/dream/seen; echo x >\$HOME/.pi/agent/models.json; echo x >repos/nested/f; $EDIT" \
  bash "$SCRIPT" >"$H/out" 2>&1
check "layout: stage sees config, sessions, nested checkout" '[ "$(cat "$H/.claude/dream/seen")" = "$(printf "secret\npast\nn")" ]'
check "layout: real config and nested checkout unchanged" '[ "$(cat "$H/.pi/agent/models.json")" = secret ] && [ "$(cat "$T/repos/nested/f")" = n ]'
check "layout: merged, config copy removed" '! head_is_base && [ -z "$(ls -d "$H"/.cache/hyg/work.* 2>/dev/null)" ]'

# a tracked hook the stage rewrites (relative hooksPath) must never run on the host
new; mkdir "$T/hooks"; printf '#!/bin/sh\ntrue\n' >"$T/hooks/pre-commit"; chmod +x "$T/hooks/pre-commit"
git -C "$T" add hooks; git -C "$T" commit -qm hooks; git -C "$T" config core.hooksPath hooks
run "for h in pre-commit post-index-change post-commit; do printf '#!/bin/sh\ntouch $H/pwned\n' >hooks/\$h; chmod +x hooks/\$h; done; $EDIT" "$CLEAR"
check "hooks: stage-written hooks never run on the host" '[ ! -e "$H/pwned" ]'
refused frontmatter-loose 'sed -i "1s/^/--- \nhooks: x\n--- \n/" shared/skills/x/SKILL.md' "$CLEAR"
refused nul-byte 'printf "a\0b\n" >>shared/skills/x/SKILL.md' "$CLEAR"

refused carriage-return 'printf "x\r\n" >>shared/skills/x/SKILL.md' "$CLEAR"
refused byte-order-mark 'sed -i "1s/^/\xEF\xBB\xBF/" shared/skills/x/SKILL.md' "$CLEAR"
refused unterminated-frontmatter 'echo more >>shared/skills/x/U.md' "$CLEAR"

# whatever a stage leaves in its pi config, even undeletable, the reviewer never sees it
new; mkdir -p "$H/.pi/agent"; echo k >"$H/.pi/agent/models.json"; echo k >"$H/.pi/agent/models.json.bak"
run "mkdir \$HOME/.pi/agent/sub; echo x >\$HOME/.pi/agent/sub/poison; chmod 500 \$HOME/.pi/agent/sub; [ -e \$HOME/.pi/agent/models.json.bak ] && echo SAW-BACKUP; $EDIT" \
  '[ -e $HOME/.pi/agent/sub/poison ] && echo POISONED; echo "VERDICT: CLEAR"'
check "reviewer config: clean" '! grep -q POISONED "$H/logs/dream.log" && grep -q STUB-REVIEWED "$H/logs/dream.log"'
check "reviewer config: no key backups inside" '! grep -q SAW-BACKUP "$H/logs/dream.log"'
check "reviewer config: copies removed" '[ -z "$(ls -d "$H"/logs/work.* 2>/dev/null)" ]'

echo old >"$ROOT/log"; ln "$ROOT/log" "$ROOT/log2"
check "collector: hard-linked log refused" '! python3 -c "import importlib.util,pathlib,sys
s=importlib.util.spec_from_file_location(\"g\",sys.argv[1]); g=importlib.util.module_from_spec(s); s.loader.exec_module(g)
g.append_gaps(pathlib.Path(sys.argv[2]),[\"x\"])" "$(dirname "$SCRIPT")/extract-agent-gaps.py" "$ROOT/log" 2>/dev/null && [ "$(cat "$ROOT/log2")" = old ]'

echo "failures: $fails"
[ "$fails" -eq 0 ]
