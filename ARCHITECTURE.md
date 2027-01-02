# Architecture

How the factory is put together, where its state lives, and how it fails. For setup and daily use, see the [README](README.md).

## In one paragraph

Five Claude Code bots in Orca share a group room per project: four run the pipeline, and the Architect advises on architecture when asked. You start a task by mentioning the Planner. Each pipeline bot finishes its step by mentioning the next one, and records the step as a comment on the spec issue in GitHub. Code is built and reviewed on a branch before any pull request exists. What follows depends on the spec's PR mode: in independent mode the Coder merges through a strict merge gate, in supervised mode you merge a stack of small PRs. GitHub is the record; the room is only where the conversation happens.

This is not yet an autonomous factory: you start every task and decide every hand-off from planning to building. In supervised mode you also merge every PR. [Toward a real factory](#toward-a-real-factory) lists what would change that.

## Components

| Component | Role | Product |
| --- | --- | --- |
| Orchestrator | Runs the bots, routes `@mentions` between them, creates worktrees for their workers | Orca (group rooms, bots, workers) |
| Bots | Planner, Designer, Coder, Reviewer and the optional Architect: one prompt (`SOUL.md`), one model and a set of linked skills each | Orca bots running Claude Code |
| Workers | Claude Code sessions a bot starts in their own git worktree to change code | Orca workers |
| Ticket tracker | Specs and tickets, the hand-off record, labels | GitHub Issues |
| Git host | Branches, PRs, reviews | GitHub |
| Final check | Build, lint, typecheck, tests on every PR | GitHub Actions (`ci.yml` in each project; the factory's own `ci.yml` tests its scripts on Windows and macOS) |
| Skills | How each bot does its job | Claude Code plugins and git skill sources mirrored for the bots, the Architect's two cloud plugins, and each repo's own `.claude/skills/` |
| Machine scripts | Keep skills and worktrees ready | macOS: `orca-skill-sync.sh` (launchd), `orca-worktree-setup.sh`. Windows: `orca-skill-sync.ps1` (Task Scheduler), `orca-worktree-setup.ps1`. Orca runs the worktree script as the Setup Script |

## The bots

| Bot | Model | Input | Output | Waits for you |
| --- | --- | --- | --- | --- |
| Planner | Opus 5.6 | Your request in the room | Spec + tickets on GitHub, using the repo's issue templates | During grilling, and before every hand-off |
| Designer | Opus 5.6 | A spec with a UI ticket | `DESIGN.md`, a design folder (Stitch screens, a Claude design link or an HTML prototype, in the order of `DESIGN_BACKENDS`) and screenshots on branch `spec-<N>`, after you approve | Always: you approve every design |
| Coder | Sonnet 5.6 | A spec issue and its size | Branch `spec-<N>`, then a PR after approval (independent: it merges it; supervised: a stack of slice PRs) | Only when the spec is unclear or a branch already exists |
| Reviewer | Opus 5.6 | Mode 1: a branch or slice from the Coder. PR review (independent): the Coder's PR. Mode 2: any PR link | Mode 1: verdict in the room and on the spec. PR review and mode 2: a GitHub review | Mode 2: for your verdict |
| Architect | Opus 5.6 | Your question, or the Planner's after you say yes | Options with one recommendation in the room; proposed text of a record or skill; the choice handed to the Planner. It builds nothing | You choose, approve any text, and agree to a subscription before it reads Azure |

Model choices: the Planner, Designer, Reviewer and Architect spend few tokens where a mistake is expensive, so they get the stronger model. The Coder spends most of the tokens, so it runs on Sonnet; a task that fails twice on something genuinely hard can be rerun on Opus. The Reviewer must be at least as strong as the Coder, or it can't catch what the Coder missed. See [docs/models.md](docs/models.md).

## Flow

```plaintext
@Planner [project] <request>
  │
  ├─ reads CLAUDE.md, GLOSSARY.md, ADRs
  ├─ grills you (grill-with-docs)               ◀── you answer
  │    ┊ optional: a new service, database, environment, hosting change or real cost?
  │    ┊ "Do you want the Architect's advice first?"   ◀── you decide
  │    └┄ yes: @Architect, options and one recommendation  ◀── you choose
  │         └┄ @Planner: the choice goes into the spec before any forward
  ├─ to-spec, to-tickets → GitHub Issues
  └─ "Spec #N ready, size S. Forward to the Designer in independent or supervised mode
      (recommended: <default>), or leave it as a ticket?" ◀── you decide
     (the coder instead of the Designer when no ticket is frontend: true)
        │ forward (supervised: first cut each ticket into size S sub-tickets)
        ▼
     Designer (only for a spec with a UI ticket)
  ├─ push spec-<N>, DESIGN.md extracted or updated and linted
  ├─ Modern Web Guidance lookup (guide IDs listed)
  ├─ screens from the first available backend (DESIGN_BACKENDS: Stitch, Claude design, HTML prototype)
  ├─ "Approve the design, or what should change?"  ◀── you decide
  └─ "Designer: design ready at <sha>", @Coder
        │
        ▼
     Coder
  ├─ branch exists with "Designer: design ready"? → continue on it
  ├─ branch exists without it? → "Resume or leave?" and stop
  ├─ otherwise push spec-<N>, comment "started"
  ├─ Modern Web Guidance lookup before a frontend ticket (guide IDs noted)
  ├─ implement (S/M) or implement-spec (L), tdd, affected tests only
  └─ comment "ready for review at <sha>" (with the guide IDs), @Reviewer
        │
        ▼
     Reviewer (mode 1)
  ├─ build locally and run the tests related to the change (full suite only if shared test setup, build config or dependencies changed), code-review against the spec
  ├─ UI changes: no guide IDs = FAIL; each changed screen opened in Chrome DevTools, compared with the design and DESIGN.md, console and performance checked; screenshots (video only if the spec asks)
  ├─ FAIL #1 → @Coder fix → back to Reviewer (new diff only)
  ├─ FAIL #2 → label blocked, tag you, stop
  └─ APPROVED → @Coder
        │
        ├─ independent ─────────────────────────────────────────────
        │    Coder opens the PR (closes tickets; last repo: spec too), Reviewer requested
        │    CI, Claude review and the Reviewer's GitHub review on the PR
        │      ├─ changes requested #1 → one fix round → both review again
        │      └─ changes requested #2 → label the PR blocked, tag you, stop
        │    merge gate: checks green, Reviewer approved, every Claude thread resolved
        │      └─ Coder merges (no rights: "PR ready to merge") and posts "Timing:"
        │
        └─ supervised, once per slice k of N ───────────────────────
             Coder builds spec-<N>-slice-<k> on the previous slice's branch
             Reviewer reviews the slice (one fix round per slice)
             Coder opens its PR on the previous slice's branch (first: main),
             then starts slice k+1; after the last PR it posts "Timing:" and stops
             you review and merge, bottom first; the next PR moves onto main
```

The Architect can also be asked directly, outside a spec. It hands to the Planner when there is something to build: an approved record or skill, or an idea you pick from its "Could be better" list.

## Where state lives

The spec issue is the source of truth. Bots keep no state of their own that the next step depends on: the room is conversation, and each bot's `MEMORY.md` is shared across all rooms, so neither can be trusted to say where a task stands.

Every step writes a comment on the spec issue:

| Comment | Written by | When |
| --- | --- | --- |
| `Planner: forwarded to Coder, mode <mode>` (or `to Designer`) | Planner | You chose forward and the mode |
| `Coder: started on spec-<N>` | Coder | Branch created and pushed |
| `Coder: ready for review at <sha>` | Coder | Each hand-off to the Reviewer |
| `APPROVED` / `FAIL` + findings | Reviewer | Each mode 1 review and PR review |
| `Coder: slice <k>/<N> ready for review at <sha>` | Coder | Supervised: each slice hand-off |
| `Coder: merged <PR> at <sha>` | Coder | Independent: after the merge |
| `Timing:` | Coder | After the merge, the ready-to-merge stop or the last slice PR |

Labels carry what filters and humans need at a glance:

| Label | Set by | Meaning |
| --- | --- | --- |
| `ready-for-agent` | Planner (via to-spec) | Spec published |
| `size:S`, `size:M`, `size:L` | Planner | Chooses `implement` or `implement-spec` (supervised: always `implement`, one slice at a time) |
| `frontend` | Planner, per ticket | Routes the spec to the Designer; the Coder looks up Modern Web Guidance; the Reviewer checks the screens in Chrome DevTools |
| `blocked` | Reviewer (spec issue), Coder (PR, independent) | Failed review twice; waiting for you |

Because comments carry timestamps, the `Timing:` summary is computed from them, never estimated. The gap between `forwarded` and `started` is worktree setup plus agent start-up.

## Hand-offs

Bots hand off by `@mention` in the project's room: a mention in a bot's reply gives that bot the next turn. Every hand-off names the issue (and the branch or PR), so parallel tasks in one room don't mix.

Orca puts no limit on hand-offs in a room. A chain runs until someone presses **Stop**. The prompts' one-fix-round rule is the only automatic brake.

## PR modes

The mode is per spec, chosen when you forward it and recorded in the forward comment. A project's default is a line in its `CLAUDE.md` (multi-repo: the lead repo's): `Default PR mode: independent` or `Default PR mode: supervised`; without it, supervised. A spec you start directly with the Coder uses the default.

**Independent.** The merge gate is strict, and judged on the head commit: every check green, an approval from the Reviewer, and every Claude review comment, nits included, fixed or answered with its thread resolved. The Claude review can post from the Reviewer's account, so the Reviewer's approval counts only when it starts with `Reviewer verdict for commit <sha>`, and each review is judged by its own latest verdict. A repo with no Claude review is gated on the other two. The Coder ends its turn after handing the PR to the Reviewer and goes on when the verdict comes back. The Coder pushes at most one nit round before any request for changes and one fix round after it, so the review loop ends. It merges with the repo's normal merge method, never with `--admin`.

**Supervised.** The Planner slices, because it runs on the stronger model; the Coder never re-slices or reorders, and goes back to the Planner when a slice can't be built. The stack is plain PRs: slice `k` lives on `spec-<N>-slice-<k>` and its PR is based on slice `k-1`'s branch. GitHub retargets a PR to `main` only when the merged branch is deleted, so the Coder checks after each merge and changes the base itself. Nothing is ever merged into a branch whose PR is already merged. A fix for an earlier slice goes into a later one, unless you ask for it on the open PR.

## Brakes

| Brake | Where |
| --- | --- |
| Automated checks | The Coder's affected tests, lint and typecheck; the Reviewer's full local run; CI on the PR |
| Automated review | A separate Reviewer with a fresh context, checking standards and the spec; in independent mode also the Claude review on the PR |
| Merge gate | Independent mode only: green checks, the Reviewer's approval, every Claude thread resolved |
| Architect limits | Advice only. Live Azure only after the hook check passes and you agree to a subscription. The hook watches only the Bash tool. The Azure server runs `--read-only`, so it refuses changes, but which subscription it reads and that it asks for no secret rest on the prompt, as do scripts |
| Human gates | You answer the grilling, decide whether the Architect joins, decide each forward, give every mode 2 verdict, unblock `blocked` specs and, in supervised mode, merge every PR |
| Loop cap | One fix round (per slice, and per PR in independent mode), then `blocked` |

Review happens before the PR on purpose: the Reviewer never waits for CI, and CI runs on code that already passed review. Only the Coder waits, at the independent merge gate. A CI failure after approval means the Reviewer's local commands miss something CI runs; the fix is to add it to the project's `CLAUDE.md`.

## Concurrency and recovery

**Duplicate runs.** The Coder pushes `spec-<N>` (supervised: `spec-<N>-slice-1`) before writing any code. A second run on the same spec finds the branch and stops with "Resume or leave?". Two runs started within the same second can still both pass the check; that case is rare enough to accept.

**Parallel tasks.** Each top-level post in a room is its own chain, and each build runs in its own worktree. Turns for the same bot may queue. Two tasks touching the same shared package should run one after the other.

**Recovery.** Every bot reads the spec issue's comments before acting. The Planner continues an existing spec instead of creating a new one, the Coder resumes on the existing branch without redoing finished tickets, and the Reviewer reposts its verdict if the commit hasn't changed.

## Projects with several repos

One room per project, one spec per feature, one repo per hand-off:

- The spec lives in the lead repo, usually the backend. Each ticket lives in the repo it changes, as a sub-issue of the spec.
- API and contract tickets block the UI tickets that use them.
- Issues are always written `owner/repo#N`. The branch is named after the spec's repo and number, the same in every repo.
- The Coder finishes one repo's loop (review, then PR, and in independent mode the merge) before starting the next. Only the last repo closes the spec: in independent mode with its PR, in supervised mode with its last slice. A UI branch is reviewed against the backend branch it depends on.

## Skills

Four layers, most general first:

1. **mattpocock/skills** runs the pipeline: grilling, spec, tickets, implement, TDD, code review.
2. **addyosmani/agent-skills** adds what mattpocock lacks: frontend engineering, framework docs, accessibility, security.
3. **The Designer's sources**: Google's demolab (`gemini-frontend-design`), Modern Web Guidance (also used by the Coder and the Reviewer) and Stitch's design skills.
4. **The repo's own `.claude/skills/`** hold that project's conventions and win over all of the above.

The Architect also has the `azure` and `environments` plugins of [cloud-agent-skills](https://github.com/stratisd-labs/cloud-agent-skills): skills, the hook that blocks Azure changes, and the Microsoft Learn and Azure servers. `BOT_PLUGINS` installs them in its bot folder, so no other bot loads them.

The plugins overlap (two TDD skills, two code-review skills). Each prompt has an allowed list and a never list so only one of each fires. The Planner uses no repo skills: it reads `CLAUDE.md`, `GLOSSARY.md` and ADRs instead, because repo skills are about how to write code and the Planner writes no code.

**Why the mirror.** Orca gives a bot its skills from linked projects, not from your Claude Code plugins, and it ignores symlinks that leave a linked folder ([stablyai/orca#48777](https://github.com/stablyai/orca/issues/48777)). `orca-skill-sync.sh` copies each plugin's newest installed version into `~/orca-skills/<plugin>/.claude/skills` as real files, hourly. Bots link that folder. Workers run inside a project's worktree and pick up its plugins and repo skills like any Claude Code session.

Plugins update themselves (mattpocock through Anthropic's official marketplace, addyosmani through `autoUpdate` in each project's settings). A bot that suddenly behaves differently has usually picked up a plugin change.

## Worktrees

Each project's Orca Setup Script calls `orca-worktree-setup.sh` when a worktree is created. If the lockfile matches the main checkout, it clones `node_modules` from there (copy-on-write on APFS: near-instant, no extra disk) and copies `.env*`, `.mcp.json` and the `.angular` cache. If the lockfile differs, it installs with the package cache preferred. Keep the main checkout's dependencies current: worktrees only get what's installed there.

## Identities

Bots act on GitHub through accounts set in `config.env`. The Reviewer uses its own account, because GitHub doesn't let an account approve a PR it opened. Owners listed in `GITHUB_ALT_OWNERS` use the alternate account for every bot, so in their repos independent mode can't get an approval and ends with the PR waiting for you.

## Design decisions

| Decision | Why | Rejected alternative |
| --- | --- | --- |
| Review before the PR, in both modes | No waiting on CI, and CI sees only reviewed code. Independent mode adds a review on the PR for the merge gate | Only reviewing on the PR after CI |
| The Planner always asks before forwarding | Not every spec should be built now | Auto-forward |
| Size-based build: `implement` for S/M, `implement-spec` for L; supervised slices always `implement` | `implement-spec`'s sub-agents and merges are overhead on small changes | Always `implement-spec` |
| Coder skips its skill's built-in review | The Reviewer does it, with a fresh context | Two reviews |
| Progress per finished ticket, not every 5 minutes | Agents have no clock; ticket counts are real percentages | Timed status reports |
| Mode 2 verdict is always yours | A review on someone else's PR goes out under your account | The bot approves or blocks |
| The Architect advises and never builds, and joins planning only on your yes | Advice and building stay apart, and small specs aren't slowed down | Running on every spec |
| State on the spec issue | Survives crashes, compaction and restarts; gives timing for free | State in the room or `MEMORY.md` |
| One room per project | One spec can cover a whole feature across repos | One room per repo |
| Shared bots across rooms | One set of prompts to maintain | A bot set per project |

## Known failure modes

| Failure | Effect | Guard |
| --- | --- | --- |
| Two bots @mention each other in a loop | Endless chain, token burn | One fix round; press Stop |
| A model-invoked skill from the wrong plugin fires | Two methods, conflicting output | Never lists in each prompt |
| Plugin update changes a skill | A bot behaves differently overnight | Check plugin changelogs first |
| Repo context missing a scope constraint | Spec ignores a hard limit | Put limits in `CLAUDE.md` or an ADR, not only in a skill |
| Thin test suite | "Tests pass" means little; broken code gets approved | Build the suite before trusting the factory |
| `MEMORY.md` leaks between rooms | A bot carries one project's notes into another | Tag every request with `[project]` |
| The Azure hook is inactive (no Node.js, plugin not loaded) | An Azure change would not be blocked | The Architect checks the hook before it uses Azure and stays off it on anything but a pass |
| Worktree lockfile differs | Slow start while dependencies install | Keep the main checkout current |

## Toward a real factory

A software factory runs tasks without waiting on a human: a run ends, and a later change in the tracker or Git host triggers the next run. Steps from here, in order:

1. **Measure.** Read `Timing:` on a handful of tasks to find the real bottleneck.
2. **Triggers instead of mentions.** Adding `ready-for-agent` starts the Coder; a pushed `spec-*` branch starts the Reviewer. Your forward decision becomes applying a label.
3. **Learn from failures.** Run mattpocock's `retro` after every `blocked` spec and every CI failure after approval, and turn each into a check, a prompt rule or a repo skill.

Grilling and mode 2 verdicts stay human. They're the point.
