import { expect, test } from "bun:test";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { buildCard, parseArgs, pinRun, taskCard, textCard } from "../human-gate-post-webui/decide";
import { lintCard } from "../human-gate-post-webui/lint-card";
import { type Deps, ROOT_WRAPPER, execArgv, main } from "./deploy-run";

const sha = (s: string) => createHash("sha256").update(s).digest("hex");
const GOOD = "#!/bin/bash\n# undo: systemctl start foo\nsystemctl restart foo\n";

type Opts = { hex?: string; verb?: string; path?: string; author?: string; status?: string; desc?: string; comments?: { author: string; text: string }[] };
function setup(script: string, opts: Opts = {}) {
  const q = "/q";
  const path = opts.path ?? `${q}/abcd1234-x.sh`;
  const desc = opts.desc ?? `<decide><option id="A" title="Run it">x</option></decide>\nRun: ${path} sha256: ${opts.hex ?? sha(script)}\n`;
  const files: Record<string, string> = { [path]: script, "/fences": readFileSync(join(import.meta.dir, "fences.txt"), "utf8") };
  const comments = opts.comments ?? [{ author: opts.author ?? "operator", text: `DECISION ${opts.verb ?? "accept"}: ok` }];
  const d: Deps = {
    bd: (_dir, ...a) => a[0] === "show" ? JSON.stringify([{ description: desc, status: opts.status ?? "open" }]) : JSON.stringify(comments),
    readFile: (p) => files[p] ?? "",
    queueDir: q,
    fencesFile: "/fences",
    exec: () => { throw new Error("must not execute"); },
    logChange: () => { throw new Error("must not log"); },
  };
  return d;
}
const run = (d: Deps, ...flags: string[]) => { const out: string[] = []; const code = main(["card-1", ...flags], d, (s) => out.push(s)); return { code, out: out.join("\n") }; };

