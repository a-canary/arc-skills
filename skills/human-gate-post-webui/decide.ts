// decide.ts — the one way an agent asks the operator anything (SKILL.md).
// Builds a <decide> card, lints it, files it as a `human` bead /decide shows, and reads the answers back.
//   bun decide.ts ask  --title T --q "…?" --opt "Title | gain, cost" --opt … [common]   first --opt is the recommendation
//   bun decide.ts task --title T --do "rotate the M1 password" [common]                   → "Will you … today?" Done / Not now
//   bun decide.ts text --title T --q "Which repo holds the spec?" --default "skip the spec check" [common]  → typed answer in the reply note
//   bun decide.ts ask --kind post-mortem --title T --opt "Keep … | …" --opt "Change … | …" --adds "post-mortem: …"   after acting on a
//       high-level architecture, strategy or taste call (owner 2026-11-29); never --blocks, nobody waits on it
//   bun decide.ts answers [--repo R] [--json]                                              answered cards, one line each
//   bun decide.ts done <id> --reason "what you did" [--repo R]                            clear `decided`, close the gate
// common: --art F (≤3, image or .html, staged under /webui/cards) --adds A --context C --evidence E --latency L --meanwhile M --repo R -p 0-3 --blocks <your-bead> --replaces <old-gate> --dry --run <script>   (pin a root script for the Deploy Agent; see skills/deploy-agent)
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { basename, join, resolve } from "node:path";
import { ID_SHAPE, KINDS, lintCard } from "./lint-card";

const REPOS = join(homedir(), "repos");
export const QUEUE_DIR = join(homedir(), "vault", "director", "deploy-queue");

// The one list, shared with deploy-run.ts (same file, read on both paths): a script that crosses it needs an operator card.
export const HUMAN_ONLY = join(import.meta.dir, "..", "deploy-agent", "human-only.txt");
// First human-only.txt pattern the script text matches, else undefined. Shared with deploy-run grantRun.
export function humanOnlyHit(text: string, fileText: string): string | undefined {
  return fileText.split("\n").filter((l) => l.trim()).find((l) => new RegExp(l).test(text));
}
export const runNeedsCard = (text: string): boolean => humanOnlyHit(text, readFileSync(HUMAN_ONLY, "utf8")) !== undefined;

// --run <script>: pin the script by sha256 into the deploy queue; deploy-run.ts re-checks the hash before acting.
export function pinRun(script: string, queueDir = process.env.DEPLOY_QUEUE_DIR ?? QUEUE_DIR, copy = true): string {
  const buf = readFileSync(script);
  const text = buf.toString();
  if (text.includes("sudo -u") && !text.includes("PATH=")) {
    throw new Error("--run script uses sudo -u but never sets PATH: sudo resets it to secure_path, dropping ~/.local/bin and ~/.bun/bin; set PATH=... inside each sudo -u block");
  }
  const hex = createHash("sha256").update(buf).digest("hex");
  let name = basename(script);
  name = name.replace(/^[0-9a-f]{8}-/, "");
  const dest = join(queueDir, `${hex.slice(0, 8)}-${name}`);
  if (copy) { mkdirSync(queueDir, { recursive: true }); copyFileSync(script, dest); }
  return `Run: ${dest} sha256: ${hex}`;
}
// --art <file>: the inbox (webui-studio decide.ts parseArts) renders only <art> inside <decide> whose src is
// /webui/<seg>/… served from $ARC_WEBUI_ROOT (~/vault/webui). A disk path in Evidence shows the operator nothing.
// SEG mirrors parseArts' SAME_SRC there; keep them in step.
const SEG = "[A-Za-z0-9_-][A-Za-z0-9._-]*";
const WEBUI_SRC = new RegExp(`^/webui/(?:${SEG}/)*${SEG}$`);
export const artKind = (p: string) => (/\.(?:png|jpe?g|gif|webp|svg)$/i.test(p) ? "image" : /\.html$/.test(p) ? "html" : undefined); // the webui serves only lowercase .html as a page
// Free text (--evidence) can be any string: any stat failure means "not a file", never a crash.
const isFile = (p: string) => { try { return statSync(p).isFile(); } catch { return false; } };
// Returns the <art> tag and the copy that makes its src real. The copy writes the very bytes that were hashed,
// so a file edited between card build and post cannot leave the src naming a hash that was never written.
export function stageArt(p: string, root = process.env.ARC_WEBUI_ROOT ?? join(homedir(), "vault", "webui")): { el: string; copy: () => void } {
  const kind = artKind(p);
  if (!kind) throw new Error(`--art ${p}: want an image or .html file`);
  const label = basename(p).replace(/[^A-Za-z0-9._-]/g, "_");
  const el = (src: string) => `<art kind="${kind}" src="${src}" label="${label}"/>`;
  if (p.startsWith("/webui/")) {
    if (!WEBUI_SRC.test(p)) throw new Error(`--art ${p}: the inbox serves /webui/ paths of letters, digits and . _ - only, no segment starting with a dot`);
    if (!isFile(join(root, p.slice("/webui/".length)))) throw new Error(`--art ${p}: no such file under ${root}`);
    return { el: el(p), copy: () => {} };
  }
  if (!isFile(p)) throw new Error(`--art ${p}: no such file`); // never post a card whose artifact 404s
  const buf = readFileSync(p), name = `${createHash("sha256").update(buf).digest("hex").slice(0, 8)}-${label}`;
  return { el: el(`/webui/cards/${name}`), copy: () => { mkdirSync(join(root, "cards"), { recursive: true }); writeFileSync(join(root, "cards", name), buf); } };
}

