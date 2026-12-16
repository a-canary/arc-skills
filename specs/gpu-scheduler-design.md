# GPU Time-Slicing Scheduler

**Date:** 2026-10-20
**Trigger:** Need to timeshare V100 GPU between llama-server (private) and public projects
**Architecture:** Arbitrator pattern — scheduler grants access, doesn't run tasks

## Core Concept

- V100 GPU runs **llama-server by default** (private agentic work)
- **15-minute time slots** arbitrate GPU access
- Private slots: llama-server stays running
- Public slots: llama-server can stop, GPU given to another project
- Projects poll scheduler for access, manage their own execution
- Scheduler lives in **agent-pub user space** (same as llama-server)

## Slot Model

- 24 hours × 4 slots/hour = **96 slots per day**
- Each slot: 15 minutes
- Slot states: `private` (default, llama-server), `public` (allocated to project)
- Private slots cannot be overridden
- Public slots allocated on first-come basis
- **Public slots restricted to off-peak: 00:00-08:30 EST (34 slots)**
- **Max reservation: 2 hours (8 slots)**
- Training processes must checkpoint every 30 min

```
Slot 0 (00:00-00:15): public → expert-horde
Slot 1 (00:15-00:30): private → llama-server
Slot 2 (00:30-00:45): public → RRDM-training
Slot 3 (00:45-01:00): private → llama-server
...
```

## API Endpoints (FastAPI)

### GET /status
```json
{
  "current_slot": 64,
  "slot_time": "16:00-16:15",
  "slot_type": "private",
  "owner": "llama-server",
  "time_remaining_seconds": 450,
  "llama_server_running": true
}
```

### GET /schedule
Returns full 96-slot schedule for today.

### POST /reserve
```json
// Request
{
  "project": "expert-horde",
  "type": "public",
  "duration_slots": 8,  // 2 hours = 8 × 15min
  "frequency": "daily"  // or "once"
}

// Response
{
  "reserved": true,
  "slots": [160, 161, 162, 163, 164, 165, 166, 167],
  "cron_pattern": "0,15,30,45 4,5 * * *",
  "note": "Schedule your cron to poll /status during these slots"
}
```

### GET /poll?project=expert-horde
```json
{
  "access_granted": true,
  "time_remaining_seconds": 800,
  "llama_server_stopped": true,
  "action": "start_gpu_work"
}
```

### POST /heartbeat?project=expert-horde
Project confirms it's actively using its slot. Must heartbeat at least once per slot.

### POST /release?project=expert-horde
Agent posts when complete early. Releases remaining slots back to pool.

## Project Integration Pattern

```bash
# Public agent schedules cron (once)
# cron: every 15 minutes, check for GPU access
*/15 * * * * /home/agent-pub/expert-horde/check-gpu.sh

# check-gpu.sh
#!/bin/bash
response=$(curl -s http://localhost:8080/poll?project=expert-horde)
access=$(echo $response | jq -r '.access_granted')

if [ "$access" == "true" ]; then
    # Start GPU work
    bash /home/agent-pub/expert-horde/train.sh
fi
```

## Private vs Public Rules

| Aspect | Private | Public |
|--------|---------|--------|
| Default state | ✅ Yes (llama-server) | ❌ No |
| Can override other slots | ❌ No | ❌ No |
| Requires llama-server stop | ❌ No | ✅ Yes |
| Runs as | Private user | agent-pub user |
| Time window | Any | 00:00-08:30 EST only |
| Max duration | N/A | 2 hours |
| Examples | All private agentic work | expert-horde, RRDM, model training |

## llama-server Management

Scheduler must manage llama-server lifecycle:
- Before public slot: Stop llama-server (if not already stopped)
- After public slot: Restart llama-server
- Health check: Verify llama-server is responsive after restart

```bash
# Stop llama-server (before public slot)
systemctl stop llama-server

# Start llama-server (after public slot)
systemctl start llama-server

# Health check
curl -s http://localhost:8080/health | jq '.status'
```

## Watchdog & Enforcement

- Scheduler tracks PID of active GPU process
- If project exceeds time limit: SIGTERM, then SIGKILL after 30s
- If no heartbeat within slot: release to next project
- If agent completes early: must POST /release
- llama-server health check after every slot transition

## Security Model

- Scheduler runs as **agent-pub** user
- API bound to **localhost only** (private network)
- No auth needed (local machine only)
- Containers access via host network (no port exposure)
- Projects can't escape their user space — scheduler only grants GPU access, not system access

## Files to Create

- `~/.gpu-scheduler/schedule.json` — slot schedule + reservations
- `~/.gpu-scheduler/server.py` — FastAPI service
- `~/.gpu-scheduler/manage-llama.sh` — llama-server start/stop/health
- `~/.gpu-scheduler/dispatcher.sh` — slot transition handler (runs every 15 min)

## Migration from Current Setup

Current: llama-server runs 24/7, agent-pub uses it 00:00-02:00 EST
New: llama-server runs in private slots, public slots allocated to projects

Initial schedule:
- 00:00-02:00: Public slots (model optimization, as before)
- All other times: Private slots (llama-server)

## Dashboard Integration

- Schedule report exposed via arc-webui dashboard
- Shows: current slot, today's schedule, utilization per project
- Endpoint: `GET /report` returns JSON for dashboard rendering

## Decisions (2026-10-20)

1. ✅ Public restricted to off-peak: 00:00-08:30 EST
2. ✅ No-show slots released to next project
3. ✅ Max 2 hours per reservation, checkpoint every 30 min
4. ✅ Schedule report on arc-webui dashboard
5. ✅ Agents must POST /release when complete early
6. ✅ Watchdog kills overrunning processes