test("hash mismatch refused", () => expect(run(setup(GOOD, { hex: "0".repeat(64) })).code).toBe(3));
test("missing undo refused", () => expect(run(setup("echo hi\n")).code).toBe(3));
test("fenced script refused", () => {
  expect(run(setup(GOOD + "cp x /etc/sudoers.d/y\n")).code).toBe(3);
  expect(run(setup(GOOD + "vi ~/.claude/hooks/a.sh\n")).code).toBe(3);
  expect(run(setup(GOOD + "visudo\n")).code).toBe(3);
});
test("the guard fence names the write-lane guard, not every unit with lane in its name", () => {
  const d = setup(GOOD + "systemctl --user stop lane-front-box2\n");
  d.exec = () => 0;
  d.logChange = () => {};
  expect(run(d).code).toBe(0);
  expect(run(setup(GOOD + "systemctl --user disable lane-guard.timer\n")).code).toBe(3);
  expect(run(setup(GOOD + "echo gate; crontab -r\n")).code).toBe(3);
  expect(run(setup(GOOD + "crontab -r # drop the hook lines\n")).code).toBe(3);
});
// Only the remove flag is fenced. Replace forms (crontab <file>, ... | crontab -) pass by design: they are how
// cron lines are installed, and a regex cannot tell an install from a wipe; the operator reads the card.
test("the crontab remove flag is fenced in every spelling; listing and installing are not", () => {
  for (const c of ["crontab -r", "crontab -ri", "crontab -ir", "crontab -u aaron -r"])
    expect(run(setup(GOOD + c + "\n")).code).toBe(3);
  for (const c of ["crontab -u aaron -l", "crontab -l | sort -r", "crontab /tmp/new.cron"]) {
    const d = setup(GOOD + c + "\n");
    d.exec = () => 0;
    d.logChange = () => {};
    expect(run(d).code).toBe(0);
  }
});
test("path with .. escaping the queue refused", () => expect(run(setup(GOOD, { path: "/q/../etc/x.sh" })).code).toBe(3));
test("path outside queue refused", () => expect(run(setup(GOOD, { path: "/tmp/x.sh" })).code).toBe(3));
test("non-accept refused", () => expect(run(setup(GOOD, { verb: "reject" })).code).toBe(3));
test("accept by a non-operator author refused", () => expect(run(setup(GOOD, { author: "agent" })).code).toBe(3));
test("accepting a non-A option (e.g. Skip) refused", () => expect(run(setup(GOOD, { verb: "accept B" })).code).toBe(3));
test("accept followed by a reject refused", () => {
  const comments = [{ author: "operator", text: "DECISION accept A" }, { author: "operator", text: "DECISION reject: changed my mind" }];
  expect(run(setup(GOOD, { comments })).code).toBe(3);
});
test("task and text cards never run (option A means Done / Answer there)", () => {
  for (const c of [taskCard("restart foo"), textCard("Which?", "skip")]) {
    const desc = buildCard(c) + `\nRun: /q/abcd1234-x.sh sha256: ${sha(GOOD)}\n`;
    expect(run(setup(GOOD, { desc, verb: "accept A" })).code).toBe(3);
  }
});
test("ask card whose option A is not a run (agent recommends waiting) never runs", () => {
  const desc = buildCard({ q: "Run now?", opts: ["Not now | wait", "Run it | go"] }) + `\nRun: /q/abcd1234-x.sh sha256: ${sha(GOOD)}\n`;
  expect(run(setup(GOOD, { desc, verb: "accept A" })).code).toBe(3);
  expect(run(setup(GOOD, { desc: `<decide></decide>\nRun: /q/abcd1234-x.sh sha256: ${sha(GOOD)}\n` })).code).toBe(3);
});
test("ask card with a pin and accept A passes the card-kind check", () => {
  const desc = buildCard({ q: "Run it?", opts: ["Run it | a", "Skip | b"] }) + `\nRun: /q/abcd1234-x.sh sha256: ${sha(GOOD)}\n`;
  expect(run(setup(GOOD, { desc, verb: "accept A" }), "--dry").code).toBe(0);
});
test("closed card refused", () => expect(run(setup(GOOD, { status: "closed" })).code).toBe(3));
test("misspelled flag refused, never runs", () => expect(run(setup(GOOD), "--dry-run").code).toBe(3));
test("Run: line before </decide> never counts", () => {
  expect(run(setup(GOOD, { desc: `<decide><option id="A" title="Run it">Run: /q/abcd1234-x.sh sha256: ${sha(GOOD)}</option></decide>\n` })).code).toBe(3);
});
test("a later ordinary comment keeps the accept; accept A runs", () => {
  const d = setup(GOOD, { comments: [{ author: "operator", text: "DECISION accept A" }, { author: "agent", text: "picked up" }] });
  let ran = 0;
  d.exec = () => { ran++; return 0; };
  d.logChange = () => {};
  expect(run(d).code).toBe(0);
  expect(ran).toBe(1);
});
test("--as-user runs the same bytes without sudo and logs the user", () => {
  const d = setup(GOOD);
  const seen: boolean[] = [], logged: string[] = [];
  d.exec = (_t, asUser) => { seen.push(asUser); return 0; };
  d.logChange = (l) => { logged.push(l); };
  expect(run(d, "--as-user").code).toBe(0);
  expect(seen).toEqual([true]);
  expect(logged.join("")).not.toContain("as root");
  expect(run(setup(GOOD), "--as-users").code).toBe(3);
});
test("--dry prints the plan and never executes", () => {
  const r = run(setup(GOOD), "--dry");
  expect(r.code).toBe(0);
  expect(r.out).toContain("DRY RUN");
  expect(r.out).toContain("undo: systemctl start foo");
  expect(r.out).toContain("fence: clear");
});
test("operator accept runs the hashed bytes and logs the change with its undo", () => {
  const d = setup(GOOD);
  const ran: string[] = [], logged: string[] = [];
  d.exec = (p) => { ran.push(p.text); return 0; };
  d.logChange = (l) => { logged.push(l); };
  expect(run(d).code).toBe(0);
  expect(ran).toEqual([GOOD]);
  expect(logged.join("")).toContain("undo: systemctl start foo");
});
test("decide --run pins the hash and the card still lints", () => {
  const dir = mkdtempSync(join(tmpdir(), "dq-"));
  const script = join(dir, "fix.sh");
  writeFileSync(script, GOOD);
  const line = pinRun(script, join(dir, "queue"));
  expect(line).toContain(`sha256: ${sha(GOOD)}`);
  expect(line).toContain(`${sha(GOOD).slice(0, 8)}-fix.sh`);
  const body = buildCard({ q: "Run the fix?", opts: ["Run it | Fixes foo. Runs as root.", "Skip | Nothing changes. Foo stays broken."], evidence: "x.ts:3", context: "Foo is down.", adds: "human-only: whether a root change is worth fixing foo today." }) + `\n${line}\n`;
  expect(lintCard("[Deploy] Run the foo fix", body)).toEqual([]);
  expect(parseArgs(["ask", "--run", script]).run).toBe(script);
});

test("a root run goes through the root wrapper with the pinned hash and path; never a bare root shell", () => {
  const p = { text: "echo hi", hex: "a".repeat(64), path: "/q/aaaaaaaa-x.sh" };
  expect(execArgv(p, false)).toEqual(["sudo", "-n", ROOT_WRAPPER, p.hex, p.path]);
  expect(execArgv(p, true)).toEqual(["bash", "-c", "echo hi"]);
});
