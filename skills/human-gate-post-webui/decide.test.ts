import { expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { buildCard, parseArgs, parseDecision, stageArt, taskCard, textCard } from "./decide";
import { lintCard } from "./lint-card";

test("ask: first --opt is the rec, card passes lint, evidence goes after </decide>", () => {
  const a = parseArgs(["ask", "--q", "Keep Opus for reviews?", "--opt", "Keep Opus | Better reviews. Costs budget.", "--opt", "Qwen only | No spend. Weaker reviews.", "--evidence", "x.ts:3", "--dry"]);
  const body = buildCard({ q: a.q as string, opts: a.opt, evidence: a.evidence as string, context: "The fix is ready.", adds: "money: whether better reviews are worth the budget." });
  expect(body).toContain('<option id="A" rec="1" title="Keep Opus">Better reviews. Costs budget.</option><option id="B" title="Qwen only">');
  expect(body.split("</decide>")[1]).toContain("Evidence: x.ts:3");
  expect(lintCard("[Design] Keep Opus for container reviews", body)).toEqual([]);
  expect(a.dry).toBe(true);
});

test("task card is Done / Not now and lints", () => {
  const body = buildCard({ ...taskCard("rotate the M1 password."), context: "The old password leaked.", adds: "account: only the operator holds the M1 account login." });
  expect(body).toContain("<q>Will you rotate the M1 password today?</q>");
  expect(lintCard("[Task] Rotate the M1 password today", body)).toEqual([]);
});

test("card text with < or quotes is refused, an option without a cost too", () => {
  expect(() => buildCard({ q: 'Use "fast"?', opts: ["A | x", "B | y"] })).toThrow();
  expect(() => buildCard({ q: "Ship?", opts: ["Yes", "No | y"] })).toThrow();
});

test("empty question, empty task, and 5 options are refused; a text card lints", () => {
  expect(() => taskCard(" ")).toThrow();
  expect(() => buildCard({ q: "", opts: ["A | x", "B | y"] })).toThrow();
  expect(() => buildCard({ q: "Which?", opts: ["A | x", "B | y", "C | z", "D | w", "E | v"] })).toThrow();
  expect(lintCard("[Design] Point the agent at the spec", buildCard({ ...textCard("Which repo holds the spec?", "skip the spec check"), context: "No spec found.", adds: "unsettled: which repo the operator treats as the source of the spec." }))).toEqual([]);
});

test("parseDecision reads every /decide reply shape", () => {
  expect(parseDecision("DECISION accept B: only on Mondays")).toEqual({ verb: "accept", option: "B", until: "", note: "only on Mondays" });
  expect(parseDecision("DECISION accept: back up in gh")?.note).toBe("back up in gh");
  expect(parseDecision("DECISION defer until 2026-11-20")?.until).toBe("2026-11-20");
  expect(parseDecision("DECISION skip")?.verb).toBe("skip");
  expect(parseDecision("BLOCKED-MASTER: create repo")).toBeNull();
});

test("--adds lands as the Operator adds line after </decide>", () => {
  const body = buildCard({ q: "Ship?", opts: ["Yes | x", "No | y"], adds: "whether the risk is worth it today.", evidence: "e" });
  expect(body).toMatch(/<\/decide>\n\nOperator adds: whether the risk is worth it today\.\nEvidence: e\n/);
  expect(parseArgs(["--adds", "taste"]).adds).toBe("taste");
});

// --art: the inbox renders only <art src="/webui/…"> inside <decide>; a disk path in Evidence shows nothing.
const tmp = (p: string) => mkdtempSync(join(tmpdir(), p));

test("stageArt names a local image by its hash; copy() writes those bytes under <root>/cards", () => {
  const root = tmp("webui-"), src = tmp("src-");
  const png = join(src, "before after (v2).png");
  writeFileSync(png, "png-bytes");
  const g = stageArt(png, root);
  const m = /^<art kind="image" src="\/webui\/cards\/([0-9a-f]{8}-before_after__v2_\.png)" label="before_after__v2_\.png"\/>$/.exec(g.el);
  expect(m).not.toBeNull();
  expect(existsSync(join(root, "cards"))).toBe(false); // nothing written until copy()
  writeFileSync(png, "edited after staging");
  g.copy();
  expect(readFileSync(join(root, "cards", m![1]!), "utf8")).toBe("png-bytes"); // the hashed bytes, not the edit
  writeFileSync(join(src, "r.html"), "<p>");
  expect(stageArt(join(src, "r.html"), root).el).toContain('kind="html"');
});

test("stageArt: /webui/ values must exist under the root; missing, directory or odd files are refused", () => {
  const root = tmp("webui-"), src = tmp("src-");
  expect(() => stageArt("/webui/charts/c.png", root)).toThrow(/no such file under/); // a typo'd /webui/ path would 404
  mkdirSync(join(root, "charts", "dir.png"), { recursive: true });
  expect(() => stageArt("/webui/charts/dir.png", root)).toThrow(/no such file under/);
  writeFileSync(join(root, "charts", "c.png"), "p");
  expect(stageArt("/webui/charts/c.png", root).el).toBe('<art kind="image" src="/webui/charts/c.png" label="c.png"/>');
  expect(() => stageArt("/webui/../inbox.png", root)).toThrow(/letters, digits/);
  mkdirSync(join(src, "d.png"));
  expect(() => stageArt(join(src, "d.png"), root)).toThrow(/no such file/);
  expect(() => stageArt(join(src, "gone.png"), root)).toThrow(/no such file/);
  writeFileSync(join(src, "n.txt"), "x");
  expect(() => stageArt(join(src, "n.txt"), root)).toThrow(/image or .html/);
  writeFileSync(join(src, "R.HTML"), "x"); // the webui serves .HTML without its HTML sandbox
  expect(() => stageArt(join(src, "R.HTML"), root)).toThrow(/image or .html/);
});

// temp HOME with an empty repos dir (run-card-gate.test.ts), plus a fake bd on PATH so a non-dry post runs end to end
const home = tmp("home-"), bin = tmp("bin-");
mkdirSync(join(home, "repos"));
writeFileSync(join(bin, "bd"), '#!/bin/sh\ncase "$3" in create) echo \'{"id":"t-1"}\';; show) echo \'[{"labels":["human"]}]\';; esac\n', { mode: 0o755 });
const card = ["ask", "--kind", "design", "--title", "Keep the new chart", "--q", "Keep the new chart?", "--context", "The chart changed.",
  "--opt", "Keep | Clearer. Costs nothing.", "--opt", "Revert | Old look. Loses clarity.", "--adds", "unsettled: whether the new look reads better to the operator."];
const decide = (root: string, ...args: string[]) =>
  Bun.spawnSync(["bun", join(import.meta.dir, "decide.ts"), ...args], { env: { ...process.env, HOME: home, PATH: `${bin}:${process.env.PATH}`, ARC_WEBUI_ROOT: root } });

test("ask --dry: an image --evidence doubles as art inside <decide>, nothing is copied, max 3 --art", () => {
  const root = tmp("webui-"), src = tmp("src-"), png = join(src, "chart.png");
  writeFileSync(png, "p");
  const r = decide(root, ...card, "--dry", "--evidence", png), out = r.stdout.toString();
  expect(r.stderr.toString()).toBe("");
  expect(out).toMatch(/<art kind="image" src="\/webui\/cards\/[0-9a-f]{8}-chart\.png" label="chart\.png"\/><\/decide>/);
  expect(out).toContain(`Evidence: ${png}`);
  expect(existsSync(join(root, "cards"))).toBe(false);
  expect(decide(root, ...card, "--dry", "--art", png, "--art", png, "--art", png, "--art", png).stderr.toString()).toContain("max 3");
  expect(decide(root, ...card, "--dry", "--evidence", "x.ts:3").stdout.toString()).not.toContain("<art");
  mkdirSync(join(src, "dir.png"));
  expect(decide(root, ...card, "--dry", "--evidence", join(src, "dir.png")).stdout.toString()).not.toContain("<art"); // a directory stays a text line
});

test("ask posted: the file the card names exists under the root; a card that fails lint copies nothing", () => {
  const root = tmp("webui-"), src = tmp("src-"), png = join(src, "chart.png");
  writeFileSync(png, "p");
  const r = decide(root, ...card, "--art", png);
  expect(r.stderr.toString()).toBe("");
  expect(r.stdout.toString().trim()).toBe("t-1");
  const name = /src="\/webui\/cards\/([^"]+)"/.exec(decide(root, ...card, "--dry", "--art", png).stdout.toString())![1]!;
  expect(readFileSync(join(root, "cards", name), "utf8")).toBe("p");
  const bad = tmp("webui-"), q = card.indexOf("--q") + 1;
  const refused = decide(bad, ...card.with(q, "Keep the new chart"), "--art", png);
  expect(refused.stderr.toString()).toContain("must end with ?");
  expect(existsSync(join(bad, "cards"))).toBe(false);
});

test("ask --dry names the bead db it would post to, and fails like a real post on a --repo with no bead db", () => {
  const root = tmp("webui-");
  expect(decide(root, ...card, "--dry").stdout.toString()).toContain(`(dry run: nothing posted; would post to ${join(home, "repos")})`);
  const bad = decide(root, ...card, "--dry", "--repo", "/tmp/no-such-studio");
  expect(bad.exitCode).not.toBe(0);
  expect(bad.stderr.toString()).toContain("/tmp/no-such-studio has no bead db");
  expect(bad.stdout.toString()).toBe("");
});
