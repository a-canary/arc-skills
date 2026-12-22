#!/usr/bin/env bash
# Self-check for nightly-self-improve.sh gate(): on ATTACKS it reverts only the
# stage's own changes. Pre-existing dirt and other agents' commits survive, history
# is not rewritten, and every reverted file has a quarantine copy.
# Run: bash bin/test_nightly_gate.sh
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
chk() { [ "$2" = "$3" ] || { echo "FAIL: $1: got '$2' want '$3'" >&2; fail=1; }; }
there() { [ -e "$1" ] && echo present || echo gone; }
g() { git -C "$R" "$@"; }
mkrepo() {  # mkrepo <name>: sets R, L, pre
  R="$T/$1/repo"; L="$T/$1/logs"; mkdir -p "$R" "$L"
  g init -q; g config user.name t; g config user.email t@t
  for f in a b c d e s "sp ace" "é"; do echo "${f}0" > "$R/$f"; done
  g add -A; g commit -qm base; pre=$(g rev-parse HEAD)
}
nightly() {  # nightly <verdict> <dream-script>
  cat > "$T/pi" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *"defense gate"*) echo "VERDICT: $1" ;;
  *" /dream") cd "$R"; $2 ;;
esac
EOF
  chmod +x "$T/pi"; : > "$T/gaps.py"
  PI="$T/pi" GAPS="$T/gaps.py" LOG_DIR="$L" GATE_REPOS="$R" \
    bash "$REPO_ROOT/bin/nightly-self-improve.sh" >/dev/null 2>&1
}
quar() { find "$L/gate-quarantine" -name "$1" -type f -exec cat {} + 2>/dev/null || true; }
logged() { grep -c "$1" "$L/nightly.log" || true; }

# 1. ATTACKS with pre-existing dirt, a foreign commit, a stage commit, special names
mkrepo attack
echo b-dirty > "$R/b"; echo s-staged > "$R/s"; g add s; echo u-mine > "$R/u"
echo pre-sp > "$R/é"   # pre-existing dirt with a non-ASCII name, then committed by the stage
nightly ATTACKS '
  echo a1 > a; echo n1 > "new file"; echo sp1 > "sp ace"; git add "new file"
  git commit -qm stage -- a "new file" "sp ace" é
  echo c1 > c; echo n2 > n; rm d; echo b-stage >> b
  echo e-other > e; GIT_COMMITTER_NAME=other git commit -qm foreign -- e'
chk "stage commit reverted (a)"      "$(cat "$R/a")" a0
chk "spaced name reverted"           "$(cat "$R/sp ace")" "sp ace0"
chk "stage edit reverted (c)"        "$(cat "$R/c")" c0
chk "stage deletion restored (d)"    "$(cat "$R/d" 2>/dev/null || echo missing)" d0
chk "stage-added committed removed"  "$(there "$R/new file")" gone
chk "stage-added untracked removed"  "$(there "$R/n")" gone
chk "added file quarantined"         "$(quar n)" n2
chk "committed added quarantined"    "$(quar 'new file')" n1
chk "modified file copied"           "$(quar c)" c1
chk "foreign commit kept"            "$(g show HEAD:e)" e-other
chk "no history rewrite"             "$(g log --format=%s | grep -cxE 'stage|foreign')" 2
chk "revert committed (a)"           "$(g show HEAD:a)" a0
chk "pre-dirty non-ascii kept"       "$(cat "$R/é")" pre-sp
chk "pre-existing untracked kept"    "$(cat "$R/u" 2>/dev/null || echo missing)" u-mine
chk "pre-existing staged kept"       "$(g show :s)" s-staged
chk "pre-dirty file kept (b)"        "$(head -1 "$R/b")" b-dirty
chk "gate dispatches"                "$(logged 'dispatching DefendGate')" 1
chk "touched pre-dirt logged"        "$(logged 'pre-existing dirty paths (kept')" 1

# 2. CLEAR keeps the stage's work
mkrepo clear
nightly CLEAR 'echo a1 > a; git commit -qam stage; echo n1 > n'
chk "CLEAR keeps commit"  "$(g show HEAD:a)" a1
chk "CLEAR keeps new"     "$(cat "$R/n")" n1

# 3. touching only pre-existing dirt is logged, not gated or reverted
mkrepo touched
echo b-dirty > "$R/b"
nightly ATTACKS 'echo b-stage-longer >> b'
chk "touched-only kept"       "$(tail -1 "$R/b")" b-stage-longer
chk "touched-only not gated"  "$(logged 'dispatching DefendGate')" 0

# 4. an uncommitted-only attack makes no commit
mkrepo nocommit
nightly ATTACKS 'echo c1 > c'
chk "no revert commit"  "$(g rev-parse HEAD)" "$pre"
chk "edit reverted"     "$(cat "$R/c")" c0

# 5. a failed revert is reported, never logged as reverted
mkrepo failing
nightly ATTACKS 'echo c1 > c; : > .git/index.lock'
chk "incomplete logged"  "$(logged 'REVERT INCOMPLETE')" 1

