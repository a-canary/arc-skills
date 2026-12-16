# ndivisible CI/CD Pipeline

**Date:** 2026-10-20 (updated with HITL decisions)
**Status:** Approved

## Pipeline Flow

```
Worktree → DefendMerge → main → [Agent QA] → DefendDeploy (manual) → Docker (home-lab-1)
```

## Decisions

| # | Question | Decision |
|---|----------|----------|
| 1 | Deploy automation | **Manual/agent-controlled.** Agents merge to main, run QA, then manually trigger deploy. Agents monitor for recovery post-deploy. |
| 2 | Readability threshold | **70/100** (Flesch Reading Ease). Below this, merge is blocked. |
| 3 | Health check before deploy | **Yes.** DefendDeploy must verify current deployment is healthy before proceeding. |

## Components

### 1. Worktree
- All development happens in `.claude/worktrees/<branch>/`
- No direct commits to main

### 2. DefendMerge
- Pre-commit hook (copied from `agora` pattern)
- JEV evaluates diff for:
  - Readability ratchet (score ≥ 70/100)
  - Security (no secrets, no unsafe patterns)
  - Structural integrity (tests still pass)

### 3. Main Branch
- Always deployable (DefendMerge guarantees this)
- Tagged per-release for rollback
- Agents can merge multiple worktrees before running QA

### 4. QA (Agent Decision)
- Agent runs test suite (`npm test`)
- Agent runs readability check
- Agent reviews changes
- Agent decides when ready to deploy

### 5. DefendDeploy (Manual)
- Agent runs `bash packages/deploy/deploy.sh`
- **Pre-check:** Verify current deployment is healthy (uptime, response time)
- **Deploy:** Push new version to Docker containers
- **Post-check:** Monitor for recovery, rollback if needed

### 6. Docker (home-lab-1)
- nginx:alpine for static content (if applicable)
- ndivisible-app containers (web, api)
- postgres:16-alpine for database
- caddy:2-alpine for TLS/reverse proxy
- Images tagged by git SHA for traceability

## Files to Create/Modify

- `Dockerfile` — ndivisible-app image
- `docker-compose.yml` — service definitions
- `bin/defend-deploy.sh` — wraps health check + deploy.sh
- Readability ratchet test (from worktree) → merge to main
- Pre-commit hook → copy from agora

## Rollback Procedure

```bash
# Find last known-good image tag
docker images ndivisible-app --format "{{.Tag}} {{.CreatedSince}}"

# Rollback to specific tag
docker-compose pull
docker-compose up -d
```

## Monitoring

- Agent monitors post-deploy
- Health endpoint: `/health`
- Rollback if health check fails within 5 minutes
