# Changelog

Every change to a bot's prompt goes here, so a change in how a bot behaves can be traced to the edit that caused it. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

After changing a prompt: run `./scripts/render-souls.sh`, paste the bot's new `SOUL.md` into Orca, then add an entry below.

## [Unreleased]

### Fixed

- `install.sh` runs its `claude plugin` commands without `CLAUDE_CONFIG_DIR`, so plugins always land in `~/.claude`, the folder it checks and the sync jobs read, even from a terminal opened inside Orca. It prints one line when it ignores the variable.
- `install.sh` makes those commands fetch GitHub over HTTPS (through the environment of those commands only, so your Git config is untouched), so a network that blocks SSH port 22 no longer stops the plugin download.
- Windows guide and both troubleshooting sections: run the plugin commands outside Orca or clear `CLAUDE_CONFIG_DIR`, and an entry for SSH timeouts with the HTTPS fix.

### Added

- Claude workflows for GitHub (spec #38, ticket #39), adapted from pandesmos-backend: `.github/workflows/claude-code-review.yml` (on-demand pull request review through the account in the `CLAUDE_GITHUB_USER` variable: review request, assignment or `@<account> review`) and `.github/workflows/claude.yml` (answers @-mentions, assignments and the `claude` label, and can push fixes). Nothing .NET is left: the review prompt loads this repo's rules (README, architecture overview, the changelog rule, the bots' prompts and settings) and the general agent may only run the factory's checks and read-only git and `gh` commands. Hardened for a public repo: every comment, review and new-issue trigger requires an owner, member or collaborator, and so does the author of the issue or PR the agent would read, on every path including the label and assignment (pandesmos-backend leaves that to the action), fork PRs are refused before checkout, and secrets are only named. Both stay inert until `CLAUDE_GITHUB_USER` and a token secret are set (README, "Claude on GitHub"). `tests/workflows.test.sh` guards these rules and runs in CI with actionlint.
- `install.sh` registers each bot's MCP servers through Orca's per-bot tools (spec #28, ticket #33), from the new `BOT_MCP_SERVERS` setting (`bot|name|command` lines, pre-filled with Chrome DevTools for the Reviewer and Stitch for the Designer). A server already registered unchanged is skipped, one whose command changed is replaced, a bot that isn't created yet is named with a reminder to run `install.sh` again, and Stitch is registered only when `STITCH_API_KEY` is set. The key is never printed, even in an error. Without Orca's command line, or with Orca not running, the script warns and prints the commands to run by hand. The Windows guide has the same commands. Tests use a stubbed `orca` and never touch the real Orca.
- The Designer's skills (spec #28, ticket #29): `install.sh` and the Windows guide install, update and mirror Google's `demolab` and `modern-web-guidance` plugins like the existing two (their marketplaces are in `SKILL_MARKETPLACES` in the example config). Stitch's design skills are not a Claude Code plugin, so the new `SKILL_GIT_SOURCES` setting (and `-GitSource` on `orca-skill-sync.ps1`, `GIT_SOURCE` on the macOS script) keeps a shallow `git` clone of the public repository current and mirrors its skills; the short commit id is the version. New optional `STITCH_API_KEY` setting, git-ignored and never printed (`install.sh` only says whether it is set). `install.sh` warns when Node.js 22 or newer is missing, because the Designer's Modern Web Guidance and `DESIGN.md` lint commands need it. If your `config.env` predates this, copy the new lines from `config.example.env`. Skill folders inside a hidden (dot) folder are now skipped on Windows too, like on macOS. The Designer bot itself comes in the next tickets.
- CI (`.github/workflows/ci.yml`): the PowerShell tests on a Windows runner under Windows PowerShell 5.1 and PowerShell 7, and shellcheck, a zsh syntax check, `install.sh --help` and a prompt render on a macOS runner.
- Windows support, not yet tested on Windows: `scripts/orca-skill-sync.ps1` and `scripts/orca-worktree-setup.ps1` (Windows PowerShell 5.1 and 7), a click-through guide in `docs/windows-setup.md` with Task Scheduler for the hourly sync, Windows entries in `docs/troubleshooting.md`, and tests under `tests/`. The prompts are unchanged. factory-repo-template gets `scripts/bootstrap.ps1` and `scripts/worktree-setup.ps1` to match.
- README note on what keeps working on macOS if you delete your clone of the factory.

### Changed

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
