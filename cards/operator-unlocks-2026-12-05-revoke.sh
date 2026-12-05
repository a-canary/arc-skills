#!/bin/bash
# Undo of operator-unlocks-2026-12-05.sh: writes the matching lane-revoke rows. Run after the work
# lands, or to cancel. Same single call, same -bail, same transaction as the unlock script.
# undo: bash /home/aaron/vault/director/cards/operator-unlocks-2026-12-05.sh
#
# qo8bx: scrub the webui token from local session logs. The qo8bx revoke rows keep issue_id repos-89ta
# — the established lane-gate issue — not the qo8bx bead id.
set -euo pipefail

L=~/vault/ledger.db

SQL="$(cat <<'SQL'
BEGIN;
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES
 ('repos-89ta','operator','note','lane-revoke /home/aaron/.claude/projects'),
 ('repos-89ta','operator','note','lane-revoke /home/aaron/.pi/agent/sessions');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/60s (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/specs (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/claude-md-lint.py (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/dispatch-devs (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/orchestrator.log (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/benchmark-tmp-gc (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/cron-preamble.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/director-cycle (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/pi-director (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/report-error.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/bin/send-inbox.sh (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/src (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/v100-spool (operator, dw82e)');
INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-revoke /home/aaron/models (operator, dw82e)');
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES ('repos-dw82e','operator','note','lane-revoke /home/aaron/lib/youtube-ingest');
INSERT INTO issue_events(issue_id,agent,kind,payload_md) VALUES
 ('repos-u0jt2','operator','note','lane-revoke /home/aaron/.pi/agent/models.json'),
 ('repos-u0jt2','operator','note','lane-revoke /home/aaron/.pi/agent/settings.json');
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
echo "done: wrote 19 lane-revoke rows (qo8bx 2, dw82e 15, u0jt2 2) to the ledger"
