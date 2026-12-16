---
name: planning-meeting
description: Run a priority-validation planning meeting for a studio/topic — gather worktrees, unblocked beads, unfinished followups, and the last 5 finished tasks, then validate what should come first.
---

# Planning Meeting

Use when the operator asks for a **planning meeting** for a studio, repo, or topic (e.g. "planning meeting for ndivisible"). Produces a structured, evidence-backed review — it does not close beads or launch work.

## Inputs
- `studio-or-topic`: the studio name (e.g. `ndivisible`, `ml-rnd`, `trading`) or a repo/topic id. Resolve it:
  - If it names a studio, find the repo (e.g. `ndv-shorts` studio → app repo; check `~/studios/<name>/` and `git worktree list`).
  - If it names a repo, use that path directly.
  - Confirm the checkout with the operator if ambiguous.

## Steps
1. **Worktrees** — `git worktree list` (with `git status --short` for each dirty one) from the main checkout. Note stale/dirty ones.
2. **Open beads** — `bd list --status open --json` and `bd ready -n 40`. Count by priority. Note in-progress.
3. **Blocked / needs-human** — `bd list --status blocked`, `bd list -l human` / `-l decide`. These are the taste/strategy gates.
4. **Last 5 finished** — `bd list --status closed --limit 30 --json`, sort by `closed_at` desc, take 5.
5. **Unfinished followups** — in-progress/stalled beads, blocked beads, dirty/untracked files in the tree, and any `human`/`decide` beads. Also check `~/studios/<name>/` for a `runs/`/`tickets/` trail if the studio has one.
6. **Validate priorities** — for the top ready/P0/P1 items, check:
   - is it still valid against recent commits? (is the underlying gap closed?)
   - does something higher-priority (blocked P0 bug, decide card) actually outrank it?
   - is it a "new work" candidate (e.g. a gap surfaced by finished work)?
7. **Output** — a meeting note with sections: **Worktrees** / **Unblocked beads (top ~10)** / **Blocked or needs-human** / **Last 5 finished** / **Followups & unfinished** / **Priority validation** (what should come first, and why; what is now stale/low-priority; what is new work to consider).

## Rules
- Report only. Do **not** close, start, or re-prioritize beads, or launch sessions — that is the operator's call.
- Ground every claim in tool output; if a step errors or the studio is unrecognized, say so and ask.
- Keep output tight: tables for beads, short bullets elsewhere.
