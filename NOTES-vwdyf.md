# repos-vwdyf — lane-unlock scripts are operator-only (never Lead-granted)

Branch `vwdyf-human-only` (base `origin/main` a9238ae). Scope: lane-approve
/ lane-revoke scripts must run only from an operator-accepted `/decide --run`
card, never via `deploy-run.ts --grant`. Acceptance: the hardened script's
`--dry` prints the rows and exits without writing; the hardened script against a
throwaway sqlite file writes exactly the inlined rows in one transaction and
writes nothing if any statement fails; the revoke script undoes the unlock.

Operator decision: repos-ircz5 "DECISION accept C" (Accept forgeable cards),
author `operator`, 2026-12-05T20:37:18Z. Follow-up P2 repos-fu3eg (signed
accepts) is NOT in scope.

## Changes

| file | change |
| --- | --- |
| `skills/deploy-agent/human-only.txt` | added one line: `\blane-(approve|revoke)\b` (after the `\bgh\b[^\n]*\bapi\b` line) so `deploy-run.ts --grant` refuses lane-approve/revoke scripts before any review |
| `skills/human-gate-post-webui/decide.ts` | `HUMAN_ONLY` is now exported (was a module-local constant) so the grant path reads the same list — decision and grant paths can no longer drift |
| `skills/deploy-agent/deploy-run.ts` | `realDeps().humanOnlyFile` now imports `HUMAN_ONLY` from `decide.ts` instead of re-deriving the path with `join(dirname(import.meta.path), "human-only.txt")` — one list, one definition |
| `skills/deploy-agent/grant.test.ts` | +2 tests: (a) a lane-approve and a lane-revoke script are both refused by `--grant` before review, with nothing executed; (b) `realDeps().humanOnlyFile` is the same path `decide.ts` reads |
| `skills/human-gate-post-webui/run-card-gate.test.ts` | +2 tests: (a) a lane-approve script is accepted by `decide ask --run --dry` and its refusal never points at `--grant`; (b) the acceptance criterion end-to-end — the hardened `cards/operator-unlocks-2026-12-05.sh` itself goes through `decide ask --run --dry` and gets a `Run: <path> sha256: <64-hex>` line |
| `cards/operator-unlocks-2026-12-05.sh` (new) | hardened unlock script; see below |
| `cards/operator-unlocks-2026-12-05-revoke.sh` (new) | hardened revoke/undo script; see below |

`.vwdyf-input/` is the source of truth and was not modified. Rows were inlined
byte-for-byte — see "Row identity" below.

### Hardened scripts

Both scripts:
- `set -euo pipefail` (previously absent — a failing row would not stop the script, and `set -e` alone would not catch a mid-transaction failure without `-bail`)
- one `sqlite3 ~/vault/ledger.db -bail` call with a single `BEGIN; … COMMIT;` heredoc — all rows land in one transaction (previously 3-4 separate `sqlite3` invocations, each an implicit transaction of its own)
- `--dry` mode: prints the full SQL to stdout and exits 0 without writing anything
- unknown flags are refused with exit 2 before anything is written (a misspelled `--dry` can never fall through to a real write)
- `# undo:` line naming the sibling script (required by the card/grant paths)
- qo8bx issue_id stays `repos-89ta` (not the qo8bx bead id) — unchanged from the original scripts

Unlock script writes 19 rows: qo8bx 2 (`.claude/projects`, `.pi/agent/sessions`),
dw82e 15 (14 from `lane-approve-all.sql` + 1 added by DX for the 34jd0 leftover,
`lib/youtube-ingest`), u0jt2 2 (`.pi/agent/models.json`, `.pi/agent/settings.json`).
Revoke script writes the 19 matching `lane-revoke` rows.

## Tests (`bun test skills/deploy-agent skills/human-gate-post-webui`)

```
 73 pass
 0 fail
303 expect() calls
Ran 73 tests across 7 files.
```

Baseline before any changes was 69 pass / 0 fail (7 files). New: 2 grant-path
tests + 2 `--run` acceptance tests = 73.

Also exercised directly (not part of `bun test`, because they touch a sqlite
file):
- `--dry`: prints the rows, exits 0, no database file is created or modified
- throwaway db (`/work/vwdyf-test/…`, removed after): unlock writes exactly the
  19 rows above, one transaction
- mid-transaction failure (trigger aborts on the `specs` row): script exits
  non-zero and the table holds 0 rows — nothing persisted
- revoke after unlock: 19 matching `lane-revoke` rows; revoke mid-transaction
  failure (trigger aborts on the `src` row): exit non-zero, 0 rows persisted

## `--as-user` finding (card path, sqlite3-only script)

Read from source (`skills/deploy-agent/deploy-run.ts`) and tests only; never
run against real infrastructure:

- `--as-user` is a **bare boolean flag** (`argv.includes("--as-user")`), in the
  flag allow-list (`--repo/--dry/--as-user/--grant/--script`), and it is handled
  on **both** paths.
