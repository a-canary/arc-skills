# Knowledge Capture Loop — Redesign

**Date:** 2026-10-20
**Trigger:** User feedback that session_shutdown is too late for agent to act
**Related:** repos-1dx (self-improvement loop audit)

## Problem with Current Design

Current flow (in `~/.pi/agent/extensions/ke-hooks.ts`):
```
session_shutdown → JEV evaluates → print suggestion to stderr
```

Issues:
1. **Too late** — session is ending, agent can't act on the suggestion
2. **Passive** — just prints a nag, doesn't actually store anything
3. **Relies on human** — operator must manually run `ke add` later

## Redesign: Pre-Turn-Stop Parallel Knowledge Extractor

```
turn_end hook
  → JEV evaluates: "Does this turn contain durable knowledge?"
    → YES → parallel background process:
       1. Extract knowledge items from turn
       2. Call KE store script directly (ke add)
       3. Tag with session_id, turn_id, confidence
    → NO → continue
```

### Key Changes

| Aspect | Old | New |
|--------|-----|-----|
| Trigger | `session_shutdown` | `turn_end` (pre-turn-stop) |
| Timing | After last turn | After each turn |
| Action | Print suggestion | Auto-store via script |
| Blocking | No | No (parallel/detached) |
| Agent role | None | Can still use ke-tools for deep research |

### JEV Evaluation Criteria

JEV should classify whether the turn contains:
- A fix/debugging insight that took significant effort
- A discovered bug or edge case
- A design decision with rationale
- A tool/command discovery
- Performance optimization finding
- Configuration quirk or gotcha

NOT worth storing:
- Routine file reads/writes
- Simple Q&A with no new insight
- Failed attempts without learning
- Repetition of known knowledge

### Implementation Notes

1. **Hook:** Use `turn_end` event in ke-hooks.ts
2. **JEV call:** `jev-style decide` with turn content, question: "Does this turn contain durable, non-obvious knowledge worth persisting?"
3. **Threshold:** Score >= 0.7 → extract and store
4. **Extraction:** Script parses turn for knowledge items, calls `ke add` with appropriate topic/title/content
5. **Dedup:** KE should dedup on content hash or similarity before storing
6. **Cooldown:** Don't fire more than once per N seconds (avoid spamming on rapid turns)

### Agent's Role (Unchanged)

Agent can still actively use `ke-tools` (ke_search, ke_add, ke_get, ke_list) for:
- Deep research before starting work
- Retrieving specific findings
- Adding nuanced knowledge the auto-extractor missed
- Updating existing findings

The auto-extractor is a **safety net** for knowledge the agent doesn't explicitly save.

### Files to Modify

- `~/.pi/agent/extensions/ke-hooks.ts` — add turn_end handler
- `~/repos/ke/hooks/portable/` — add or modify extraction script
- Possibly `~/repos/pi-workbench/extensions/ke-hooks.ts` — sync source

### Testing

- Run a session where the agent discovers something new
- Verify turn_end hook fires
- Verify JEV evaluates correctly
- Verify knowledge is stored in KE
- Verify no duplicates on repeated sessions
