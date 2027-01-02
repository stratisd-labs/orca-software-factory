# Orca Software Factory

Five Claude Code bots in [Orca](https://orca.dev). Four take a feature from idea to pull request: a **Planner** that grills you and writes the spec, a **Designer** that designs the screens when the spec has UI, a **Coder** that builds it on a branch, and a **Reviewer** that checks the branch before any PR exists. The fifth, the [**Architect**](#the-architect), is optional: it advises on architecture and never builds.

This repo is the factory itself: the bots' prompts, their model choices, and the scripts that keep their skills and worktrees ready. You clone it once per machine. Projects the factory works on start from [factory-repo-template](https://github.com/stratisd-labs/factory-repo-template).

## How it works

```plaintext
                  Architect   optional, while planning, and only if you say yes:
                     ▲ │      it gives options, you choose, it never builds
                     │ ▼
You ──@Planner──▶ Planner ──spec + tickets──▶ GitHub Issues
                     │
          "Forward to the Designer (UI ticket) or the coder in
           independent or supervised mode, or leave it as a ticket?"
                     │ forward
          ┌──────────┴───────────────────────────┐
          │ a ticket is frontend: true           │ no UI ticket
          ▼                                      │
      Designer ── you approve the design         │
          │   "Designer: design ready at <sha>"  │
          └──────────────┬───────────────────────┘
                         ▼
                  Coder ──branch spec-<issue>──▶ Reviewer
                     ▲                              │
                     └──── one fix round ───────────┤
                                                    │ APPROVED
                     ┌──────────────────────────────┴───────────┐
                     │ independent                              │ supervised (per slice)
                     ▼                                          ▼
        Coder opens the PR ──▶ CI, Claude review,     Coder opens the slice's PR on the
                               Reviewer's review      previous one, builds the next slice
                     │ merge gate passes                        │ last PR open
                     ▼                                          ▼
               Coder merges                           you review and merge, bottom first
```

1. **Planner** reads the repo's `CLAUDE.md`, `GLOSSARY.md` and ADRs, grills you one question at a time, then publishes a spec and tickets using the repo's issue templates. It labels the spec size (S/M/L) and always asks before handing off, offering the two [PR modes](#pr-modes). A spec with any `frontend: true` ticket goes to the Designer; any other spec goes straight to the Coder. When a spec needs an architecture decision (a new service, database, environment, hosting change or real cost), it first asks whether you want the [Architect](#the-architect)'s advice.
2. **Designer** (only for a spec with a UI ticket) creates branch `spec-<issue>`, writes or updates `DESIGN.md` and lints it, looks up Modern Web Guidance, and designs the screens with the first backend that is available, in the order of `DESIGN_BACKENDS` (Stitch, a Claude design, or a clickable HTML prototype; see [the design backends](#the-designers-design-backends)). It posts the screenshots and asks "Approve the design, or what should change?". Only after you approve it comments "Designer: design ready at <sha>" and hands to the Coder. It never writes production code.
3. **Coder** checks nobody else owns the spec (it continues on the Designer's branch when that branch has the "design ready" comment), builds on branch `spec-<issue>`, runs only the tests it affects, looks up Modern Web Guidance before each UI ticket and lists the guide IDs, and hands the branch to the Reviewer. No PR yet.
4. **Reviewer** checks out the branch, builds it and runs the tests related to the change (the full suite only when shared test setup, build config or dependencies changed), and reviews it against the spec. For UI changes it fails a hand-off that lists no guide IDs, opens each changed screen in Chrome DevTools, compares it with the approved design and `DESIGN.md`, checks the console and performance, and posts screenshots (a Playwright video only when the spec asks). One fix round, then it approves or blocks and tags you.
5. On approval the **Coder** opens the PR. What happens next depends on the [PR mode](#pr-modes): in independent mode the Coder merges it once the merge gate passes; in supervised mode you review and merge a stack of small PRs.

Every step leaves a comment on the spec issue, so the issue is the record of where a task stands. Bots read it to resume after a crash, and the Coder posts a timing summary from those timestamps when its flow ends: after the merge, at "ready to merge", or after the last slice PR. The repo can also run Claude on its issues and pull requests; see [Claude on GitHub](#claude-on-github-optional).

The Reviewer has a second mode: give it any PR link and it reviews someone else's work, shows you the evidence, and submits the review only after you choose approve, request changes or comment.

Why it's built this way, and how it fails, is in [ARCHITECTURE.md](ARCHITECTURE.md).

## The Architect

An adviser for architecture questions, from cloud and costs to how the code is split. It never writes production code, opens a PR or changes anything in a cloud.

- **When it joins.** Only when you ask it in a room, or when the Planner asks and you say yes. A spec with no such decision isn't slowed down.
- **What you get.** It reads the project's `CLAUDE.md`, glossary, decision records, skills and infrastructure code first, and fits its advice to them and to the project's size. You get two or three options with pros and cons, a rough monthly cost, risks, how hard each is to undo, and one recommendation; a small question gets a short answer. Your project's rules win. Anything beyond the question goes in a separate "Could be better" list, and nothing on it starts by itself.
- **After you choose.** It says whether the choice needs a decision record, a skill, both or nothing, and only proposes the text. Advice for a spec goes back to the Planner, which writes the choice into the spec. Text you approve becomes part of a ticket, so the Coder adds it through the usual review.
- **Live Azure.** It may read with your own Azure sign-in, only after a check shows that the hook blocking Azure changes is active, and only for a subscription you agree to. Otherwise it works from the code and what you paste. Every change is a plan that you run, and it runs no script or SDK code against Azure.
- **What holds it to that.** A hook, the Azure server's `--read-only` start and the prompt, each with [limits](#what-the-hook-can-and-cant-stop). The only hard ceiling is what your Azure identity may do.

### Set up the Architect

1. Create the bot in Orca, link `mattpocock-skills` to it and paste its prompt, as for every bot ([step 5](#5-create-the-bots-in-orca)).
2. Run `./scripts/install.sh` again once the bot exists: it installs the `BOT_PLUGINS` plugins for it (on Windows, [this script](docs/windows-setup.md#one-bots-own-plugins)). Start a new chat.
3. For live Azure, install [Node.js](https://nodejs.org) and the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), and sign in (below). Without these it still advises, from your code and what you paste.
4. Ask it in its chat to run `bash ~/bin/check-bot-cloud.sh steps` and follow what that prints. With the Azure CLI installed, expect `RESULT: PASS`.

To have it suggest your own shared skills, see [Adding a shared skill repo](docs/skills.md#adding-a-shared-skill-repo).

### Your Azure sign-in

The Architect has no Azure account of its own. It runs on your computer as you, so `az` and the Azure server act as whatever you are signed in as (`az login`). It never runs `az login` or `az account set`. Whatever your account may do, the bot's tools can technically do too, so look at your role before you sign in: with Contributor or Owner, the guards below are all that stands between the bot and a change.

### What the hook can and can't stop

The hook comes with the [azure plugin](https://github.com/stratisd-labs/cloud-agent-skills). It is a guard, not a sandbox.

- **It stops** commands in the bot's Bash tool that change Azure or print secrets: `az`, `az rest`, `azd`, Terraform and Azure PowerShell.
- **It needs Node.js.** Without it nothing is blocked.
- **It doesn't see** inside a script or an SDK call, other tools (such as a PowerShell tool), or the Azure server's tools.
- **The Azure server** is started with `--read-only`, so it refuses changes. It can still return some secrets, such as app settings, and it reads whichever subscription it is given, or your default one.

So which subscription is read, no secrets, and no scripts rest on the Architect's prompt. A prompt is an instruction, not a lock.

### Move to a read-only identity

These steps leave the bot a sign-in that Azure refuses changes for. That holds only as far as they go: any other sign-in with write access that stays on this computer (a key or certificate file, environment variables, an editor, another tool) can still be used by what the bot runs. The commands below are for macOS; for Windows see the [Windows guide](docs/windows-setup.md#the-architects-azure-sign-in).

1. **Make the identity** (you need the right to assign roles). Give it **Reader**, scoped as narrowly as the work allows, and **Cost Management Reader** if it should look at costs. Never Contributor or Owner. A second user account works; so does a service principal:

   ```bash
   az ad sp create-for-rbac --name architect-reader --role Reader --scopes /subscriptions/<subscription-id>
   az role assignment create --assignee <appId> --role "Cost Management Reader" --scope /subscriptions/<subscription-id>
   ```

   The first command prints `appId`, `password` and `tenant`. Keep the password out of chats and repos. While still signed in as yourself, check that the identity has only the roles you meant:

   ```bash
   az role assignment list --assignee <appId> --all --subscription <subscription-id> -o table
   ```

2. **Sign out of everything, then sign in as that identity.** `az account clear` removes every account from the Azure CLI (`az logout` removes only the current one). The Azure Developer CLI and Azure PowerShell keep sign-ins of their own, so sign those out too if you use them:

   ```bash
   az account clear
   azd auth logout
   pwsh -Command 'Clear-AzContext -Scope CurrentUser -Force'
   ```

   Then sign in: `az login` for a user account, or for a service principal, with the password read at a hidden prompt so that it stays out of your shell history:

   ```bash
   printf 'Password: '; read -rs PW; echo
   az login --service-principal --username <appId> --password="$PW" --tenant <tenant>
   unset PW
   ```

   Your own terminals then have the same read-only access.

   **Or keep your own sign-ins** and give the bot its own Azure CLI folder: skip the sign-out commands and run the sign-in with `AZURE_CONFIG_DIR="$HOME/.azure-architect"` in front of `az login`. This is weaker: the bot still runs as you, and your own sign-ins stay on the disk it can reach. It has not been tried in a bot here.
3. **Hold the Azure server to the CLI's sign-in, on either route.** By default the server tries other sign-ins before the CLI's, such as environment variables, Visual Studio and VS Code. Add this to `~/.orca/bots/<the Architect's folder>/.claude/settings.local.json`, keeping what is already there:

   ```json
   "env": {
     "AZURE_TOKEN_CREDENTIALS": "AzureCliCredential"
   }
   ```

   If you gave the bot its own CLI folder, add `"AZURE_CONFIG_DIR": "/Users/<you>/.azure-architect"` inside the same `env` block. The setting is described in [Microsoft's authentication notes](https://github.com/microsoft/mcp/blob/main/docs/Authentication.md); it has not been tried in a bot here.
4. **Check.** Start a new chat and ask the Architect which account `az account show` names. It runs its hook check and asks you for a subscription first. The answer shows who it is signed in as, not what that identity may do: step 1's role list shows that.

## PR modes

You choose the mode when you forward a spec. The Planner recommends the project's default and records your choice on the spec issue.

| | independent | supervised |
| --- | --- | --- |
| Pull requests | One per repo | A stack: one per size S sub-ticket (a "slice") |
| Reviews | Local, then on the PR: the Claude review and the Reviewer's GitHub review | Local, one slice at a time |
| Who merges | The Coder, once the merge gate passes | You, bottom first. The bots never merge |
| Good for | Small, routine specs you don't want to wait on | M and L specs that would make a PR too big to review |

**Set a project's default** with one line in its `CLAUDE.md` (in a multi-repo project, the lead repo's): `Default PR mode: independent` or `Default PR mode: supervised`. With no such line the default is supervised.

**Independent: the merge gate.** The Coder opens the PR with the Reviewer's account requested as reviewer, and merges it with its own account only when every check is green, the Reviewer has approved the head commit, and every Claude review comment, nits included, is fixed or answered with its thread resolved. The Claude review may post from the Reviewer's account, so the Reviewer's review starts with `Reviewer verdict for commit <sha>`, only an approval with that line counts as the Reviewer's, and the two reviews are judged separately. In a repo with no Claude review, the other two conditions decide. A request for changes from either review gets one fix round; a second one adds the `blocked` label to the PR, tags you and merges nothing. If the Coder's account can't merge (branch protection, missing rights), it says once that the PR is ready to merge, and stops. It also can't merge where the Coder and the Reviewer act as the same account (`GITHUB_ALT_OWNERS`), because an account can't approve its own PR.

**Supervised: the slice stack.** When you forward, the Planner cuts each ticket into size S sub-tickets, numbered in build order (1/4, 2/4). The Coder builds them in that order, each on branch `spec-<issue>-slice-<k>` on top of the one before. After the Reviewer approves a slice, its PR opens (based on the previous slice's branch, the first on `main`) and the Coder starts the next. Each PR closes its sub-ticket and says its place: "Slice 2 of 4, based on #N". You review and merge from the bottom. After each merge the next PR must target `main`: GitHub moves it only if the merged branch is deleted, so turn on "Automatically delete head branches" in the repo, or tell the Coder (`@Coder merged #N`) and it moves the base. Don't merge a PR that still targets a slice branch.

## Requirements

- macOS (the background jobs use launchd), or Windows 10 or 11 with the [Windows guide](docs/windows-setup.md) instead of `install.sh`. The Windows path has been tested on Windows.
- [Orca](https://orca.dev) with Bots enabled
- [Claude Code](https://code.claude.com), signed in
- [GitHub CLI](https://cli.github.com) signed in to every account the bots act as
- `git` (it downloads Stitch's skills)
- [Node.js](https://nodejs.org) 22 or newer and Google Chrome: the Designer's Modern Web Guidance and `DESIGN.md` lint commands need Node.js, so does the Architect's Azure hook (without it nothing is blocked), and the Reviewer's Chrome DevTools server needs both. `install.sh` only warns if Node.js is missing, so you can add them later
- Optional: the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), signed in, for the Architect to read live Azure; see [your Azure sign-in](#your-azure-sign-in)
- Optional: a Google Stitch API key (`STITCH_API_KEY` in `config.env`), and a Claude account that can make Claude designs; see [the Designer's design backends](#the-designers-design-backends)

No project has to exist first. `install.sh` installs the four skill plugins (`mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance`) itself, at user scope, so they stay enabled in your own Claude Code sessions too, and downloads the fifth skill source, Stitch's design skills (`stitch-skills`), which is not a plugin. Together they make the five skill folders in `~/orca-skills`.

## Setup

These steps are for macOS. On Windows, follow [docs/windows-setup.md](docs/windows-setup.md): the same steps with PowerShell scripts and Task Scheduler, and no bash script for you to run (the Architect runs its hook check in Git Bash).

### 1. Clone and configure

```bash
git clone https://github.com/stratisd-labs/orca-software-factory.git ~/orca-software-factory
cd ~/orca-software-factory
cp config.example.env config.env
```

Edit `config.env`: the GitHub accounts each bot acts as and when to use each one.

### 2. Install the scripts and skill sync

```bash
./scripts/install.sh
```

This:

- copies the scripts to `~/bin`, including `check-bot-cloud.sh`, which the Architect runs to confirm the Azure hook is active before it reads Azure
- stops if Claude Code isn't installed, before changing anything
- installs any skill plugin that is missing, at user scope (it adds each marketplace that isn't built in first, from `SKILL_MARKETPLACES` in `config.env`). The plugins stay enabled; plugins already installed are updated
- downloads the skills in `SKILL_GIT_SOURCES` (Stitch's design skills, which are not a Claude Code plugin) with a shallow `git` clone in `~/.cache/orca-skill-sync`, and updates it on every run
- starts an hourly launchd job per plugin and per git source that mirrors its skills into `~/orca-skills/<name>/.claude/skills`
- warns, without stopping, if Node.js 22 or newer isn't installed: the Designer's Modern Web Guidance and `DESIGN.md` lint commands need it, and the Architect's Azure hook blocks nothing without Node.js
- never prints `STITCH_API_KEY`, the optional Stitch key in `config.env`: it only says whether one is set
- sets up Orca for the bots that **already exist** there: it adds each of the five skill folders as a project, sets each bot's model from its `bots/<bot>/bot.yaml` (`model_id`), registers the bots' MCP servers, and renders the prompts and names each bot whose prompt changed since the last run (Orca's command line can't write a prompt, so you paste it). **It names a changed prompt on every run until you confirm it**: after pasting, run `./scripts/install.sh --prompts-pasted`, which records the pasted prompts (the script can't read what is in Orca, so it takes your word). The names are also listed in `~/.local/state/orca-software-factory/prompts/prompts-to-paste.log`, which the confirmation clears. Bots you haven't created yet are skipped and named. Without Orca's command line it warns, lists these steps for you to do by hand, and carries on
- gives one bot its own Claude Code plugins, from `BOT_PLUGINS` in `config.env`: the `Architect` gets the [cloud-agent-skills](https://github.com/stratisd-labs/cloud-agent-skills) `azure` and `environments` plugins (skills, the hook that blocks Azure changes, and the Microsoft Learn and Azure servers), installed for its folder only, so no other bot loads them. A bot you haven't created yet is skipped. A version older than the line asks for is reported: if your Claude Code pins the marketplace to an old tag, change the tag under `extraKnownMarketplaces` in `~/.claude/settings.json` and run `install.sh` again. If your `config.env` predates this, copy the `BOT_PLUGINS` line from `config.example.env` and add `cloud-agent-skills=stratisd-labs/cloud-agent-skills` to `SKILL_MARKETPLACES`. On Windows, [`orca-bot-plugins.ps1`](docs/windows-setup.md#one-bots-own-plugins) does the same

**That is everything `install.sh` does. You do three things by hand**, because Orca's command line can't do them:

1. **Create every bot** in Orca, with their exact names (step 5).
2. **Paste each prompt** that `install.sh` names, then run `./scripts/install.sh --prompts-pasted` (step 5).
3. **Link each bot's skill folders** to it (step 5).

The order is: run `install.sh`, create the bots, run `install.sh` again (it now finds the bots: models, MCP servers and prompts), paste the prompts it names, then link the skill folders.

The Designer's skills are `demolab` and `modern-web-guidance` (Google's plugins) and `stitch-skills`; the Coder and the Reviewer also link `modern-web-guidance`. If your `config.env` predates them, copy the `SKILL_PLUGINS`, `SKILL_MARKETPLACES` and `SKILL_GIT_SOURCES` lines from `config.example.env`, then run `./scripts/install.sh` again.

**If you delete the clone later:** the hourly sync jobs and worktree setup keep working, because they run from `~/bin` and write to `~/orca-skills`, and the pasted prompts live in Orca. Updating and uninstalling need the clone and your `config.env` (`git pull`, `install.sh`, `render-souls.sh`, `install.sh --uninstall`). `config.env` is git-ignored, so deleting the folder deletes it too: keep a copy somewhere first.

Orca gives a bot its skills from linked projects, not from your Claude Code plugins, and it ignores symlinks that point outside a linked folder ([stablyai/orca#48777](https://github.com/stablyai/orca/issues/48777)). The mirror gives the bots real skill folders they can read. The one exception is the Architect's cloud plugins, which are installed in its own bot folder and load for it alone. The hourly jobs of the plugins only copy the version that is already installed on your Mac; they never download a new one. Stitch's skills are not a plugin, so their job fetches the newest commit from GitHub every hour. New plugin versions arrive when you re-run `./scripts/install.sh` (see [Updating](#updating)).

### 3. Render the prompts

```bash
./scripts/render-souls.sh
```

This fills the placeholders in `bots/*/SOUL.md` from `config.env` and writes the results to `out/<bot>/SOUL.md`. `SHARED_SKILL_REPOS` in `config.env` lists the shared skill repos the Architect may suggest, one per line as `owner/repo|what it is for` (empty for none): after changing it, render again and paste the Architect's prompt. [Adding a shared skill repo](docs/skills.md#adding-a-shared-skill-repo) has the whole of it.

### 4. Add the skill folders to Orca as projects

Orca can only link a **project** to a bot as a skill source, so each mirrored skill folder has to be added to Orca as its own project first. `./scripts/install.sh` already did this for you if Orca was running; check that the projects are in Orca's project list, and otherwise add them as below.

1. In Orca, add `~/orca-skills/mattpocock-skills` as a project, the same way you add any local folder.
2. Add the other four, each as its own separate project: `~/orca-skills/agent-skills`, `~/orca-skills/demolab`, `~/orca-skills/modern-web-guidance` and `~/orca-skills/stitch-skills`.

Or from a terminal, once for each of the five folders: `orca repo add --path ~/orca-skills/mattpocock-skills --kind folder`.

- **Add each skill folder, not `~/orca-skills` itself.** The parent folder has no `.claude/skills` of its own, so linking it gives a bot nothing.
- **They need no Setup Script and no room.** They are not code projects.
- **Never edit them.** The hourly sync overwrites their contents.

**Check it worked:** all five projects (`mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance`, `stitch-skills`) appear in Orca's project list, and each folder holds skills: `for d in ~/orca-skills/*/; do echo "$d: $(ls "$d.claude/skills" | wc -l) skills"; done` lists all five with a count above zero. If a folder is missing or empty, the install in step 2 didn't mirror it: run `~/bin/orca-skill-sync.sh` for that plugin or re-run `./scripts/install.sh`.

### 5. Create the bots in Orca

Create one bot per folder in `bots/`. Do these four steps for each bot, in order.

1. **Create the bot** with its exact name: `Planner`, `Designer`, `Coder`, `Reviewer` or `Architect`. The prompts hand work to each other by `@name`.
2. **Set the agent and model** from the table below. On macOS `./scripts/install.sh` sets the model for you each time you run it, once the bot exists, from `model_id` in `bots/<bot>/bot.yaml`, so only set the agent here and check the model afterwards. (Orca can't report a bot's current model, so the script sets it again on every run.) On Windows you set it by hand: see the [Windows guide](docs/windows-setup.md#8-create-the-bots-and-rooms-in-orca).
3. **Paste the prompt.** Paste `out/<bot>/SOUL.md` as the bot's description, then check that the bot's own `SOUL.md` in Orca holds the full prompt. `bots/<bot>/bot.yaml` records the same settings for reference.
4. **Link its skill projects** from the table below: the projects you added in step 4.

| Bot | Agent | Model | Skill projects to link |
| --- | --- | --- | --- |
| `Planner` | Claude Code | Opus 5.6 | `mattpocock-skills` |
| `Designer` | Claude Code | Opus 5.6 | `demolab`, `modern-web-guidance`, `stitch-skills` |
| `Coder` | Claude Code | Sonnet 5.6 | `mattpocock-skills`, `agent-skills`, `modern-web-guidance` |
| `Reviewer` | Claude Code | Opus 5.6 | `mattpocock-skills`, `agent-skills`, `modern-web-guidance` |
| `Architect` | Claude Code | Opus 5.6 | `mattpocock-skills` |

> **Do not link `agent-skills` to the Planner, the Designer or the Architect.** Their prompts forbid those skills, and a bot that sees them is set up wrongly. The Designer gets only `demolab`, `modern-web-guidance` and `stitch-skills`, no `mattpocock-skills` either.

#### The Designer's design backends

The Designer tries three ways to make the screens, in the order of `DESIGN_BACKENDS` in `config.env` (default `stitch claude-design prototype`), and uses the first that is available:

| Backend | Used when | Skipped when |
| --- | --- | --- |
| `stitch` | the Stitch server is registered (you set `STITCH_API_KEY`) | there is no key |
| `claude-design` | the Designer can reach Claude's design artifacts and take screenshots of them | its Artifact tools are missing or refuse, no Design type is offered, or it can't take screenshots |
| `prototype` | always: a clickable HTML prototype on the branch | never. It is the last fallback, so it must come last (it is added at the end if you leave it out) |

A Claude design is built from the Claude design system that your project's `CLAUDE.md` names (write a line such as `Claude design system: <its name>`), or else from your account's default one. The Designer commits screenshots of each screen and the design's link (`claude-design.md`) in the design folder, and keeps `DESIGN.md` consistent with that design system. Its approval message in the room includes the link and the screenshots. Every report says which backend it used and why each earlier one was skipped. `render-souls.sh` writes the order into the Designer's prompt, so after changing `DESIGN_BACKENDS` re-render and paste the Designer's prompt (`install.sh` names it). It stops on an unknown value, a repeated one or a `prototype` that isn't last.

The check that the Designer can reach Claude designs: in the Designer's chat ask: `Can you create a Claude design right now? Check your Artifact tools and say which design types they offer.` It should name the Design type. If it says it has no Artifact tools or no Design type, it will skip `claude-design` and say so in its report. Claude design needs a Claude account with design artifacts and the Artifact tools in the Designer's Claude Code session; see [Troubleshooting](docs/troubleshooting.md). The Windows guide has the same setting as a placeholder to fill in by hand and links here for the rest.

#### The Designer's MCP servers

The Designer designs in Stitch through an MCP server, and only when you set `STITCH_API_KEY` in `config.env`. Without a key it builds a clickable HTML prototype instead, so the key is optional. `./scripts/install.sh` registers the Stitch server on the Designer (and Chrome DevTools on the Reviewer) once both bots exist, so create the bots, then run `./scripts/install.sh` again. If it can't register a server, it prints the manual command.

**Check what each bot can see.** In each bot's chat, ask: `List the skills you can use.` and compare:

| Bot | Should report as usable |
| --- | --- |
| `Planner` | `grilling`, `domain-modeling`, `codebase-design`, `prototype` |
| `Designer` | `gemini-frontend-design`, `modern-web-guidance`, and Stitch's design skills (for example `extract-design-md`, `generate-design`). The Claude design backend is not a skill: check it with the question above |
| `Coder` | `tdd`, `diagnosing-bugs`, `codebase-design`, `pr`, `frontend-ui-engineering`, `source-driven-development`, `modern-web-guidance` |
| `Reviewer` | `code-review`, `security-and-hardening`, `accessibility-engineering`, `modern-web-guidance` |
| `Architect` | `codebase-design`, `domain-modeling`, the `azure-*` skills and `environments-choose-shape` (from its [own plugins](#2-install-the-scripts-and-skill-sync)) |

Some skills show as linked but can't be started by the bot itself: they only start when you type their slash command in the bot's chat. For the Planner these are `to-spec`, `to-tickets`, `grill-with-docs` and `grill-me`; for the Coder, `implement` and `implement-spec`. A bot that lists them as "linked but not startable" is set up correctly.

**Register the bots' MCP servers.** Run `./scripts/install.sh` again after creating the bots. It gives each bot the MCP servers listed in `BOT_MCP_SERVERS` in `config.env`, through Orca's per-bot tools, so only that bot gets them, in every project:

| Bot | Server | Registered when |
| --- | --- | --- |
| `Reviewer` | `chrome-devtools` (`npx -y chrome-devtools-mcp@latest`): opens the changed screens in a real Chrome. Needs Node.js and Google Chrome. It can see everything in the browser it controls, so don't leave it pointed at a profile with sessions you wouldn't want an agent to read. | the Reviewer exists |
| `Designer` | `stitch` (through the `mcp-remote` proxy, with your key): makes the screens in Stitch | the Designer exists and `STITCH_API_KEY` is set in `config.env` |

Each run prints one line per server: registered, updated (the command in `config.env` changed), or already registered. A bot you haven't created yet is skipped, and the script names it and tells you to run it again. A failed registration is a warning with the command to run by hand, and the script never prints the key. Check a bot's servers by name with `orca bot tools --bot Reviewer --json | jq -r '.result.own[].name'`. Don't run `orca bot tools --bot Designer` without `--json` and `jq`: it prints each server's full command, and the Designer's contains your Stitch key in plain text. If Orca's command line isn't found or Orca isn't running, the script prints the commands instead and carries on.

### 6. Add each project

A room is per **project**, not per repo. The same bots serve every room.

1. In Orca, add each of the project's repos and set each one's **Setup Script** to `scripts/worktree-setup.sh`.
2. Create one group room named `<project> build` and add `Planner`, `Designer`, `Coder`, `Reviewer` and `Architect` (it advises on architecture when you ask, and never builds).

**Single-repo project.** The project and the repo share a name, for example `my-project build` for the repo `my-project`. Issues are written `#42`, branches `spec-42`.

**Multi-repo project.** For example `my-project-backend` and `my-project-web` share one room, `my-project build`, so one spec can cover a whole feature:

- **One lead repo holds the spec.** Usually the backend. Each ticket lives in the repo it changes, as a sub-issue of the spec.
- **Contract first.** API and contract tickets block the UI tickets that use them.
- **One repo per hand-off.** The Coder builds one repo's tickets, the Reviewer reviews that branch, and the Coder opens that repo's PR before moving to the next repo; in independent mode it also waits for that PR's merge. A UI branch is reviewed against the backend branch it depends on, not against `main`.
- **Full references everywhere.** Issues are written `owner/repo#42`, so `#42` in two repos can't be confused, and branches are named after the spec's repo and number, for example `spec-my-project-backend-42` in both repos.

Keep each repo's conventions in its own `.claude/skills/`. The Coder works inside one repo's worktree at a time, so it only ever picks up that repo's rules.

## Using it

**Start a task.** In the project's room:

```plaintext
@Planner [my-project] add date filters to the bookings list
```

Stay for the grilling. When the spec is ready the Planner asks whether to forward it to the Coder, in [independent or supervised mode](#pr-modes), or leave it as a ticket.

**Build a ticket you left earlier.**

```plaintext
@Coder implement spec #42 (size S)
```

**A spec with a UI ticket.** The Planner forwards it to the Designer instead (`@Designer design spec #42 (size M)`). The Designer shows you the screens and asks "Approve the design, or what should change?". After you approve it comments "Designer: design ready at <sha>" and hands to the Coder, which builds on the Designer's branch. The Reviewer opens the built screens in Chrome and compares them with the design.

**Ask about architecture.**

```plaintext
@Architect should the export run through a queue?
```

The Architect answers in the room. Nothing is built until it goes through planning.

**Review someone else's PR.**

```plaintext
@Reviewer review https://github.com/owner/repo/pull/17
```

The Reviewer shows you its findings and asks: approve, request changes, or comment only? Nothing reaches GitHub until you answer.

**Run tasks in parallel.** Post each task as its own top-level message, not as a reply. Grill one at a time, and don't run two tasks that touch the same shared package together: they collide at merge.

**Resume after a crash.** Post the same request again. The bot reads the spec issue's comments and continues from the last recorded step. If a branch already exists, the Coder asks whether to resume or leave it.

## Safety rules built into the prompts

- The Planner never forwards without asking you.
- The Planner involves the Architect only after you say yes, and the Architect never builds or changes a cloud.
- The Coder merges only in independent mode and only through the merge gate. In supervised mode no bot merges.
- One fix round between Coder and Reviewer. A second failure labels the spec (on a PR, the PR) `blocked` and tags you.
- The Coder never guesses: if the spec is unclear it comments on the issue and stops.
- The Reviewer never fixes code and never picks a verdict on someone else's PR.
- Each bot has an allowed list and a never list of skills, so overlapping skills from the skill sources don't both fire.

Orca group rooms have no hand-off limit: a chain runs until someone presses **Stop**. The one-fix-round rule is the only automatic brake. If two bots start bouncing work back and forth, press Stop.

## Repository layout

```plaintext
orca-software-factory/
├── README.md
├── ARCHITECTURE.md              # roles, hand-offs, state on the spec issue, brakes, failure modes
├── CHANGELOG.md                 # written by release-please from the conventional commits
├── LICENSE
├── config.example.env           # GitHub accounts, skill sources, MCP servers, bot plugins, shared skill repos, design backends
├── bots/
│   ├── planner/
│   │   ├── SOUL.md              # prompt, with {{GITHUB_*}} placeholders
│   │   └── bot.yaml             # agent, model, skill sources (reference)
│   ├── designer/
│   │   ├── SOUL.md
│   │   └── bot.yaml
│   ├── coder/
│   │   ├── SOUL.md
│   │   └── bot.yaml
│   ├── reviewer/
│   │   ├── SOUL.md
│   │   └── bot.yaml
│   └── architect/
│       ├── SOUL.md
│       └── bot.yaml
├── scripts/
│   ├── install.sh               # scripts to ~/bin, installs plugins, starts skill sync, sets up Orca
│   ├── render-souls.sh          # fills placeholders, writes out/<bot>/SOUL.md
│   ├── check-bot-cloud.sh       # run in a bot's chat: the cloud plugin's hook and servers work there
│   ├── orca-skill-sync.sh       # mirrors a plugin's skills for the bots (launchd)
│   ├── orca-skill-sync.ps1      # the same, for Windows (Task Scheduler)
│   ├── orca-bot-plugins.ps1     # Windows: one bot's own plugins (BOT_PLUGINS)
│   ├── orca-worktree-setup.sh   # clones node_modules, .env and caches into new worktrees
│   └── orca-worktree-setup.ps1  # the same, for Windows
├── .github/workflows/
│   ├── ci.yml                   # the factory's own checks, and commitlint on every PR
│   ├── release.yml              # release-please: the release PR, the v<version> tag and the GitHub release
│   ├── claude-code-review.yml   # Claude reviews a PR on request (opt-in)
│   └── claude.yml               # Claude answers @-mentions and labels (opt-in)
├── commitlint.config.mjs        # every commit is a conventional commit
├── release-please-config.json   # release-please: one package, v<version> tags, visible changelog sections
├── .release-please-manifest.json  # the last released version
├── CLAUDE.md                    # project facts for agents: the commit rule
├── tests/                       # pwsh tests/run.ps1 (Windows scripts, guide), bash tests/install.test.sh, bash tests/workflows.test.sh, bash tests/commitlint.test.sh, bash tests/check-bot-cloud.test.sh
└── docs/
    ├── models.md                # model per bot and why
    ├── windows-setup.md         # click-through setup for Windows
    ├── skills.md                # each bot's allowed and never-used skills, and why
    └── troubleshooting.md
```

## Claude on GitHub (optional)

Two workflows let Claude work on this repository's GitHub issues and pull requests. Neither does anything until you set them up.

| Workflow | What it does | How to ask |
| --- | --- | --- |
| `claude-code-review.yml` | Reviews a pull request against this repo's rules (README, architecture overview, conventional-commit rule, the bots' prompts and settings, README and Windows guide in step) and submits a real GitHub review with inline comments | Request a review from the Claude account, assign the PR to it, or comment `@<account> review` |
| `claude.yml` | Answers issues and comments, and can push a fix to a `claude/...` branch. It runs the factory's own checks (shellcheck, the install, workflow and PowerShell tests, the zsh syntax check, the prompt render) before it pushes | Mention `@<account>` in an issue, a comment or a review, assign an issue to the account, or add the `claude` label to an issue |

**To turn them on** (you, as the repo owner; the bots can't do this):

1. Install the [Claude GitHub App](https://github.com/apps/claude) on the repository.
2. Add the repository variable `CLAUDE_GITHUB_USER`: the login of the GitHub account the workflows act as and answer to.
3. Add **one** repository secret: `ANTHROPIC_API_KEY`, or `CLAUDE_CODE_OAUTH_TOKEN` (from `claude setup-token`).
4. Optional: the secret `CLAUDE_GITHUB_PAT`, a fine-grained token of that account (contents, issues and pull requests: read and write), so replies and commits show up as that account instead of `claude[bot]`.

Without the variable, neither workflow runs. The one exception is the `claude` label on an issue, which starts `claude.yml` but fails safely until a token secret exists.

**Safe for a public repository.** `claude.yml` runs only when both the person who wrote the trigger (a comment, a review or a new issue) and the author of the issue or pull request it is about are owners, members or collaborators; a label or an assignment needs the issue's author to be one too. `claude-code-review.yml` needs a commenter who is one, and only reviews PRs from this repository. Everyone else is ignored. A pull request from a fork is refused before anything is checked out, so a fork's code never runs with the repository's secrets. The workflows refer to secrets only by name and never print them, and `tests/workflows.test.sh` (run by CI) fails if that, or any of these rules, is broken. **One limit:** the agent reads the whole thread, so a comment by an outsider on a thread you trust can still steer it. Only summon it on threads where you trust everything written. Claude has not run on this repository yet: until you set the variable and a token, the workflows are untested in real use.

## Updating

```bash
cd ~/orca-software-factory
git pull
./scripts/install.sh
./scripts/render-souls.sh
```

Paste into each bot the `out/<bot>/SOUL.md` that `install.sh` named as changed. The release notes (`CHANGELOG.md`) show prompt changes by the bot's name, as in `fix(coder): ...` (a prompt change is always a `feat` or a `fix`).

**Running `install.sh` again is the update.** Each run brings the setup in line with `config.env`:

- It refreshes the plugins' marketplaces, installs plugins that are missing and updates installed ones to their latest version. It also updates the download of each git source (Stitch's skills) to its newest commit; a failed update only warns and keeps the skills it has. For each plugin it says whether it was installed, updated from one version to another, or already up to date.
- It mirrors the newest version into the bots' skill folders in the same run, so you don't wait for the hourly sync.
- If an update fails (you are offline, for example), it prints a warning, keeps the version you have and carries on. It never answers a confirmation prompt for you: an update that needs one counts as failed, and the warning shows the command to run by hand.
- It also sets each existing bot's model, adds missing skill projects, and names the bots whose prompt changed since the last run, so re-running it updates models and tells you which prompts to paste, on every run until you run `./scripts/install.sh --prompts-pasted`. The prompt you last confirmed is kept in `~/.local/state/orca-software-factory/prompts/<bot>.md`, and the one before it in `<bot>.md.previous`.
- It stops the hourly sync job of any plugin you removed from `SKILL_PLUGINS`. The plugin and its mirrored skill folder stay in place.

The hourly sync still carries any plugin update you make yourself through Claude Code to the bots. When a bot suddenly behaves differently, check the plugins' recent changes before your prompts.

## Uninstalling

In this order, so Orca never points at a folder that is gone:

1. In Orca, unlink the skill projects from each bot, then remove all five projects from Orca: `mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance` and `stitch-skills`. Also remove the MCP servers `install.sh` registered: `orca bot tools rm chrome-devtools --bot Reviewer` and, if you set a Stitch key, `orca bot tools rm stitch --bot Designer`.
2. Stop the hourly jobs: `./scripts/install.sh --uninstall`. This stops the jobs only (one per plugin and one for Stitch's skills); the scripts stay in `~/bin`.
3. If you want them gone, delete `~/bin/orca-skill-sync.sh`, `~/bin/orca-worktree-setup.sh` and `~/bin/check-bot-cloud.sh`, and clear each repo's Setup Script in Orca.
4. Delete `~/orca-skills` if you no longer want the mirrored skills, and `~/.cache/orca-skill-sync` (the download of Stitch's skills).

The four plugins themselves stay installed in Claude Code until you run `claude plugin uninstall <plugin> --scope user` for each.

The plugins of `BOT_PLUGINS` stay installed for their bot. To remove one, in that bot's folder (`~/.orca/bots/<folder>`): `claude plugin uninstall azure@cloud-agent-skills --scope local`.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| Something fails on Windows | See [Windows](docs/troubleshooting.md#windows): plugin cache missing, scheduled task not running, Setup Script not found, script blocked by the execution policy. |
| A bot says it doesn't have a skill | Its skill source isn't linked, or the sync hasn't run. Run `~/bin/orca-skill-sync.sh` and check `~/orca-skills/`. |
| `install.sh` can't install a plugin | It names the plugin and the `claude plugin` command that failed. Run that command by hand and read its error. |
| A skill is only found as `/plugin:skill` | Plugin skills can carry a prefix in normal Claude Code sessions. Name it with the prefix in the prompt. |
| The Coder says the spec is already started | A branch `spec-<issue>` exists. Answer resume or leave. |
| A new worktree is slow to start | The main checkout's lockfile differs from the branch's, so dependencies were installed instead of cloned. Update the main checkout. |
| CI fails after the Reviewer approved | The Reviewer's local checks miss something CI runs. Add it to the repo's `CLAUDE.md` commands. |

More in [docs/troubleshooting.md](docs/troubleshooting.md).

## Credits

Skills from [mattpocock/skills](https://github.com/mattpocock/skills) and [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (both MIT), Google's [demolab](https://github.com/google-gemini/demolab), [Modern Web Guidance](https://github.com/GoogleChrome/modern-web-guidance) and [Stitch skills](https://github.com/google-labs-code/stitch-skills).