- Card path: `main()` computes `asUser` before the grant/card branch, and the
  exec is `d.exec(p, asUser)` — with `--as-user`,
  `execArgv` returns `["bash", "-c", <script bytes>]` (not
  `sudo -n ROOT_WRAPPER …`), so the exact hashed bytes the card pinned run as
  the **invoking user** with no sudo and no root. The `--as-user` flag is **not
  refused for card runs**.
- `skills/deploy-agent/deploy-run.test.ts` asserts this at the unit level:
  the exec is handed `asUser=true` and the log line says the invoking user, not
  root (`--as-user runs the same bytes without sudo and logs the user`).
  `grant.test.ts` asserts the same behavior on the grant path.
- `skills/deploy-agent/SKILL.md` documents the discipline: use `--as-user` only
  when every step in the script is `sudo -u <you>` (no root step), so nothing
  silently fails behind an `|| echo`. The hardened unlock script has **no root
  step at all** (plain `sqlite3` against `~/vault/ledger.db`, HOME-relative),
  so the no-root-step condition holds by construction.
- Caveats noted for the operator, not changed by this PR: with `--as-user`, no
  root-owned wrapper re-checks the hash/fence/undo at exec time — the queue
  path was already pinned and verified by `plan()` (sha256 vs the card's
  `Run:` line, fences, undo line) before exec, and `--as-user` is not a grant
  path at all (it never appears as `--grant`; the refusal lives in
  `grantRun()`). `bash -c <text>` also means the script's stdin/output are the
  invoking process's, and the undo log line names the invoking user.

Bottom line: `deploy-run.ts <card> --as-user` works for the sqlite3-only lane
unlock script with no root step. No narrower path needed.

## Row identity (old vs inlined)

The hardened scripts inlined the rows byte-for-byte. Verified mechanically:

- dw82e approve rows: all **14** `INSERT INTO issue_events (issue_id, …) VALUES (…)` lines from `lane-approve-all.sql` (the APPROVE section, `-- APPROVE`…`-- END APPROVE`) appear byte-for-byte in `cards/operator-unlocks-2026-12-05.sh`. No line was added, removed or reformatted; nothing outside the section was touched.
- Inline rows (qo8bx 2 + u0jt2 2): the `('repos-89ta',…)` / `('repos-u0jt2',…)` VALUES text is byte-identical to the original script's lines (trailing `;"` removed only because the original called `sqlite3` inline and the hardened script keeps `sqlite3` out of the string; the row content is unchanged). qo8bx rows keep `issue_id` `repos-89ta`.
- 34jd0 leftover: `('repos-dw82e','operator','note','lane-approve /home/aaron/lib/youtube-ingest')` inlines identically (original single-line INSERT in the original script; now its own statement — row content unchanged).
- revoke rows: the same 14 dw82e lines appear byte-for-byte in `cards/operator-unlocks-2026-12-05-revoke.sh`; the qo8bx/u0jt2/youtube-ingest revoke rows are byte-identical to the original revoke script's rows.
- Multiset equality (parsed issue_id+payload): old vs new **match** — 19/19 on both scripts. `bun test` plus the mechanical check in this file both pass.

Diff of approve rows: **identical** (empty diff; see per-line checks above).

## Commit status — BLOCKED in this sandbox

`NOTES-vwdyf.md`, the two cards, the four source/test files and
`human-only.txt` are all in the worktree, but the commit could not be made:

- `.git` in `/work` is a character special device (`crw-rw-rw- 1 nobody nogroup 1, 3`), not a directory — the worktree is its own ext4 mount (`/dev/nvme0n1p1 on /work type ext4 (rw,nosuid,nodev,relatime)`) with a devtmpfs mounted at `.git`.
- `git status` / `git rev-parse HEAD` both fail with `fatal: not a git repository … Stopping at filesystem boundary`. No other git repository exists on this machine (`find` for `.git` returns only `/work/.git`, and it is the broken device).
- A commit was not fabricated (no `git init`, no fake `.git`, no commit against another directory).

To finish once the worktree is in a working git checkout:

```bash
git -C <worktree> switch -c vwdyf-human-only origin/main   # if the branch does not exist yet
git add cards/operator-unlocks-2026-12-05.sh cards/operator-unlocks-2026-12-05-revoke.sh \
  skills/deploy-agent/human-only.txt skills/deploy-agent/deploy-run.ts \
  skills/deploy-agent/grant.test.ts skills/human-gate-post-webui/decide.ts \
  skills/human-gate-post-webui/run-card-gate.test.ts NOTES-vwdyf.md
git commit -m "repos-vwdyf: lane-approve/revoke scripts are operator-only"
```

Then place the cards where the operator expects them and run only via the
operator's pinned `/decide --run` card (never `deploy-run.ts --grant`).
