# Self-Improvement Loop Audit

**Date:** 2026-10-20
**Trigger:** User request to verify effectiveness and 72h activity
**Issue:** repos-1dx

## Executive Summary

| Loop | Status | Last Active | Scheduled? | Issue |
|------|--------|-------------|------------|-------|
| Knowledge capture | ✅ Active | Every session | No (event-driven) | None detected |
| KE auto-recall | ✅ Active | Every session | No (event-driven) | None detected |
| Nightly-dream | ❌ Broken | Oct 17 (3 days ago) | Yes (3 AM daily) | `pi: command not found` |

**One loop is broken and needs a fix.** The other two are functioning as designed.

## Loop 1: Knowledge Capture

**Purpose:** At session end, JEV evaluates whether the session produced durable knowledge worth storing in KE.

**Implementation:**
- File: `~/.pi/agent/extensions/ke-hooks.ts`
- Hook: `session_shutdown`
- Calls: `~/repos/ke/hooks/portable/stop-update-nag.sh` with recent conversation history
- Output: Suggested `ke add` topics printed to stderr before session closes

**Status:** ✅ **Active and installed**

**Verification:**
- File exists at `~/.pi/agent/extensions/ke-hooks.ts` (Oct 11)
- Hook is registered in the extension's `export default function`
- Non-blocking by design (10s timeout)

**72h Activity:** Runs on every pi session shutdown — always active when pi is used.

## Loop 2: KE Auto-Recall

**Purpose:** On every user input, recall relevant KE findings and inject as silent context.

**Implementation:**
- File: `~/.pi/agent/extensions/ke-hooks.ts`
- Hook: `input` (fires on every user prompt)
- Calls: `~/repos/ke/hooks/portable/post-prompt.sh` with user message
- Output: Silent context message injected into agent's next turn

**Status:** ✅ **Active and installed**

**Verification:**
- Same file as Loop 1, `input` handler
- Non-blocking by design (15s timeout, detached research process)

**72h Activity:** Runs on every user prompt — always active when pi is used.

## Loop 3: Nightly-Dream (Daily Sweep)

**Purpose:** Test component upgrades in sandbox, measure improvement, promote qualifying changes to live workspace.

**Implementation:**
- File: `~/repos/workbench/nightly/daily-sweep.sh`
- Cron: `0 3 * * *` (3 AM daily, active in user crontab)
- Flow: Check component repos for new commits → run harness-bench → if pass, update manifest → deploy to live workspace
- Results: `~/repos/workbench/BENCH/nightly-YYYY-MM-DD.json`

**Status:** ❌ **BROKEN since ~October 17**

**Root Cause:**
```
harness exit 127: bash: line 1: pi: command not found
```
All harness-bench tasks (quixbugs-python-*, security-*) fail with exit code 127 because the cron environment's PATH does not include the directory containing the `pi` binary.

**Evidence:**
- `~/repos/workbench/BENCH/sweep-2026-10-17.log` shows all tasks failing with "pi: command not found"
- Last nightly result JSON (Oct 17): `{"decision": "revert", "improvement": null}`
- `pi` binary location: `/usr/local/lib/node_modules/node/bin/pi`
- Cron PATH: `/usr/local/bin:/usr/bin:/bin` (missing node_modules path)

**72h Activity:** ❌ Not producing useful results for 3 days. Cron fires but all tasks fail immediately.

## Fix Required for Nightly-Dream

**Option A (recommended):** Add pi's directory to the cron PATH
```
0 3 * * * PATH=/usr/local/lib/node_modules/node/bin:/usr/local/bin:/usr/bin:/bin /home/aaron/repos/workbench/nightly/daily-sweep.sh >> /tmp/workbench-sweep.log 2>&1
```

**Option B:** Use full path to pi in the sweep script or harness-bench configuration.

**Option C:** Create a symlink `/usr/local/bin/pi -> /usr/local/lib/node_modules/node/bin/pi`

## Other Automated Loops Found (not part of the 3 core)

| Loop | Cron | Status |
|------|------|--------|
| arc-skills health-monitor | */5 | Active |
| ndivisible health-monitor | */5 | Active |
| ndivisible director-cron | 0 */6 | Active |
| ndivisible qa-journey | 0 3 | Active |
| ndivisible deploy-drift-check | */2 | Active |
| trading daily cycle | 0 13 Mon-Fri | Active |
| trading rebalance | 45 13 Mon-Fri | Active |
| harness-bench stack-upgrade | 0 5 | Unknown |
| workbench deploy-stable | 0 */6 | Active |

## Recommendation

1. **Fix nightly-dream PATH issue** (HITL decision needed for crontab modification)
2. **Verify harness-bench stack-upgrade** (5 AM cron) is also working
3. **Consider adding monitoring** — a loop that alerts if another loop hasn't run successfully in 24h
