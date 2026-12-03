# Changelog

Every change to a bot's prompt goes here, so a change in how a bot behaves can be traced to the edit that caused it. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

After changing a prompt: run `./scripts/render-souls.sh`, paste the bot's new `SOUL.md` into Orca, then add an entry below.

## [Unreleased]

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
