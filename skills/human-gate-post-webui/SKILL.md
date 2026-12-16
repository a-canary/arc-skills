---
name: human-gate-post-webui
description: 'The only way any agent asks the operator anything — decisions, approvals, design or grilling questions, tasks only a human can do — as a webui /decide card via decide.ts, never in chat and never blocking on the reply. Only for a class on org-chart.md "Leads decide" (owner 2026-11-29); everything else self-resolves via docs/ke/counsel/review/experiment. Triggers: about to ask the user a question, "surface this to the developer", "post a human-gate", "this needs the developer''s call", "interview the operator", "grill me", "flag a taste choice".'
---

# Human-Gate-Post-Webui

The **only** channel for asking the operator anything (operator ruling 2026-11-07: /decide replaces and supersedes agents asking in chat, AskUserQuestion included).
A question typed into chat counts as never asked. [INVENTORY.md](INVENTORY.md) records what each old asking path became.
A bead labelled `human` is the async surface: webui `/decide` shows one card at
a time and the developer answers on their approve/deny cadence. This skill posts the gate and **returns
you to other work in the same breath** — it is a note left on the board, never a
wait.

ADR-0011 (question-free execution): executing agents may not *ask and wait*.
Post-PRD uncertainty self-resolves via **docs · ke-research · /counsel**. This
skill is the narrow exception ADR-0011 keeps: a problem genuinely un-self-
resolvable is *posted to /decide*, then execution continues elsewhere. If you
find yourself reaching for this more than rarely, the gate belongs earlier (in
planning Chat / a reference artifact), not mid-execution.

## 0. Is this actually a human-gate? (the filter)

Most things that *feel* like a gate are not. Before posting, rule out:

- **Self-resolvable** — docs, ke:recall, or /counsel can decide it. Then DO
  that; don't post. /counsel is the named substitute for the user on most forks
  ([[counsel-over-asking]]).
- **A default exists** — reversible + a sensible default? Take the default,
  note it in one line, proceed. A gate is for decisions with no safe default.
- **Not the human's to make** — a fact you can verify in the repo, a choice the
  code/CHOICES.md already settles. Verify, don't ask.

