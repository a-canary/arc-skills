// repos-w2vvr.5: decide.ts against a fake bd and a temp HOME. No real bead db is touched.
import { expect, test } from "bun:test";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

function setup() {
  const home = mkdtempSync(join(tmpdir(), "decide-db-")), bin = join(home, "bin"), log = join(home, "bd.log");
  const repos = join(home, "repos");
  for (const d of [bin, join(repos, ".beads", "embeddeddolt"), join(repos, "good", ".beads", "embeddeddolt"), join(repos, "bad", ".beads", "embeddeddolt"), join(repos, "nodb")]) mkdirSync(d, { recursive: true });
  // fake bd: logs "<dir> <args>"; FAIL_DIR fails every call there, FAIL_CLOSE fails close.
  writeFileSync(join(bin, "bd"), `#!/bin/bash
dir=$2; shift 2
echo "$dir $*" >> "${log}"
[ "$dir" = "$FAIL_DIR" ] && { echo "db locked" >&2; exit 1; }
[ "$1" = close ] && [ -n "$FAIL_CLOSE" ] && { echo "close refused" >&2; exit 1; }
case "$1" in
  list) echo '[{"id":"x-1","title":"T","description":""}]' ;;
  comments) echo '[{"text":"DECISION accept A"}]' ;;
esac
`);
  chmodSync(join(bin, "bd"), 0o755);
  const run = (args: string[], env: Record<string, string> = {}) => {
    const r = Bun.spawnSync(["bun", join(import.meta.dir, "decide.ts"), ...args], { env: { ...process.env, HOME: home, PATH: `${bin}:${process.env.PATH}`, ...env }, stderr: "pipe" });
    let l = ""; try { l = readFileSync(log, "utf8"); } catch {}
    return { code: r.exitCode, out: r.stdout.toString(), err: r.stderr.toString(), log: l };
  };
  return { repos, run };
}

test("--repo naming a dir without its own bead db exits non-zero and names the path and the dbs read", () => {
  const { repos, run } = setup();
  const r = run(["done", "x-1", "--repo", "nodb", "--reason", "did it"]);
  expect(r.code).not.toBe(0);
  expect(r.err).toContain(join(repos, "nodb"));
  expect(r.err).toContain(join(repos, "good"));
  expect(r.log).toBe("");
  expect(run(["done", "x-1", "--repo", repos, "--reason", "did it"]).code).toBe(0);
});

test("answers: a failing db prints one warning naming it, the other dbs still answer, exit 1", () => {
  const { repos, run } = setup();
  const r = run(["answers"], { FAIL_DIR: join(repos, "bad") });
  expect(r.code).toBe(1);
  expect(r.err.trim().split("\n")).toHaveLength(1);
  expect(r.err).toContain(`warning: skipped ${join(repos, "bad")}`);
  expect(r.out.split("\n").filter((l) => l.startsWith("x-1"))).toHaveLength(2);
  const j = run(["answers", "--json"], { FAIL_DIR: join(repos, "bad") });
  expect(j.code).toBe(1);
  expect(JSON.parse(j.out)).toHaveLength(2);
});

test("done: a failed close leaves the decided label in place", () => {
  const { run } = setup();
  const r = run(["done", "x-1", "--repo", "good", "--reason", "did it"], { FAIL_CLOSE: "1" });
  expect(r.code).not.toBe(0);
  expect(r.log).toContain("close x-1");
  expect(r.log).not.toContain("label remove");
});

// owner 2026-11-29: a post-mortem reports a decision already acted on, so it never blocks and sits at -p 3.
const pmArgs = (repos: string) => ["ask", "--repo", repos, "--kind", "post-mortem", "--title", "Ops tickets go back to the studio lead",
  "--q", "Keep handing ops tickets back to the studio lead?", "--context", "The kit can only change files in its own tree, so 17 ops tickets stopped as no check. They now go back to the lead.",
  "--adds", "post-mortem: whether lead hand-back fits how you want studios to grow", "--opt", "Keep hand-back | Lead stays in charge. Ops work waits for a lead turn.",
  "--opt", "Change to worktrees | Kit does cross-repo work. Bigger blast radius.", "--evidence", "x", "--latency", "never blocks", "--meanwhile", "other work"];
test("post-mortem: --blocks is refused before any bd call; default priority is 3", () => {
  const { repos, run } = setup();
  const r = run([...pmArgs(repos), "--blocks", "x-9"]);
  expect(r.code).not.toBe(0);
  expect(r.err).toContain("a post-mortem never blocks");
  expect(r.log).toBe("");
  expect(run(pmArgs(repos)).log).toMatch(/ create .* -p 3 /);
  expect(run([...pmArgs(repos), "-p", "1"]).log).toMatch(/ create .* -p 1 /);
});