type Args = { _: string[]; opt: string[]; art: string[]; [k: string]: string | string[] | boolean };

export function parseArgs(argv: string[]): Args {
  const a: Args = { _: [], opt: [], art: [] };
  for (let i = 0; i < argv.length; i++) {
    const k = argv[i]!;
    if (!k.startsWith("-")) { a._.push(k); continue; }
    const key = k.replace(/^-+/, "");
    if (key === "dry" || key === "json") { a[key] = true; continue; }
    const v = argv[++i] ?? "";
    if (key === "opt" || key === "art") a[key].push(v); else a[key] = v;
  }
  return a;
}

// Card text sits inside XML-ish tags /decide parses with regex: a stray < or " breaks the card.
const clean = (where: string, s: string) => {
  if (/[<>"]/.test(s)) throw new Error(`${where}: no < > or " in card text`);
  return s.trim();
};

export function buildCard(o: { q: string; opts: string[]; arts?: string[]; adds?: string; context?: string; evidence?: string; latency?: string; meanwhile?: string; replaces?: string }): string {
  if (!o.q.trim()) throw new Error("--q (or --do) is required");
  if (o.opts.length < 2 || o.opts.length > 4) throw new Error(`${o.opts.length} --opt, need 2-4`);
  const opts = o.opts.map((s, i) => {
    const [title, ...rest] = s.split(" | ");
    if (!rest.length) throw new Error(`--opt "${s}": want "Title | gain and cost"`);
    const id = "ABCDE"[i];
    return `<option id="${id}"${i === 0 ? ' rec="1"' : ""} title="${clean(`option ${id} title`, title!)}">${clean(`option ${id}`, rest.join(" | "))}</option>`;
  });
  const ctx = o.context ? `<context>${clean("context", o.context)}</context>` : "";
  const tail = [
    ["Operator adds", o.adds],
    ["Evidence", [o.evidence, o.replaces && `replaces ${o.replaces}`].filter(Boolean).join("; ")],
    ["Latency", o.latency], ["Meanwhile", o.meanwhile],
  ].filter(([, v]) => v).map(([k, v]) => `${k}: ${v}`);
  return `<decide><q>${clean("q", o.q)}</q>${ctx}${opts.join("")}${(o.arts ?? []).join("")}</decide>\n${tail.length ? "\n" + tail.join("\n") + "\n" : ""}`;
}

export const taskCard = (does: string) => {
  if (!does.trim()) throw new Error("--do is required");
  return {
  q:`Will you ${does.replace(/[.?]+$/, "")} today?`,
  opts: ["Done | It is done; the agent checks and carries on. Costs your time now.", "Not now | Nothing changes today; the work that needs it stays parked."],
  };
};

// A question only a typed answer settles: the operator accepts A and types the answer in the note.
export const textCard = (q: string, fallback: string) => ({
  q,
  opts: ["Answer in note | Accept and type the answer in the note. Costs a minute of typing.", `Skip it | The agent goes ahead and will ${fallback.replace(/[.]+$/, "")}. Risk: a wrong guess.`],
});

// /decide writes "DECISION <verb>[ <opt>][ until <date>][: <note>]" (arc-webui decide.ts).
export function parseDecision(text: string) {
  const m = /^DECISION (accept|reject|reply|refresh|skip|defer)(?: ([A-E]))?(?: until (\S+))?(?::\s*([\s\S]*))?$/.exec(text.trim());
  return m ? { verb: m[1]!, option: m[2] ?? "", until: m[3] ?? "", note: (m[4] ?? "").trim() } : null;
}

// Same dbs /decide scans: ~/repos plus every ~/repos/<name> with its own .beads/embeddeddolt.
export function repoDir(repo?: string): string {
  if (!repo) return REPOS;
  const d = resolve(repo.startsWith("/") ? repo : join(REPOS, repo));
  if (d === resolve(REPOS) || existsSync(join(d, ".beads", "embeddeddolt"))) return d;
  // repos-w2vvr.5: falling back to ~/repos put a studio's card in the wrong db and its --blocks dep failed only as a warning.
  throw new Error(`--repo ${d} has no bead db (${join(d, ".beads", "embeddeddolt")}); /decide reads: ${allDirs().join(", ")}`);
}
const allDirs = () => [REPOS, ...readdirSync(REPOS).map((n) => join(REPOS, n)).filter((d) => existsSync(join(d, ".beads", "embeddeddolt")))];

// Every bead id in every db: one `bd list` per db, run in parallel (~1s). Only called when a card has an id-shaped token.
// ponytail: fails open (a db that errors adds no ids); the lint guards readability, not security.
function realBeadIds(): Set<string> {
  const out = join(tmpdir(), `decide-ids-${process.pid}`);
  mkdirSync(out, { recursive: true });
  Bun.spawnSync(["bash", "-c", 'o=$1; shift; i=0; for d; do i=$((i+1)); bd -C "$d" list --all -n 0 --json > "$o/$i" 2>/dev/null & done; wait', "_", out, ...allDirs()]);
  const ids = new Set<string>();
  for (const f of readdirSync(out)) try { for (const b of JSON.parse(readFileSync(join(out, f), "utf8"))) ids.add(b.id); } catch {}
  rmSync(out, { recursive: true, force: true });
  return ids;
}

function bd(dir: string, ...args: string[]): string {
  const r = Bun.spawnSync(["bd", "-C", dir, ...args], { stderr: "pipe" });
  if (r.exitCode !== 0) throw new Error(`bd ${args.slice(0, 2).join(" ")}: ${r.stderr.toString().trim()}`);
  return r.stdout.toString();
}

// Accept A runs the pin, so A must say so: a card whose A means Done, Answer or Not now would run on a click that meant something else.
export const RUN_TITLE = /^Run\b/;
const noRun = (a: Args) => { if (a.run) throw new Error("--run only on ask cards; option A there is the run"); };

function ask(a: Args, card: { q: string; opts: string[]; kind?: string }) {
  const s = (k: string) => (typeof a[k] === "string" ? (a[k] as string) : undefined);
  const head = s("title"), kind = s("kind") ?? card.kind;
  if (!head) throw new Error("--title is required: the recommendation headline, plain words, no ids or hashes");
  const K = kind && KINDS.find((k) => k.toLowerCase() === kind.toLowerCase());
  if (!K) throw new Error(`--kind is required: ${KINDS.join("|").toLowerCase()}`);
  if (K === "Post-mortem" && s("blocks")) throw new Error("a post-mortem never blocks: the decision is already acted on (drop --blocks)");
  const title = `[${K}] ${head}`;
  // An existing image/.html --evidence doubles as --art, so every caller's chart renders without changing callers.
  const ev = s("evidence");
  const art = a.art.length ? a.art : ev && artKind(ev) && isFile(ev) ? [ev] : [];
  if (art.length > 3) throw new Error(`${art.length} --art, max 3 (the inbox renders 3 groups)`);
  const staged = art.map((p) => stageArt(p)); // copied only once the card passes lint, below
  const base = buildCard({ ...card, arts: staged.map((g) => g.el), adds: s("adds"), context: s("context"), evidence: ev, latency: s("latency"), meanwhile: s("meanwhile"), replaces: s("replaces") });
  if (s("run") && !RUN_TITLE.test(card.opts[0] ?? "")) throw new Error('--run needs the first --opt titled "Run ..." (accept A runs the script)');
  if (s("run") && !runNeedsCard(readFileSync(s("run")!, "utf8"))) {
    throw new Error(`--run card refused: script crosses no human-only line, so no operator card is needed. Use: bun skills/deploy-agent/deploy-run.ts --grant <lead> --script ${resolve(s("run")!)} after a review CLEAR (repos-jedj)`);
  }
  const run = s("run") ? pinRun(s("run")!, undefined, !a.dry) : "";
  const body = run ? `${base}${base.endsWith("\n") ? "" : "\n"}\n${run}\n` : base;
  // lintCard checks bead ids in the title and <q> only; scanning the body ran the slow bd scan for evidence paths and /webui/cards names
  const ids = ID_SHAPE.test(`${title}\n${card.q}`) ? realBeadIds() : new Set<string>();
  ID_SHAPE.lastIndex = 0;
  const err = lintCard(title, body, (t) => ids.has(t));
  if (err.length) throw new Error(err.map((e) => `card: ${e}`).join("\n"));
  const dir = repoDir(s("repo")); // before --dry, so a dry run fails on a --repo with no bead db just as a real post would
  if (a.dry) return console.log(`${title}\n${body}\n(dry run: nothing posted; would post to ${dir})`);
  for (const g of staged) g.copy();
  const f = join(tmpdir(), `decide-${process.pid}.md`);
  writeFileSync(f, body);
  const id = JSON.parse(bd(dir, "create", title, "-p", s("p") ?? (K === "Post-mortem" ? "3" : "2"), "-t", "decision", "-l", "human", "--body-file", f, "--json")).id as string;
  console.log(id); // printed first: the card is live even if a link below fails
  // repos-m1ft3: a card can be created in a hidden state (label decided, no human). Read it back and fail loudly.
  const shownArr = JSON.parse(bd(dir, "show", id, "--json"));
  const shown = Array.isArray(shownArr) ? shownArr[0] : shownArr;
  const labels = (shown?.labels ?? []).join(" ");
  if (!labels.includes("human") && shown?.assignee !== "a-canary") {
    throw new Error(`${id} posted but has no human label and no operator assignee — /inbox will not show it. Labels: ${labels || "(none)"}`);
  }
  if (labels.includes("decided")) {
    throw new Error(`${id} posted but has the decided label — /inbox filters it out. Post cards open; decided is set when the operator answers.`);
  }
  const link = (what: string, ...args: string[]) => { try { bd(dir, ...args); } catch (e) { console.error(`${id} posted, but ${what} failed: ${(e as Error).message}`); } };
  if (s("blocks")) link(`dep ${s("blocks")} → ${id}`, "dep", "add", s("blocks")!, id);
  if (s("replaces")) link(`closing ${s("replaces")}`, "close", s("replaces")!, "--reason", `replaced by ${id}`);
}

function answers(a: Args) {
  const rows = [];
  let skipped = 0;
  for (const dir of typeof a.repo === "string" ? [repoDir(a.repo)] : allDirs()) {
    // one failing db warns and is skipped, so it cannot hide every other db's answers
    try {
      for (const b of JSON.parse(bd(dir, "list", "--label", "decided", "--json") || "[]")) {
        const last = (JSON.parse(bd(dir, "comments", b.id, "--json") || "[]") as { text: string }[])
          .map((c) => parseDecision(c.text)).filter(Boolean).at(-1);
        if (!last) continue;
        const title = new RegExp(`<option id="${last.option}"[^>]*title="([^"]*)"`).exec(b.description ?? "")?.[1] ?? "";
        rows.push({ id: b.id, dir, title: b.title, ...last, optionTitle: title });
      }
    } catch (e) { skipped++; console.error(`warning: skipped ${dir}: ${(e as Error).message}`); }
  }
  if (skipped) process.exitCode = 1; // the rows printed are real, but the list is incomplete (plain and --json)
  if (a.json) return console.log(JSON.stringify(rows, null, 2));
  for (const r of rows) console.log(`${r.id}  ${r.verb}${r.option ? ` ${r.option}${r.optionTitle ? ` (${r.optionTitle})` : ""}` : ""}${r.note ? `: ${r.note}` : ""}  — ${r.title}`);
}

if (import.meta.main) {
  const a = parseArgs(Bun.argv.slice(2));
  try {
    switch (a._[0]) {
      case "ask": ask(a, { q: String(a.q ?? ""), opts: a.opt }); break;
      case "task": noRun(a); ask(a, { ...taskCard(String(a.do ?? "")), kind: "Task" }); break;
      case "text": {
        noRun(a);
        if (typeof a.default !== "string") throw new Error('text needs --default "what you do if skipped"');
        ask(a, textCard(String(a.q ?? ""), a.default));
        break;
      }
      case "answers": answers(a); break;
      case "done": {
        const id = a._[1], dir = repoDir(a.repo as string | undefined);
        if (!id || typeof a.reason !== "string") throw new Error('usage: done <id> --reason "what you did"');
        // close first: a failed close must keep the label, or the card drops out of /inbox and answers
        bd(dir, "close", id, "--reason", a.reason);
        bd(dir, "label", "remove", id, "decided");
        break;
      }
      default: console.error("usage: decide.ts ask|task|text|answers|done (see header)"); process.exit(2);
    }
  } catch (e) { console.error((e as Error).message); process.exit(1); }
}
