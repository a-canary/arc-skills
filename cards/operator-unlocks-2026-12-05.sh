#!/bin/bash
# Operator-only: writes the lane-approve rows to the ledger. Runs only by the operator, or via
# deploy-run.ts <card> --as-user after the operator accepts its pinned /decide card — the rows below
# are the operator's own act, so the script must never run through deploy-run --grant.
# undo: bash /home/aaron/vault/director/cards/operator-unlocks-2026-12-05-revoke.sh
#
# qo8bx: scrub the webui token from local session logs. The qo8bx rows keep issue_id repos-89ta —
# the established lane-gate issue — not the qo8bx bead id; the qo8bx bead is the request, the rows
# gate the lane.
set -euo pipefail

L=~/vault/ledger.db

SQL="$(cat <<'SQL'
BEGIN;
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES
 ('repos-89ta','operator','note','lane-approve /home/aaron/.claude/projects'),
 ('repos-89ta','operator','note','lane-approve /home/aaron/.pi/agent/sessions');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/60s (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/specs (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/claude-md-lint.py (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/dispatch-devs (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/orchestrator.log (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/benchmark-tmp-gc (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/cron-preamble.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/director-cycle (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/pi-director (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/report-error.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/bin/send-inbox.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/src (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/v100-spool (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/models (operator, dw82e; added by DX 2026-12-05: delete source after copy to /mnt/fast)');
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES ('repos-dw82e','operator','note','lane-approve /home/aaron/lib/youtube-ingest');
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES
 ('repos-u0jt2','operator','note','lane-approve /home/aaron/.pi/agent/models.json'),
 ('repos-u0jt2','operator','note','lane-approve /home/aaron/.pi/agent/settings.json');
COMMIT;
SQL
)"

case "${1:-}" in
  "") ;;
  "--dry")
    printf '%s\n' "$SQL"
    exit 0
    ;;
  *)
    echo "usage: $0 [--dry]" >&2
    exit 2
    ;;
esac

sqlite3 -init /dev/null -bail -cmd ".timeout 5000" "$L" <<<"$SQL"  # -init /dev/null: never read ~/.sqliterc
echo "done: wrote 19 lane-approve rows (qo8bx 2, dw82e 15, u0jt2 2) to the ledger"
