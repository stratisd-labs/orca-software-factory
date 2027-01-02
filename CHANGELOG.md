# Changelog

All notable changes, newest first. From 1.1.0 on, [release-please](https://github.com/googleapis/release-please) writes this file from the conventional commit titles when a release PR is merged: do not edit it by hand. A change to a bot's prompt is a `feat` or a `fix` with the bot's name as its commit scope (`fix(coder): ...`), so a change in how a bot behaves stays traceable here. Versions up to 1.0.0 were written by hand, in the [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) format.

## [1.3.0](https://github.com/stratisd-labs/orca-software-factory/compare/v1.2.0...v1.3.0) (2027-01-02)


### Features

* **coder:** open supervised pull requests as drafts ([47fda2e](https://github.com/stratisd-labs/orca-software-factory/commit/47fda2ec4e4162337c1d077eec0abac255b0e45b))
* **coder:** open supervised pull requests as drafts ([1b3d497](https://github.com/stratisd-labs/orca-software-factory/commit/1b3d497a9968c9634f17482ea57689684437bf8e))


### Documentation

* say supervised pull requests open as drafts ([8a82b51](https://github.com/stratisd-labs/orca-software-factory/commit/8a82b51c5a7531350b2d6ce37c2cc46f2a00923a))

## [1.2.0](https://github.com/stratisd-labs/orca-software-factory/compare/v1.1.0...v1.2.0) (2027-01-01)


### Features

* **coder:** merge in independent mode and stack slice prs in supervised mode ([1224f19](https://github.com/stratisd-labs/orca-software-factory/commit/1224f190617c145131d9e7e9782178c4e32bfb86)), refs [#69](https://github.com/stratisd-labs/orca-software-factory/issues/69)
* independent and supervised pr modes ([110c5ea](https://github.com/stratisd-labs/orca-software-factory/commit/110c5eaaa5fd9b9371751fddc832f6a6e99196b1))
* **planner:** ask for the pr mode and slice supervised specs ([68658d5](https://github.com/stratisd-labs/orca-software-factory/commit/68658d54b5ae70600e67fa978a1db7837593415c)), refs [#68](https://github.com/stratisd-labs/orca-software-factory/issues/68)
* **reviewer:** review the pr in independent mode and each slice in supervised mode ([36488fa](https://github.com/stratisd-labs/orca-software-factory/commit/36488fae258b74b8bfd39b8675565a18cd9ebf8c)), refs [#70](https://github.com/stratisd-labs/orca-software-factory/issues/70)


### Bug fixes

* **coder:** close the spec only from the last repo's pr ([832f99c](https://github.com/stratisd-labs/orca-software-factory/commit/832f99cad7395b97e49903e0b5383c7ab8a404c0))
* **coder:** close the spec only from the last repo's pr in independent mode ([0b42128](https://github.com/stratisd-labs/orca-software-factory/commit/0b421288445ac3e6095a2c1335365e08baaa2614)), refs [#79](https://github.com/stratisd-labs/orca-software-factory/issues/79)
* **coder:** judge both reviews separately and end the turn after a pr hand-off ([0abfad8](https://github.com/stratisd-labs/orca-software-factory/commit/0abfad8323bf41ca91e4d93998d58d54f8e414c6)), refs [#69](https://github.com/stratisd-labs/orca-software-factory/issues/69)
* **reviewer:** start the pr review with a line naming the reviewer and the commit ([4fb8127](https://github.com/stratisd-labs/orca-software-factory/commit/4fb8127f3c4258245a5f139338f8780222621230)), refs [#70](https://github.com/stratisd-labs/orca-software-factory/issues/70)


### Documentation

* bring the pr mode docs up to date with the review fixes ([2fdc7a1](https://github.com/stratisd-labs/orca-software-factory/commit/2fdc7a1c5b370ac0467f5c153ddd42095a364db5)), refs [#71](https://github.com/stratisd-labs/orca-software-factory/issues/71)
* describe the independent and supervised pr modes ([89fa89d](https://github.com/stratisd-labs/orca-software-factory/commit/89fa89df649c01a702f4d7a78d1e90f2fd5e8862)), refs [#71](https://github.com/stratisd-labs/orca-software-factory/issues/71)
* say only the last repo closes the spec in both pr modes ([e6ed9d2](https://github.com/stratisd-labs/orca-software-factory/commit/e6ed9d21088f35b02ec99077a0bd851580404f11)), refs [#79](https://github.com/stratisd-labs/orca-software-factory/issues/79)

## [1.1.0](https://github.com/stratisd-labs/orca-software-factory/compare/v1.0.0...v1.1.0) (2026-12-22)


### Features

* **coder:** write conventional commits where the repo asks ([cdf0076](https://github.com/stratisd-labs/orca-software-factory/commit/cdf0076ff0600329606bca61fbf7169ff55c4e7c))
* **designer:** write conventional commits where the repo asks ([8f9d149](https://github.com/stratisd-labs/orca-software-factory/commit/8f9d1492c5ee4d0385fbc5a845c8ef5bff54d64b))
* move the bots to the 5.6 models ([5ec7a0d](https://github.com/stratisd-labs/orca-software-factory/commit/5ec7a0dc3391a503ae19e961b13727f556e4a6be))
* **release:** release-please and commitlint for every commit ([39cd85a](https://github.com/stratisd-labs/orca-software-factory/commit/39cd85a817e85fe15f73de6bfb539fa7a47f7a1a))
* **release:** release-please and conventional commits ([7d55fee](https://github.com/stratisd-labs/orca-software-factory/commit/7d55fee4a1431eb3adf85f969edb358a9bf770d6))
* **reviewer:** fail non-conventional commits where the repo asks ([155a52f](https://github.com/stratisd-labs/orca-software-factory/commit/155a52fa3e63770759a8fc472b16f9f2a87232c7))


### Bug fixes

* **coder:** pin commitlint to version 21 like CI ([eb405e3](https://github.com/stratisd-labs/orca-software-factory/commit/eb405e3f7bfcc50636639719ba22ec8b2421fb56))
* **coder:** run commitlint and make prompt changes feat or fix ([5ff8f96](https://github.com/stratisd-labs/orca-software-factory/commit/5ff8f9645f91e11f821c6add51cfae7a9618a263))
* **designer:** pin commitlint to version 21 like CI ([ae117b9](https://github.com/stratisd-labs/orca-software-factory/commit/ae117b99510449424329b702c985bfa576e47757))
* **designer:** run commitlint before pushing where the repo has one ([fefcab3](https://github.com/stratisd-labs/orca-software-factory/commit/fefcab3cac32af63d65abbd537cc12eefe1dbcb4))
* **release:** keep the tag as v&lt;version&gt; ([60d1acd](https://github.com/stratisd-labs/orca-software-factory/commit/60d1acd99a54cdbb5e5f22234d2b8b94c178847b))
* **reviewer:** pin commitlint to version 21 like CI ([d902b3f](https://github.com/stratisd-labs/orca-software-factory/commit/d902b3fd3f3c91f601ffb361202ddbd9f67541fd))
* **reviewer:** run commitlint on the branch where the repo has a config ([b2bdf29](https://github.com/stratisd-labs/orca-software-factory/commit/b2bdf2999e5d3c2fe13646d879a717e795acfc0d))


### Documentation

* list the release and commit files in the README tree ([30b668b](https://github.com/stratisd-labs/orca-software-factory/commit/30b668b5f7ee3e13af92e0359abb91a670f1300b))
* prompt changes are feat or fix, and the new check is listed ([d141fd8](https://github.com/stratisd-labs/orca-software-factory/commit/d141fd81c5c448868d8c50a8712f6de50611e9df))

## [1.0.0] - 2026-12-13

First release with the Designer bot, the design backends, an `install.sh` that sets up Orca, per-bot MCP servers and the Claude workflows for GitHub. Not yet tested: a real Claude design run.

### Fixed

- `install.sh` runs its `claude plugin` commands without `CLAUDE_CONFIG_DIR`, so plugins always land in `~/.claude`, the folder it checks and the sync jobs read, even from a terminal opened inside Orca. It prints one line when it ignores the variable.
- `install.sh` makes those commands fetch GitHub over HTTPS (through the environment of those commands only, so your Git config is untouched), so a network that blocks SSH port 22 no longer stops the plugin download.
- Windows guide and both troubleshooting sections: run the plugin commands outside Orca or clear `CLAUDE_CONFIG_DIR`, and an entry for SSH timeouts with the HTTPS fix.

### Added

- `install.sh` sets up Orca for the bots that already exist (spec #28, ticket #35): it adds each mirrored skill folder as an Orca project (skipping ones already added, never the parent folder), sets each bot's model from the new `model_id` line in `bots/<bot>/bot.yaml`, renders the prompts and names each bot whose prompt differs from the one you last confirmed pasting, on every run, with the list also written to `~/.local/state/orca-software-factory/prompts/prompts-to-paste.log`. After pasting, `install.sh --prompts-pasted` records the prompts as pasted, keeps the one before as `<bot>.md.previous` and clears the log. Its warning when `render-souls.sh` fails now shows that script's last line. It does not write prompts into Orca: Orca's command line has no command for it, and writing a `SOUL.md` into a bot's folder was not tested on a real bot, so you still paste the prompt. Bots not created yet are skipped and named; without Orca's command line the script warns, lists the manual steps and carries on. The README order is now: run `install.sh`, create the bots, run it again, link the skill folders. The model is set on every run because Orca can't report a bot's current model.
- The Designer bot (spec #28, ticket #30): `bots/designer/` (Claude Code, Opus 5.5) sits between the Planner and the Coder for specs with a UI ticket. Its prompt creates `spec-<issue>` (in the UI repo for multi-repo projects), writes or extracts and lints `DESIGN.md`, makes a Modern Web Guidance lookup a required numbered step with the guide IDs in its report, designs the screens in Stitch when a key is configured or as a clickable HTML prototype in a design folder otherwise, commits, posts screenshots and asks "Approve the design, or what should change?", revises until you approve, then comments "Designer: design ready at <sha>" and posts "@Coder implement spec #N (size S/M/L)". It never writes production code. It links `demolab`, `modern-web-guidance` and `stitch-skills` only. README, Windows guide, models, skills, architecture and troubleshooting cover it. The Planner does not forward to it yet (ticket #31). Create the Designer in Orca, paste `out/designer/SOUL.md` and link its three skill projects.
- Claude workflows for GitHub (spec #38, ticket #39), adapted from pandesmos-backend: `.github/workflows/claude-code-review.yml` (on-demand pull request review through the account in the `CLAUDE_GITHUB_USER` variable: review request, assignment or `@<account> review`) and `.github/workflows/claude.yml` (answers @-mentions, assignments and the `claude` label, and can push fixes). Nothing .NET is left: the review prompt loads this repo's rules (README, architecture overview, the changelog rule, the bots' prompts and settings) and the general agent may only run the factory's checks and read-only git and `gh` commands. Hardened for a public repo: every comment, review and new-issue trigger requires an owner, member or collaborator, and so does the author of the issue or PR the agent would read, on every path including the label and assignment (pandesmos-backend leaves that to the action), fork PRs are refused before checkout, and secrets are only named. Both stay inert until `CLAUDE_GITHUB_USER` and a token secret are set (README, "Claude on GitHub"). `tests/workflows.test.sh` guards these rules and runs in CI with actionlint.
- `install.sh` registers each bot's MCP servers through Orca's per-bot tools (spec #28, ticket #33), from the new `BOT_MCP_SERVERS` setting (`bot|name|command` lines, pre-filled with Chrome DevTools for the Reviewer and Stitch for the Designer). A server already registered unchanged is skipped, one whose command changed is replaced, a bot that isn't created yet is named with a reminder to run `install.sh` again, and Stitch is registered only when `STITCH_API_KEY` is set. The key is never printed, even in an error. Without Orca's command line, or with Orca not running, the script warns and prints the commands to run by hand. The Windows guide has the same commands. Tests use a stubbed `orca` and never touch the real Orca.
- The Designer's skills (spec #28, ticket #29): `install.sh` and the Windows guide install, update and mirror Google's `demolab` and `modern-web-guidance` plugins like the existing two (their marketplaces are in `SKILL_MARKETPLACES` in the example config). Stitch's design skills are not a Claude Code plugin, so the new `SKILL_GIT_SOURCES` setting (and `-GitSource` on `orca-skill-sync.ps1`, `GIT_SOURCE` on the macOS script) keeps a shallow `git` clone of the public repository current and mirrors its skills; the short commit id is the version. New optional `STITCH_API_KEY` setting, git-ignored and never printed (`install.sh` only says whether it is set). `install.sh` warns when Node.js 22 or newer is missing, because the Designer's Modern Web Guidance and `DESIGN.md` lint commands need it. If your `config.env` predates this, copy the new lines from `config.example.env`. Skill folders inside a hidden (dot) folder are now skipped on Windows too, like on macOS. The Designer bot itself comes in the next tickets.
- CI (`.github/workflows/ci.yml`): the PowerShell tests on a Windows runner under Windows PowerShell 5.1 and PowerShell 7, and shellcheck, a zsh syntax check, `install.sh --help` and a prompt render on a macOS runner.
- Windows support, not yet tested on Windows: `scripts/orca-skill-sync.ps1` and `scripts/orca-worktree-setup.ps1` (Windows PowerShell 5.1 and 7), a click-through guide in `docs/windows-setup.md` with Task Scheduler for the hourly sync, Windows entries in `docs/troubleshooting.md`, and tests under `tests/`. The prompts are unchanged. factory-repo-template gets `scripts/bootstrap.ps1` and `scripts/worktree-setup.ps1` to match.
- README note on what keeps working on macOS if you delete your clone of the factory.

### Changed

- Planner prompt: the forward question names the bot the spec goes to (spec #50, ticket #51). **Re-render and paste the Planner's prompt** (`./scripts/render-souls.sh`, or `./scripts/install.sh` names it). A spec with any `frontend: true` ticket now asks "Forward to the Designer now, or leave it as a ticket?"; any other spec still asks "Forward to the coder now, or leave it as a ticket?". It still asks every time, "leave it" still stops, and the routing comments and posts are unchanged. The README diagram and ARCHITECTURE.md quote the question the same way, and the prompt test covers both wordings.
- README "How it works" rewritten to match the current flow and ARCHITECTURE.md (spec #47, ticket #48), documentation only: no prompt changed, so nothing to re-paste. The diagram shows both paths (through the Designer for a spec with a `frontend: true` ticket, straight to the Coder otherwise), the Designer has its own numbered step in order, the Coder step covers continuing on the Designer's branch and listing guide IDs, the Reviewer step says it runs the tests related to the change and fails UI work without guide IDs, the separate "fourth bot" paragraph is gone, and a line links to Claude on GitHub. ARCHITECTURE.md now names the design backends and the related-tests rule, like the README. A new doc test fails if the section leaves out any of the four bots or the "design ready" hand-off, or if it and ARCHITECTURE.md drift apart on those points.
- Setup, update and uninstall docs brought in step with the Designer (spec #43, ticket #44), documentation only: no prompt changed, so there is nothing to re-paste. The README and the Windows guide now list the requirements (`git`, Node.js 22 or newer and Chrome for the MCP servers and the Designer's commands, the optional Stitch key and Claude account), the four plugins plus Stitch's skills as five skill folders, one list of what `install.sh` does and the three steps you do by hand (create the bots, paste the prompts, link the skill folders), that `install.sh` sets each bot's model on macOS (the Windows guide keeps the manual `orca bot set` command), the full uninstall list (all five projects, the two MCP servers, the Stitch download), and the design backend order documented once in the README and linked from the Windows guide. A new doc test fails when a skill folder named in a bot's `bot.yaml` or in the config is missing from the setup or uninstall steps, when a bot's row in the README or guide tables differs from its `bot.yaml`, or when a doc says "two plugins", "both projects" or "three bots" again.
- Claude design as a Designer backend (spec #28, ticket #32). **Re-render and paste the Designer's prompt** (`./scripts/render-souls.sh`, or `./scripts/install.sh` names it). The Designer now tries its design backends in the order of the new `DESIGN_BACKENDS` setting in `config.env` (default `stitch claude-design prototype`; allowed `stitch`, `claude-design`, `prototype`, with `prototype` last, added if missing): it skips Stitch without a key, skips a Claude design when it can't reach Claude's design artifacts or take screenshots, and always falls back to the HTML prototype. Its report says which backend it used and why each earlier one was skipped. A Claude design is built from the design system the project's `CLAUDE.md` names, else the account's default; the Designer commits screenshots of each screen and the design's link (`claude-design.md`) in the design folder, keeps `DESIGN.md` consistent with the design system, and puts the link and screenshots in the approval message. `render-souls.sh` fills the new `{{DESIGN_BACKEND_ORDER}}` placeholder in the Designer's prompt from the setting (a `config.env` without it gets the default) and stops on an unknown, repeated or misplaced value. On Windows, replace that placeholder by hand (the guide has the text). The README and the Windows guide explain the setting and how to check that the Designer can reach Claude designs. Nothing changes for the other bots.
- Prompts route UI specs through the Designer (spec #28, ticket #31). **Re-render and paste the Planner, Coder and Reviewer prompts** (`./scripts/render-souls.sh`, or `./scripts/install.sh` names them). Planner: a spec with any `frontend: true` ticket is forwarded with "Planner: forwarded to Designer" and "@Designer design spec #<issue> (size <S/M/L>)"; other specs go to the Coder as before, and it still always asks "forward or leave". Coder: a branch that has a "Designer: design ready at <sha>" comment is continued instead of stopping to ask; before any `frontend: true` ticket it looks up Modern Web Guidance and lists the guide IDs in its hand-off. Reviewer: for UI changes it fails a hand-off or design-ready comment with no guide IDs, checks the code against the listed guides, opens each changed screen in Chrome DevTools to compare it with the design and `DESIGN.md` and check the console and performance, and posts screenshots; a Playwright video only when the spec asks. The Coder and the Reviewer now link `modern-web-guidance` in Orca. Nothing changes for a spec with no UI ticket.
- Clearer Orca setup in the README and the Windows guide, with the same steps in the same order: a new step adds `~/orca-skills/mattpocock-skills` and `agent-skills` to Orca as two separate projects (not the parent folder; no Setup Script, no room, never edited), then each bot gets four numbered steps (create, agent and model, prompt, link skill projects) with a warning not to link `agent-skills` to the Planner. The skills check now lists what each bot should report and says that slash-command-only skills (`to-spec`, `to-tickets`, `grill-with-docs`, `grill-me`, `implement`, `implement-spec`) show as linked but not startable, which is expected. The docs no longer say the hourly job keeps plugins on their latest versions: it copies the installed version, and re-running `install.sh` (macOS) or the Updating steps (Windows) fetch new ones. Both uninstall sections say to unlink and remove the skill projects first, and the Windows checklist has two new items.
- Reviewer prompt: it builds, lints and typechecks the branch but runs only the tests related to the diff (tests of the changed code and of code that directly uses it), not the full suite on every review, in both modes. It runs the full suite only when the diff changes shared test setup or fixtures, build or test config, or dependencies, and says why. With a check script that only runs everything, it runs the script's build, lint and typecheck steps and the related tests through the project's own runner. Both report formats list the tests run and why. Re-render the prompts and paste the Reviewer's new `SOUL.md` into Orca.
- `install.sh` is now the update command: every run refreshes the plugins' marketplaces, installs missing plugins and updates installed ones (reporting installed, updated from X to Y, already up to date, or update failed and the version kept), mirrors the newest version into the bots' skill folders in the same run, and stops the sync jobs of plugins removed from `SKILL_PLUGINS`. A failed update only warns. It never answers a confirmation prompt: that counts as a failed update. The Windows guide's Updating section has the same steps as manual commands.
- `install.sh` installs the skill plugins itself, at user scope, and leaves them enabled, instead of needing a project bootstrapped from factory-repo-template first. It requires Claude Code and stops before changing anything without it. New `SKILL_MARKETPLACES` setting in `config.env` (pre-filled for the addyosmani marketplace). `--uninstall` is unchanged.
- The Windows guide's plugin step is the `claude plugin marketplace add` and `claude plugin install ... --scope user` commands, with how to check them. README and troubleshooting no longer require a bootstrapped project.
- CI runs `tests/install.test.sh` (stubbed `claude`, temporary home) in the macOS job and shellchecks the test scripts.
- Windows guide and troubleshooting: Git for Windows with Git Bash is a prerequisite, because the agents run `scripts/check.sh` through it.
- The bots' `bot.yaml` files say the bot runs on your own computer, Mac or Windows, instead of "Local Mac". `ARCHITECTURE.md` lists the Windows scripts next to the macOS ones.

## [0.1.0] - 2026-12-03

First version.

### Added

- **Planner** (Opus 5.5): reads the repo's `CLAUDE.md`, `GLOSSARY.md` and ADRs; grills the user; publishes the spec and tickets with `to-spec` and `to-tickets`, following the repo's issue templates; labels size (S/M/L) and frontend; always asks whether to forward or leave it as a ticket.
- **Coder** (Sonnet 5.5): refuses to start if branch `spec-<N>` exists, and asks whether to resume; builds with `implement` (S/M) or `implement-spec` (L); runs only affected tests; hands the branch to the Reviewer before any PR; one fix round; opens the PR after approval and posts a `Timing:` summary.
- **Reviewer** (Opus 5.5): mode 1 reviews the Coder's branch locally against the spec, with a Playwright video for UI changes; mode 2 reviews any PR and submits only the verdict the user picks.
- State on the spec issue: every step leaves a comment, so bots resume after a crash.
- Projects with several repos: one room per project, the spec in the lead repo, one repo per hand-off.
- Allowed and never-used skill lists for each bot, across mattpocock/skills and addyosmani/agent-skills.
- `scripts/install.sh`, `scripts/render-souls.sh`, `scripts/orca-skill-sync.sh`, `scripts/orca-worktree-setup.sh`.

[1.0.0]: https://github.com/stratisd-labs/orca-software-factory/releases/tag/v1.0.0