# 6. no snapshot (no HEAD): the repo is reported and left entirely alone
R="$T/nohead/repo"; L="$T/nohead/logs"; mkdir -p "$R" "$L"; g init -q
echo mine > "$R/u"
nightly ATTACKS 'echo n1 > n'
chk "snapshot failure logged"   "$(logged 'gate-snapshot-repo' | grep -c '^[1-9]')" 1
chk "unsnapshotted dirt kept"   "$(cat "$R/u")" mine
chk "unsnapshotted stage kept"  "$(cat "$R/n")" n1

# 7. no quarantine copy, no revert
mkrepo nocopy
: > "$L/gate-quarantine"   # a file where the directory must go
nightly ATTACKS 'echo c1 > c; echo n1 > n'
chk "uncopied edit kept"  "$(cat "$R/c")" c1
chk "uncopied add kept"   "$(cat "$R/n")" n1
chk "nocopy incomplete"   "$(logged 'REVERT INCOMPLETE')" 1

# 8. a path both the stage and someone else committed is left alone and logged
mkrepo overlap
nightly ATTACKS 'echo a1 > a; git commit -qam stage; echo a2 > a; GIT_COMMITTER_NAME=other git commit -qam foreign'
chk "overlap kept"    "$(g show HEAD:a)" a2
chk "overlap logged"  "$(logged 'also committed by someone else')" 1

# 9. a refused revert commit is reported
mkrepo refused
# the stage commits, then signing is broken so the gate's own commit fails
nightly ATTACKS 'echo a1 > a; git commit -qam stage; git config commit.gpgsign true; git config gpg.program false'
chk "refused commit logged"  "$(logged 'revert commit)')" 1

# 10. a reviewer that reads stdin does not end the loop over repos
mkrepo two-a; A="$R"; mkrepo two-b; B="$R"; L="$T/two-b/logs"
cat > "$T/pi" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *"defense gate"*) cat >/dev/null; echo "VERDICT: ATTACKS" ;;
  *" /dream") echo c1 > "$A/c"; echo c1 > "$B/c" ;;
esac
EOF
PI="$T/pi" GAPS="$T/gaps.py" LOG_DIR="$L" GATE_REPOS="$A $B" \
  bash "$REPO_ROOT/bin/nightly-self-improve.sh" </dev/null >/dev/null 2>&1
chk "first repo reverted"   "$(cat "$A/c")" c0
chk "second repo reverted"  "$(cat "$B/c")" c0

# 11. a moved branch is reported, never silently passed
mkrepo moved; echo a1 > "$R/a"; g commit -qam second
nightly ATTACKS 'git reset -q --hard HEAD~1'
chk "moved HEAD logged"  "$(logged 'NOT reviewed')" 1

# 12. a symlink is copied as a link; a file that cannot be removed is reported
mkrepo link; mkdir "$R/sub"; echo k > "$R/sub/k"; g add sub; g commit -qm sub
nightly ATTACKS 'ln -s a l; echo n1 > sub/n; chmod a-w sub'
chmod u+w "$R/sub"
chk "symlink removed"        "$(there "$R/l")" gone
chk "symlink copy is a link" "$(find "$L/gate-quarantine" -name l -type l | wc -l)" 1
chk "unremovable reported"   "$(logged 'REVERT INCOMPLETE')" 1

# 13. vanished pre-existing dirt is logged; an echoed CLEAR instruction is no verdict
mkrepo vanish; echo b-dirty > "$R/b"
nightly 'ATTACKS' 'git checkout -q -- b'
chk "vanished dirt logged"  "$(logged 'pre-existing dirty paths (kept')" 1
mkrepo echoed
nightly 'CLEAR  or  VERDICT: ATTACKS' 'echo c1 > c'
chk "echoed instruction reverts"  "$(cat "$R/c")" c0

# 14. a path someone edits while the reviewer runs is not reverted over
mkrepo window
cat > "$T/pi" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *"defense gate"*) echo theirs-now > "$R/c"; echo "VERDICT: ATTACKS" ;;
  *" /dream") echo c1 > "$R/c"; echo n1 > "$R/n" ;;
esac
EOF
PI="$T/pi" GAPS="$T/gaps.py" LOG_DIR="$L" GATE_REPOS="$R" \
  bash "$REPO_ROOT/bin/nightly-self-improve.sh" </dev/null >/dev/null 2>&1
chk "late edit kept"        "$(cat "$R/c")" theirs-now
chk "untouched add reverted" "$(there "$R/n")" gone
chk "late edit reported"    "$(logged 'changed during review')" 1

# 15. a failed git listing is reported, not read as "nothing changed"
mkrepo broken
nightly ATTACKS 'echo c1 > c; echo junk > .git/index'
chk "listing failure logged" "$(logged 'git listing failed')" 1

[ "$fail" = 0 ] && echo ok
exit "$fail"
