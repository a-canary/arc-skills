import { expect, setDefaultTimeout, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { runNeedsCard } from "./decide";

// three tests spawn decide.ts end to end: 5.7-9.5s under load, past bun's 5s default
setDefaultTimeout(30000);

// repos-jedj: a --run card is a permission ask. The Lead grants it (deploy-run --grant) unless the script
// crosses an operator hard line, which deploy-agent/human-only.txt lists. On 11-17 two permission-only
// --run cards ("Run a read-only listing ...?", "Install ... hook?") passed the question-wording lint.
const dir = mkdtempSync(join(tmpdir(), "run-card-"));
// a temp HOME: --dry never reads a real bead db (decide.ts scans ~/repos dbs for ids; under bd lock contention that ran 30-50s and timed out)
mkdirSync(join(dir, "repos"));
const env = { ...process.env, HOME: dir };
const script = (name: string, text: string) => { const p = join(dir, name); writeFileSync(p, text); return p; };

test("a benign root script does not need a card", () => {
  expect(runNeedsCard("#!/bin/bash\ninstall -m 0755 src /home/aaron/.git-hooks/pre-push\n")).toBe(false);
});

test("a script crossing a hard line still needs a card", () => {
  expect(runNeedsCard("#!/bin/bash\ngit push --force origin main\n")).toBe(true);
  expect(runNeedsCard("#!/bin/bash\ngh repo edit a-canary/x --visibility public\n")).toBe(true);
});

const decide = join(import.meta.dir, "decide.ts");
const ask = (run: string) => spawnSync("bun", [decide, "ask", "--kind", "deploy", "--title", "Install the hook",
  "--q", "Install the hook with a backup?", "--opt", "Run the install | hook live", "--opt", "Not now | stays off",
  "--adds", "human-only: whether the hook goes live today", "--context", "The pre-push hook is missing, so pushes go unchecked.",
  "--run", run, "--dry"], { encoding: "utf8", env });

test("decide refuses a --run card whose script a Lead can grant, and names the grant path", () => {
  const r = ask(script("benign.sh", "#!/bin/bash\ninstall -m 0755 a b\n"));
  expect(r.status).not.toBe(0);
  expect(r.stderr + r.stdout).toMatch(/deploy-run[^\n]*--grant/);
});

test("a lane-approve script is accepted by --run (the operator's own act)", () => {
  // repos-vwdyf: lane-approve/revoke rows are human-only; the operator's --run card is the only door.
  const r = ask(script("lane-approve.sh", "#!/bin/bash\n# undo: cards/operator-unlocks-2026-12-05-revoke.sh\nsqlite3 $L \"INSERT INTO issue_events (issue_id, agent, kind, payload_md) VALUES ('repos-dw82e', 'operator', 'note', 'lane-approve /home/aaron/60s');\"\n"));
  expect(r.stderr + r.stdout).not.toMatch(/--grant/);
  expect(r.status).toBe(0);
  expect(r.stdout).toMatch(/^Run: \S+ sha256: [0-9a-f]{64}$/m);
});

// cards/ sits at the arc-skills repo root; a copy of skills/ alone (workbench/shared) has none, so skip rather than fail there
const cards = join(import.meta.dir, "..", "..", "cards");
const hardened = join(cards, "operator-unlocks-2026-12-05.sh");
test.skipIf(!existsSync(cards))("decide --run accepts the hardened operator-unlocks script", () => {
  // the acceptance criterion, end to end: the cards/ script itself goes through the card path
  const r = spawnSync("bun", [decide, "ask", "--kind", "deploy", "--title", "Approve the lane-approve rows",
    "--q", "Approve the lane-approve rows that free root today?",
    "--opt", "Run the unlock script | rows land; undo script beside it",
    "--opt", "Not now | rows stay off",
    "--adds", "human-only: whether the operator writes the lane-approve rows that free root today",
    "--context", "Root is full; the operator's moves need the lane-approve rows written.",
    "--run", hardened, "--dry"], { encoding: "utf8", env });
  expect(r.stderr + r.stdout).not.toMatch(/--grant/);
  expect(r.status).toBe(0);
  expect(r.stdout).toMatch(/^Run: \S+ sha256: [0-9a-f]{64}$/m);
});

test("decide still accepts a --run card whose script crosses a hard line", () => {
  const r = ask(script("hard.sh", "#!/bin/bash\n# undo: none\ngit push --force origin main\n"));
  expect(r.stderr + r.stdout).not.toMatch(/--grant/);
  // defend 228 R1: a crash or unrelated refusal must not pass as "accepted"
  expect(r.status).toBe(0);
  expect(r.stdout).toMatch(/^Run: \S+ sha256: [0-9a-f]{64}$/m);
});

// defend 228 R1: the refusal names a script path that exists, not an unpinned queue path
test("the refusal points at a grant command whose --script path exists", () => {
  const r = ask(script("benign2.sh", "#!/bin/bash\n# undo: none\ninstall -m 0755 a b\n"));
  const m = /--script (\S+)/.exec(r.stderr + r.stdout);
  expect(m).not.toBeNull();
  expect(existsSync(m![1])).toBe(true);
});
