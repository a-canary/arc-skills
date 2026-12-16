import { expect, test } from "bun:test";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { type Deps, main } from "./deploy-run";

// Operator card repos-c35ub (2026-12-04, accept A): a Lead may grant a pinned, reviewed harness-kit release that
// installs into ~/.claude/hooks. Every other script that names .claude/hooks stays fenced, and so does every other
// fence line. The reviewer must see the hook bytes the release installs, not just the script that copies them.
const sha = (s: string) => createHash("sha256").update(s).digest("hex");
const HOOK = "#!/bin/bash\necho gate\nexit 0\n";
const KIT = "/r/harness-kit/releases/2026.12.04.1/hooks/pre-commit-quality-gate.sh";
const P = "/q/harness-kit-2026.12.04.1.sh";
const script = (k = KIT, pin = sha(HOOK), extra = "") =>
  `#!/bin/bash\n# undo: cp -p /t/prev/g.sh /h/.claude/hooks/g.sh\nK=${k}\nD=/h/.claude/hooks/pre-commit-quality-gate.sh\nNEW=${pin}\ncp "$K" "$D"\n${extra}`;
const here = import.meta.dir;

function setup(text: string, opts: { path?: string; hook?: string; verdict?: "CLEAR" | "BLOCK" } = {}) {
  const path = opts.path ?? P;
  const files: Record<string, string> = {
    [path]: text,
    [KIT]: opts.hook ?? HOOK,
    "/fences": readFileSync(join(here, "fences.txt"), "utf8"),
    "/human-only": readFileSync(join(here, "human-only.txt"), "utf8"),
  };
  const calls = { exec: 0, log: [] as string[], review: [] as string[] };
  const verdict = opts.verdict ?? "CLEAR";
  const d: Deps = {
    bd: () => { throw new Error("grant path must not read a card"); },
    readFile: (p) => files[p] ?? "",
    queueDir: "/q",
    fencesFile: "/fences",
    humanOnlyFile: "/human-only",
    review: (t) => { calls.review.push(t); return { clear: verdict === "CLEAR", line: `VERDICT: ${verdict} by=local` }; },
    exec: () => { calls.exec++; return 0; },
    logChange: (l) => { calls.log.push(l); },
  };
  return { d, calls, path };
}
const grant = (s: ReturnType<typeof setup>) => main(["--grant", "agents-lead", "--script", s.path, "--as-user"], s.d, () => {});

test("a pinned kit release runs, the reviewer sees the hook bytes, and the log names the installed sha256", () => {
  const s = setup(script());
  expect(grant(s)).toBe(0);
  expect(s.calls.exec).toBe(1);
  expect(s.calls.review.length).toBe(1);
  expect(s.calls.review[0]).toContain(script());
  expect(s.calls.review[0]).toContain(HOOK);
  expect(s.calls.log.join("")).toContain(`installs: ${sha(HOOK)}`);
});

test("a kit hook that no longer matches its pin is refused before review", () => {
  const s = setup(script(), { hook: HOOK + "echo tampered\n" });
  expect(grant(s)).toBe(3);
  expect(s.calls.exec).toBe(0);
  expect(s.calls.review).toEqual([]);
});

test("a BLOCK review of a kit release runs nothing", () => {
  const s = setup(script(), { verdict: "BLOCK" });
  expect(grant(s)).toBe(3);
  expect(s.calls.exec).toBe(0);
});

test("hook writes stay fenced without the kit name, the pin, or a release path of the same version", () => {
  for (const s of [
    setup(script(), { path: "/q/abcd1234-x.sh" }),
    setup(script(KIT, "")),
    setup(script(KIT.replace("2026.12.04.1", "2026.12.04.2"))),
    setup(script("/r/elsewhere/hooks/pre-commit-quality-gate.sh")),
  ]) {
    expect(grant(s)).toBe(3);
    expect(s.calls.exec).toBe(0);
  }
});

test("a kit release still hits every other fence", () => {
  const s = setup(script(KIT, sha(HOOK), "cp x /h/.claude/settings.json\n"));
  expect(grant(s)).toBe(3);
  expect(s.calls.exec).toBe(0);
});
