---
name: patch-safety
description: Always verify file content is fresh before calling patch to avoid stale-context failures
when: before any patch/edit tool call on a file not read in the last 2 tool calls
---

# Patch Safety

**Rule:** Never call `patch` on a file you haven't read within the last 2 tool calls.

## Pattern

```
WRONG:  (read file 10 calls ago) → patch file → [error: context mismatch]
RIGHT:  read file (tail or grep anchor) → patch file → success
```

## Quick verify (cheap)

Instead of re-reading the whole file, verify the anchor region:

```bash
grep -n "anchor text" file.md | tail -1    # confirms anchor exists
tail -20 file.md                             # confirms end state
```

## On patch failure

If patch fails with a context error:
1. Do NOT retry the same patch immediately
2. Re-read the relevant region of the file
3. Find what changed (line numbers, content drift)
4. Construct a new patch against the actual current content
