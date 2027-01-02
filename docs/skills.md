# Skills

Which skills each bot uses, which it must never use, and why.

## Sources

| Layer | Where it comes from | Reaches the bots through |
| --- | --- | --- |
| [mattpocock/skills](https://github.com/mattpocock/skills) | Plugin `mattpocock-skills@claude-plugins-official` | `~/orca-skills/mattpocock-skills`, mirrored hourly |
| [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) | Plugin `agent-skills@addy-agent-skills` | `~/orca-skills/agent-skills`, mirrored hourly |
| [google-gemini/demolab](https://github.com/google-gemini/demolab) | Plugin `demolab@demolab` (Gemini's `gemini-frontend-design`) | `~/orca-skills/demolab`, mirrored hourly |
| Modern Web Guidance | Plugin `modern-web-guidance@googlechrome` | `~/orca-skills/modern-web-guidance`, mirrored hourly |
| [google-labs-code/stitch-skills](https://github.com/google-labs-code/stitch-skills) | A public git repository, not a plugin | `~/orca-skills/stitch-skills`, mirrored hourly from its newest commit |
| [cloud-agent-skills](https://github.com/stratisd-labs/cloud-agent-skills) | Plugins `azure@cloud-agent-skills` and `environments@cloud-agent-skills` (`BOT_PLUGINS`) | Installed in the Architect's own bot folder, with their hook and servers; not mirrored |
| The project's own skills | Each repo's `.claude/skills/` (and `.agents/skills/`) | The worktree: workers run inside the repo |

mattpocock runs the pipeline: grilling, spec, tickets, implement, TDD, code review. addyosmani fills what mattpocock lacks: frontend engineering, working from official framework docs, accessibility, security. The repo's own skills hold that project's conventions and win over all the plugins when they conflict.

A bot sees the skills of the folders linked to it, and only the Architect has the cloud plugins. What a bot actually uses is decided by its prompt: an allowed list and a never list.

## Planner

| Use | When |
| --- | --- |
| `grill-with-docs` | Phase 1 for code work. Updates `GLOSSARY.md` and ADRs as decisions land. |
| `grill-me` | Phase 1 for non-code work. |
| `grilling`, `domain-modeling`, `codebase-design` | Only inside a grilling session. |
| `prototype` | When a UI or data-model question is easier to settle by trying 2-3 options. |
| `to-spec`, then `to-tickets` | Phase 2. |

**Never:** `implement`, `implement-spec`, `tdd`, `interview-me`, `spec-driven-development`, any review skill.

**No repo skills.** Repo skills describe how to write code, and the Planner writes no code. It reads the repo's `CLAUDE.md`, `GLOSSARY.md` and ADRs instead. Put any constraint that affects scope (a bundle-size budget, a browser to support, an API not to touch) in one of those files, not only in a skill, or the Planner won't see it.

## Designer

| Use | When |
| --- | --- |
| `modern-web-guidance` | Always, as a required numbered step before any design. The guide IDs go in its report. |
| `gemini-frontend-design` | Builds the clickable HTML prototype when neither Stitch nor a Claude design is used. |
| Claude design (the Artifact tools, not a skill) | One of three design backends, in the order of `DESIGN_BACKENDS`: Stitch, Claude design, prototype. Skipped when the Designer can't reach Claude's design artifacts. |
| Stitch's design skills | `extract-design-md` extracts `DESIGN.md` from code or a live site, `generate-design` makes the screens in Stitch when a key is set. |
| `npx @google/design.md lint DESIGN.md` | Lints `DESIGN.md` (a command, not a skill; needs Node.js 22 or newer). |
| The repo's own skills | Always, for UI conventions. |

**Never:** grilling skills, review skills, `implement`, `implement-spec`, `tdd`, or any skill that writes production code. It links only `demolab`, `modern-web-guidance` and `stitch-skills`, not `agent-skills` or `mattpocock-skills`.

**Why the lookup is a numbered step.** Claude skips Modern Web Guidance two times out of three when it is only offered as a skill. A numbered step in the prompt that fails the run when skipped is how the factory enforces it.

## Coder

| Use | When |
| --- | --- |
| `implement` | Size S or M specs: one session. In supervised mode every slice, whatever the spec's size. |
| `implement-spec` | Size L specs with independent tickets: parallel sub-agents. Independent mode only. |
| `tdd` | How every ticket is built. |
| `diagnosing-bugs` | A test fails and the cause isn't obvious. |
| `codebase-design` | A ticket adds or reshapes a module. |
| `frontend-ui-engineering` | Every UI change. |
| `modern-web-guidance` | Required before any `frontend: true` ticket. The guide IDs go in its hand-off. |
| `source-driven-development` | Before using a framework API it's unsure of. |
| `pr` | Only after the Reviewer posts APPROVED. |
| The repo's own skills | Always. They win over the plugins. |

**Never:** grilling skills (`grill-me`, `grill-with-docs`, `grilling`, `interview-me`), because nobody is watching its runs; review skills (`code-review`, `code-review-and-quality`), because the Reviewer does that; `test-driven-development` and `incremental-implementation`, because `tdd` and `implement` already cover them.

**Why size matters.** `implement-spec` explores, starts an implementer sub-agent per ticket in its own worktree, merges each one and runs its own review. On a three-file change that's almost all overhead. `implement` does the same work in one session.

## Reviewer

| Use | When |
| --- | --- |
| `code-review` | Always. Checks the diff against the repo's standards and against the spec. |
| The repo's own skills | Always, as the standards. |
| `security-and-hardening` | The diff touches auth, user input, secrets, tokens or external calls. |
| `accessibility-engineering` | The diff touches UI. |
| Chrome DevTools (MCP tools) | The diff touches UI: opens each changed screen, compares it with the design and `DESIGN.md`, checks the console and performance, posts screenshots. |
| `modern-web-guidance` | The diff touches UI: checks the code against the guide IDs the Coder listed. No IDs is a FAIL. |
| Playwright video | Only when the spec asks for one. |

**Never:** `code-review-and-quality` (`code-review` replaces it), `tdd`, `diagnosing-bugs`, `implement`, `implement-spec`, any grilling skill. The Reviewer reports; it doesn't fix.

## Architect

| Use | When |
| --- | --- |
| `codebase-design` | Questions about modules, interfaces and how code is split. |
| `domain-modeling` | To read and challenge the project's terms and decision records. It edits no file. |
| The `azure-*` skills | Azure questions. |
| `environments-choose-shape` | Which environments a product needs. |
| The repo's own skills | Always. They win over the plugins. |

**Never:** `implement`, `tdd`, `to-spec`, `to-tickets`, grilling and review skills, or any skill not listed above. It links `mattpocock-skills` only, not `agent-skills`: it takes no general architecture collection. Its prompt wins over a skill that would run `az` or edit a file.

## Overlaps between the plugins

| mattpocock | addyosmani | Used | Why |
| --- | --- | --- | --- |
| `grill-me` | `interview-me` | `grill-me` | Same idea; `grill-with-docs` also keeps the glossary and ADRs |
| `to-spec` | `spec-driven-development` | `to-spec` | Publishes to GitHub Issues, which the whole pipeline runs on |
| `tdd` | `test-driven-development` | `tdd` | Driven by `implement` and `implement-spec` |
| `implement` | `incremental-implementation` | `implement` | Works straight from the tickets |
| `code-review` | `code-review-and-quality` | `code-review` | Checks against the spec, not only standards |

Some skills load automatically when a task looks like a fit. Without the never lists, two overlapping skills could fire on the same task and give two different answers.

## Adding a skill

1. **A convention of one project:** add it to that repo's `.claude/skills/<name>/SKILL.md`. Nothing else to do: workers pick it up.
2. **A skill from one of the skill sources:** add it to the right bot's allowed list in `bots/<bot>/SOUL.md`, and to this file. If it overlaps one already in use, add the loser to the never list.
3. **A new plugin:** add `plugin@marketplace` to `SKILL_PLUGINS` in `config.env`, add its marketplace to `SKILL_MARKETPLACES` as `name=owner/repo` unless Claude Code already knows it, run `./scripts/install.sh` (it installs the plugin), and enable it in the template's `.claude/settings.json` for projects that should use it. Link `~/orca-skills/<plugin>` on the bots that need it.

After changing a prompt: `./scripts/render-souls.sh` and paste it into the bot. Commit it as `feat` or `fix` with the bot's name as the scope (`fix(coder): ...`); release-please writes the changelog from that title, and `install.sh` names every bot whose prompt changed.

## Names

In normal Claude Code sessions, plugin skills can appear with a prefix, like `/mattpocock-skills:to-spec`. The mirrored copies the bots read have no prefix. If a worker can't find a skill by its short name, use the prefixed one.
