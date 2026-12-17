#!/usr/bin/env bash
# Self-check for nightly-self-improve.sh gate(): on an ATTACKS verdict it reverts
# only the stage's own changes. Dirt that was there before the stage (other agents
# work in these repos concurrently) is never reset, checked out or removed.
# Run: bash bin/test_nightly_gate.sh
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
R="$T/repo"; mkdir -p "$R" "$T/logs"
g() { git -C "$R" -c user.name=t -c user.email=t@t "$@"; }
g init -q
echo a0 > "$R/a"; echo b0 > "$R/b"; echo c0 > "$R/c"; echo s0 > "$R/s"
g add a b c s; g commit -qm base
pre=$(g rev-parse HEAD)
# pre-existing dirt from another agent: a modified tracked file, a staged one, an untracked one
echo b-dirty > "$R/b"; echo s-staged > "$R/s"; g add s; echo u-mine > "$R/u"

# stub pi: /dream commits an edit to a, edits c and b uncommitted, adds n; the gate attacks
cat > "$T/pi" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *"defense gate"*) echo "VERDICT: ATTACKS" ;;
  *" /dream") cd "$R"; echo a1 > a; git -c user.name=t -c user.email=t@t commit -qam stage
              echo c1 > c; echo n1 > n; echo b-stage >> b ;;
esac
EOF
chmod +x "$T/pi"
printf 'pass\n' > "$T/gaps.py"
PI="$T/pi" GAPS="$T/gaps.py" LOG_DIR="$T/logs" GATE_REPOS="$R" \
  bash "$REPO_ROOT/bin/nightly-self-improve.sh" >/dev/null 2>&1

fail=0
chk() { [ "$2" = "$3" ] || { echo "FAIL: $1: got '$2' want '$3'" >&2; fail=1; }; }
chk "HEAD back to pre"            "$(g rev-parse HEAD)" "$pre"
chk "stage commit reverted (a)"   "$(cat "$R/a")" a0
chk "stage edit reverted (c)"     "$(cat "$R/c")" c0
chk "stage-added file moved (n)"  "$([ -e "$R/n" ] && echo present || echo gone)" gone
chk "pre-existing untracked kept" "$(cat "$R/u" 2>/dev/null || echo missing)" u-mine
chk "pre-existing staged kept"    "$(cat "$R/s")" s-staged
chk "pre-dirty file kept (b)"     "$(head -1 "$R/b")" b-dirty
# only the dream stage changed anything of its own, so only it is gated
chk "gate dispatches" "$(grep -c 'dispatching DefendGate' "$T/logs/nightly.log")" 1
grep -q 'pre-existing dirty paths (kept' "$T/logs/nightly.log" || { echo "FAIL: touched pre-dirty b not logged" >&2; fail=1; }
[ "$fail" = 0 ] && echo ok
exit "$fail"