Post ONLY for a class on the one list, org-chart.md "Leads decide" item 3
(owner 2026-11-29): an action only the operator can take or has kept (an
account, an API key or credential, access you lack, money, signing, filing,
sudo, live order paths, repo visibility and access, a new repo, seat or lead,
a public release, anything irreversible, your role's human-only steps),
something highly concerning, or a question research, explorations and tests
cannot settle. Unsure whether it is on the list? It is a card. Removing or
weakening a gate or guard is a card (concerning). Taste, direction, design and
passing a review gate are not cards: decide them with /counsel or a Defend
review, then act; the operator watches the feed and the daily brief.
After acting on a high-level architecture, strategy or taste decision (how a system or studio is built or run beyond one ticket, what a lead pursues or drops, how something public looks or reads), post one post-mortem card: `--kind post-mortem`,
class `post-mortem:`, options Keep (rec) then Change. It never blocks and nobody waits on it; bug
fixes, implementation details and routine ops get none; A decision that is also on the list above still gets its card before acting; a post-mortem never stands in for one. (owner 2026-11-29: "Inbox should contain post-mortums with options keep or change decisions, keep it high level archetecture, strategy, and taste decisions only.").

## 1. The latency test — is the gate cheaper than the wait?

The whole point. A human-gate costs **human-reply latency** (hours; on the
mobile cadence ~2-4h, overnight far longer). Before posting a *choice between
options*, price the wait against the options:

> Option A (5 min + $1) vs Option B (1 hr + $0), but the human is ~12 h away —
> waiting cost more than either option. You should have just PICKED one.

Rule: **if the wait costs more than the delta between the options, don't gate —
pick the reversible/cheaper-to-undo option and proceed**, logging the choice +
why you didn't wait (`bd note` on your own bead, no gate). Gate only when the options are
expensive or irreversible *enough that human-reply latency is the smaller cost*
— i.e. picking wrong is costlier than waiting. Spend/publish/delete/account
gates are (almost) always worth the wait because picking wrong is
irreversible; a two-way-door implementation choice almost never is.

State the latency reasoning in the post so the developer sees you did the math.

## 2. Write the gate — one `human` bead in the `<decide>` schema

One bead in a db `/decide` scans: `~/repos` itself, or a `~/repos/<name>` that
keeps its own `.beads/embeddeddolt`. Pass `-C` explicitly — run from `~` and
`bd` resolves to `~/.beads`, which `/decide` never reads. The developer reads it
on mobile, one card at a time: concise context, a clear question, and options
whose trade-offs are stated (operator 2026-10-28).

A card is **one decision the operator can make in one tap**. Not a card:

- **Status, FYI, "done", "blocked on X"**: `bd note` your own bead. No question means no card.
- **A task for the operator** (power-cycle a host, rotate a key): still a decision card. Use `<q>Will you <do X> today?</q>` with options `Done` / `Not now`.
- **Several decisions**: one card each. **Steps of one rollout** (deploy batches 1-8) get ONE card ("all / first N / none"), never N cards.
- **New facts on an open card**: never append comments. A card that grew 10 update comments drew "Too much context, rewrite" on 10-30. Close it and post a fresh card, with "replaces <old-id>" in the evidence.

Post with `decide.ts`. It builds the card, runs `lint-card.ts`, files the `human` bead in the right db and prints its id; a card that fails the lint does not post:

```
D=~/repos/arc-skills/skills/human-gate-post-webui/decide.ts
bun $D ask --repo <repo> --kind design|prototype|deploy|post-mortem --title "<recommendation headline>" \
  --q "<one question>?" --context "<Problem: what is wrong, why now, one example>" \
  --adds "<class>: <the judgement only the operator adds>" \
  --opt "<rec title> | <gain>. <cost>." --opt "<title> | <gain>. <cost>." \
  --evidence "<file:line refs>" --latency "<§1 math>" --meanwhile "<what you moved to>" \
  [-p 0-3] [--blocks <your-bead>] [--replaces <old-gate>] [--dry]
bun $D task --repo <repo> --title "<the task, plain words>" --context "<Problem>" --do "<do X>" ...   # Will you <do X> today? Done / Not now
```

bun $D text --repo <repo> --kind design --title "<what you need>" --context "<Problem>" --q "<question>?" --default "<what you do if skipped>" ...   # typed answer arrives in the reply note
```

The first `--opt` is the recommendation (`rec="1"`). `--dry` prints the card and the bead db it would post to, without posting; a `--repo` with no bead db fails there too.
`--art <file>` (up to 3; image or `.html`) puts a chart or page inline on the card: decide.ts copies it to `~/vault/webui/cards/` and writes the `<art>` the inbox renders. With no `--art`, an image or `.html` `--evidence` file counts as one.

**After posting, verify the card is visible before telling anyone it is up.** Run `bd -C <db> show <id>` with the db path explicit (e.g. `bd -C ~/repos/<repo> show <id>`), not a bare `bd show <id>`. Two bead databases can share a prefix; a bare `bd show` from ~/repos cannot see ~/repos/<repo>. **Confirm `LABELS: human` (or assignee a-canary) and NOT `decided`.** A card labelled `decided` with no `human` label is invisible to /inbox (repos-m1ft3: three trading PRs sat hidden tonight because of it). decide.ts now asserts this on post and exits non-zero if it fails.
`--adds` is required on every card (repos-0f2e, operator 2026-11-16: "maximize my contribution per card"). It starts with the card's class and a colon: account, key, access, money, irreversible, release, human-only, concerning, unsettled or post-mortem (owner 2026-11-29; signing, filing, sudo, live orders, repo visibility and a new repo, seat or lead are human-only); the lint refuses any other. If nothing in it needs the operator, don't post the card: decide it yourself (changing a guard is a card, §0). The lint refuses meat-proxy cards (re-accept, re-approve, run the reviewed command, type this line).
`--run` cards only for scripts that cross a `skills/deploy-agent/human-only.txt` line; everything else goes through a Lead grant (`deploy-run.ts --grant`, repos-jedj).
Need a description, a path, an artifact, access? Use `text`: the operator accepts "Answer in note" and types it.

Grilling, interviews and design questions go the same way: one card per decision, independent branches posted together, a dependent question posted only after its parent is answered (`--blocks` keeps your bead out of `bd ready` meanwhile). Finish a grilling run with a card asking whether you have reached a shared understanding before you act on it.

The body `decide.ts` builds has this shape:

Card body:

```
<decide><q>Which model may the agent-pub container use?</q><context>agent-pub moves into a rootless container whose only network path is the lane proxy. Example: today a review shells out to Claude Opus; inside the container that call has no route unless we give it one.</context><option id="A" rec="1" title="Keep Opus">Reviews keep today's quality. Costs Claude budget and puts a Claude credential inside the container.</option><option id="B" title="Qwen only (V100)">No Claude spend and nothing secret in the container. Weaker reviews on hard diffs.</option></decide>

Evidence: <facts that make it a gate, file:line refs>
Latency: <why gated not defaulted (§1 math)>
Meanwhile: <the unblocked work you moved to>
```

Rules. `/decide` renders the card from them and shows `card malformed: <why>` in red when one is broken. `lint-card.ts` enforces the caps; 0 of the 30 cards posted 10-24..10-31 passed it.

- Title (operator format 2026-11-07): `[Design|Prototype|Deploy] <recommendation headline>`, built from `--kind` + `--title`; `task` cards get `[Task]`. ≤80 chars, plain words. No SHAs, paths or bead ids: the operator does not know them. Example: `[Deploy] Ship two trading fixes before the Monday cycle`.
- `<q>`: exactly one question, ending `?`, ≤140 chars. It is the card's headline.
- `<context>`: required. It is the Problem line: what is wrong, why now, one concrete example. ≤400 chars, plain words.
- `<option>`: 2-4, each with a unique `id` A-E and a `title` of ≤5 words. The body is ≤200 chars and names the gain AND the cost. An option with no stated cost is not a trade-off.
- `rec="1"`: on exactly one option, listed first, the one you would pick. No recommendation means you have not done the thinking yet.
- Whole `<decide>` block: ≤900 chars. SHAs, paths, ids and the long story go after `</decide>` (Evidence/Latency/Meanwhile), folded behind "details".
- If your work depends on the answer, `bd dep add <your-bead> <gate-bead>`: it
  drops out of `bd ready` until the gate bead is **closed** — deciding alone
  leaves it open, so close it once you have acted on the answer (§3).
- Never write ledger `feedback` rows (source='human-gate') or HITL `issues` for
  this — that legacy queue is folded away on /decide and nobody reads it.
- A gate is a **measurement** (UM-0500): cite real `file:line`/data, never a
  fabricated number to make the gate look urgent. Nothing to decide, only to log?
  `bd note` your own bead — no gate.

## 3. Keep moving — the non-negotiable half

The post is fire-and-forget. **Do NOT wait, poll, or ScheduleWakeup to check for
a reply.** Immediately:

1. **Find unblocked alternatives** — other issues on the board, other slices of
   the same PRD that don't depend on this decision, the next repo in the walk.
2. **Explore around the gate** — prototype BOTH options cheaply if that de-risks
   the eventual answer (a paper-prototype of each, thrown away when the human
   picks). Exploration that makes the human's choice better-informed is itself
   progress.
3. **Batch gates** — if several gates accrue, they land together on the
   developer's next cadence pass; that's fine. Don't serialize your own work on
   them.

The developer's reply arrives async as a comment on the bead. `bun $D answers [--repo <repo>]` lists every answered card with its verb, option and note; check it at the start of each turn or tick, never in a wait loop. What each button means for you:

| Comment | Bead state | You do |
| --- | --- | --- |
| `DECISION accept <X>: <note>` | `human`→`decided` | Execute option X (the note refines it), then `bun $D done <gate> --reason "<what you did>"` (clears `decided`, closes the gate) so dependents unblock. |
| `DECISION reject: <note>` | `human`→`decided` | Drop the proposal; the note usually says why. Close with the reason. |
| `DECISION reply: <text>` | `human`→`decided` | They deferred WITH a question or concern. Answer it; if a decision remains, close this bead and post a NEW card that resolves the concern ("replaces <old-id>"). |
| `DECISION refresh` | un-deferred, `decided` | They pulled it back from the revisit list. Still relevant? Moot → close with the reason; else rewrite to current facts and swap `decided`→`human`. |
| `DECISION skip` | still `human`, back of the queue | Nothing — they will see it again. Do not re-post it. |
| `DECISION defer until +Nd` | `deferred`, keeps `human` | Nothing until it resurfaces. Leave it open. |

A post-mortem's accept A (Keep) needs only `done`. Accept B (Change) means rework or undo the decision as the note says, then `done`.

Remove `decided` once you have handled a decision. Or a fresh instruction arrives — you act on it *when it comes*, not by blocking now. A gate
that stalled the agent until the human replied is a broken use of this skill
(it re-couples throughput to human latency, the exact thing ADR-0011 cut).

## Judging done

One concise `human` bead per genuine gate in the `<decide>` schema (renders without `card malformed`), the §1 latency math shown, evidence
cited real, and the agent already working something else by the end of the same
turn. A run that posted a self-resolvable question, wrote a ledger feedback row,
gated a defaultable choice, or *waited* for the reply is broken — redo it.
