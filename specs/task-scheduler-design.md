# Agentic Task Scheduler Design

**Date:** 2026-10-20
**Trigger:** User feedback on crontab limitations for long agentic tasks
**Replaces:** Fixed-time crontab entries for agent/pipeline tasks

## Concept

A single 5-minute cron fires a dispatcher that:
1. Checks a task registry for overdue drivers
2. Detects system idleness
3. Starts one overdue task (sequential, not parallel)
4. Updates task status after completion

## Architecture

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  Cron (*/5)     │────▶│  dispatcher.sh   │────▶│  Task Driver    │
│  fires every    │     │  - Check registry│     │  (long-running) │
│  5 minutes      │     │  - Check load    │     │  nightly-dream, │
│                 │     │  - Pick overdue  │     │  research, etc. │
└─────────────────┘     │  - Start one     │     └─────────────────┘
                        └──────────────────┘
                                   │
                        ┌──────────▼──────────┐
                        │  task-registry.json │
                        │  - task definitions │
                        │  - last_run         │
                        │  - status           │
                        └─────────────────────┘
```

## Task Registry (`~/.scheduler/registry.json`)

```json
{
  "tasks": [
    {
      "id": "nightly-dream",
      "name": "Nightly dream sweep",
      "command": "/home/aaron/repos/workbench/nightly/daily-sweep.sh",
      "interval_minutes": 1440,
      "last_run": "2026-10-17T03:00:00Z",
      "last_success": "2026-10-14T03:00:00Z",
      "status": "idle",
      "tags": ["workbench", "sweep"],
      "env": {"PATH": "/usr/local/lib/node_modules/node/bin:/usr/local/bin:/usr/bin:/bin"}
    },
    {
      "id": "stack-upgrade",
      "name": "Harness-bench stack upgrade",
      "command": "/home/aaron/repos/harness-bench/night/stack-upgrade.py",
      "interval_minutes": 1440,
      "last_run": "2026-10-17T05:00:00Z",
      "last_success": null,
      "status": "idle",
      "tags": ["harness-bench", "upgrade"]
    }
  ]
}
```

## Dispatcher Logic (`~/.scheduler/dispatcher.sh`)

```bash
#!/bin/bash
# Runs every 5 minutes via cron
# 1. Check system load — if not idle, exit
# 2. Load task registry
# 3. Find overdue tasks (now - last_run > interval)
# 4. Pick highest-priority overdue task (oldest first)
# 5. If task status is "running", skip (already started)
# 6. Mark task as "running", start it in background
# 7. Task completion callback updates status to "idle" and last_run
```

### Idle Detection

```bash
load=$(cat /proc/loadavg | cut -d' ' -f1)
# If 1-min load average > 2.0 (or core count), system is busy
if (( $(echo "$load > 2.0" | bc -l) )); then
  exit 0  # System busy, don't start tasks
fi
```

### Overdue Calculation

```bash
now=$(date +%s)
last_run=$(jq -r '.tasks[].last_run' registry.json)
interval=$(jq -r '.tasks[].interval_minutes' registry.json)
if [ $((now - last_run_epoch)) -gt $((interval * 60)) ]; then
  # Task is overdue
fi
```

## Task Completion Callback

Each driver script appends this on completion:

```bash
# At end of driver script:
~/.scheduler/task-complete.sh <task_id> <exit_code>
```

`task-complete.sh` updates the registry:
- `last_run` = now
- `last_success` = now (if exit code 0)
- `status` = "idle"

## Advantages Over Fixed Crontab

| Aspect | Fixed Cron | Scheduler |
|--------|------------|-----------|
| Timing | Fixed time (contention risk) | Overdue-based (flexible) |
| Load awareness | None | Yes (checks load avg) |
| Parallelism | All fire simultaneously | One at a time |
| PATH issues | Per-cron config | Centralized in registry |
| Visibility | Scattered logs | Central registry |
| Overdue detection | None | Built-in |

## Migration Plan

1. Deploy `~/.scheduler/dispatcher.sh` + `registry.json`
2. Add single cron: `*/5 * * * * ~/.scheduler/dispatcher.sh`
3. Move existing agent/pipeline crons into registry:
   - nightly-dream (daily-sweep.sh)
   - stack-upgrade (stack-upgrade.py)
   - Any future long agentic tasks
4. Keep short-interval health checks on fixed cron (5-min intervals are fine for those)

## Files to Create

- `~/.scheduler/dispatcher.sh` — main dispatcher
- `~/.scheduler/registry.json` — task definitions + state
- `~/.scheduler/task-complete.sh` — completion callback
- `~/.scheduler/check-idle.sh` — load detection helper

## Open Questions

1. Should GPU tasks have separate idle detection (check `nvidia-smi`)?
2. Should tasks have priority levels (0=highest)?
3. Should failed tasks back off (exponential retry)?
4. Where should task logs go? (`~/.scheduler/logs/<task_id>/`)
