# Troubleshooting

Grouped by where the problem shows up. Start with the symptom, then check the likely cause first.

## Installing

**`install: no config.env`**
Run `cp config.example.env config.env` and fill it in.

**`install: Claude Code not found`**
`install.sh` installs the skill plugins with `claude`, so it needs Claude Code. Install it from https://code.claude.com, sign in, and run `./scripts/install.sh` again. Nothing was changed.

**`install: CLAUDE_CONFIG_DIR is set (...); ignoring it`**
Not an error. A terminal opened inside Orca sets `CLAUDE_CONFIG_DIR` to one of Orca's own Claude profiles. `install.sh` ignores it for its `claude plugin` commands, so the plugins go to `~/.claude`, which is the folder it checks and the sync jobs mirror from.

**Plugin install fails with `ssh: connect to host github.com port 22: Operation timed out`**
Claude Code downloaded the plugin over SSH, and your network blocks port 22. `install.sh` already makes these downloads use HTTPS for its own commands, without touching your Git config, so this shows up when you run `claude plugin install` by hand, or with a Git older than 2.31. Fix it for your own commands with `git config --global url."https://github.com/".insteadOf "git@github.com:"`, then run `./scripts/install.sh` again. Check whether port 22 is the problem with `ssh -T git@github.com`: if that hangs too, it is the network.

**`install: warning: update failed for <plugin> (kept <version>)`**
Not fatal: `install.sh` kept the version you have and went on. Likely causes: you are offline, GitHub is unreachable, or the update needs a confirmation from a person (a marketplace changed the command that installs the plugin). Run the command it printed, `claude plugin update <plugin>@<marketplace> --scope user`, in a normal terminal and answer its prompt, then run `./scripts/install.sh` again. `install.sh` never answers such a prompt for you.

**`install: stopped the sync job of <plugin>, which is no longer in SKILL_PLUGINS`** (or `SKILL_GIT_SOURCES`)
Expected after you remove a plugin from `SKILL_PLUGINS`. Only that plugin's hourly job is stopped. Its mirrored skills in `~/orca-skills/<plugin>` and the plugin itself stay. To remove them if you want them gone, `install.sh` prints the two commands with the real names filled in: `rm -rf "$ORCA_SKILLS_DIR/<plugin>"` (by default `~/orca-skills/<plugin>`) and `claude plugin uninstall <plugin> --scope user` (add `@<marketplace>` if the name is ambiguous). Unlink the folder from the bots in Orca and remove it from Orca's projects first.

For a git source (Stitch's skills) that you remove from `SKILL_GIT_SOURCES`, the hint is different, because it isn't a plugin: `rm -rf "$ORCA_SKILLS_DIR/<name>" "$HOME/.cache/orca-skill-sync/<name>"` removes the mirror and the download. There is no `claude plugin uninstall` for it.

**`install: could not install plugin <name>: 'claude plugin install ...' failed`**
`install.sh` installs any missing plugin itself, at user scope, and the plugins stay enabled in your own Claude Code sessions. Run the command it printed by hand and read its error. If the marketplace isn't known, add it to `SKILL_MARKETPLACES` in `config.env` as `name=owner/repo` (the addyosmani one is there already) and run `./scripts/install.sh` again. Plugins that did install are skipped on the next run.

**`install: warning: Node.js not found` (or `Node.js 20 found, but the Designer needs 22 or newer`)**
Only a warning: nothing in `install.sh` needs Node.js. The Designer's Modern Web Guidance and `DESIGN.md` lint commands do, so install Node.js 22 or newer from https://nodejs.org before you use the Designer. The Architect's Azure hook runs on Node.js too: without it nothing is blocked, so install it before you use the Architect.

**`install: could not download or mirror stitch-skills from https://github.com/...`**
The first download of Stitch's skills failed, which is usually the network. Check you can reach github.com over https, then run `./scripts/install.sh` again. Later runs only warn if an update fails (`orca-skill-sync: could not update ...; keeping what is already downloaded`) and keep the skills they have. The download lives in `~/.cache/orca-skill-sync/<name>`: delete that folder to start it from scratch.

**`install: SKILL_GIT_SOURCES entry '...' must be name=https://...`**
Git sources are public repositories over https, written as `name=https://host/owner/repo`. An ssh address (`git@github.com:...`) is refused.

**`install: warning: Orca's command line ('orca') was not found` (or `could not reach Orca`)**
`install.sh` registers each bot's MCP servers through Orca's `orca` command. Without it, or while Orca isn't running, it prints the commands (the Stitch key shown as `<your Stitch API key>`) and carries on, so the skills are installed anyway. Start Orca, make sure `orca` runs in your terminal, and run `./scripts/install.sh` again. The commands are also in `docs/windows-setup.md`, step 8.

**`install: bots not created in Orca yet: Reviewer, Designer`**
Expected on the first run: the bots are created after it. Create them, then run `./scripts/install.sh` again.

**`install: skipped stitch for Designer: it needs STITCH_API_KEY`**
Stitch is only registered when `STITCH_API_KEY` is set in `config.env`. Without a key the Designer builds an HTML prototype. Get a key at stitch.withgoogle.com (Settings > API Keys), put it in `config.env` and run `./scripts/install.sh` again. It is never printed; it does sit in Orca's own tool settings for the Designer on your computer.

**`install: warning: could not register <name> for <bot>`**
Orca refused the tool. Run the command printed under it by hand to see Orca's full message (put your real key in place of the placeholder), then check the bot's servers by name with `orca bot tools --bot <bot> --json | jq -r '.result.own[].name'`. Plain `orca bot tools --bot <bot>` prints each server's full command, and the Designer's contains your Stitch key.

**A bot is missing a tool it should have**
Run `orca bot tools --bot <name> --json | jq -r '.result.own[].name'` (without `--json` and `jq` Orca prints each server's full command, and the Designer's contains your Stitch key). If the server isn't listed, run `./scripts/install.sh` again (the bot may have been created after the last run). To replace a server by hand: `orca bot tools rm <name> --bot <bot>`, then run `install.sh` again.

**`install: macOS only`**
The sync jobs use launchd. On Windows, follow [windows-setup.md](windows-setup.md). On Linux, run `~/bin/orca-skill-sync.sh` yourself (from cron, for example) with `PLUGIN`, `MARKETPLACE` and `DEST` set.

**A script fails with a syntax error on a fresh Mac**
macOS ships bash 3.2. The scripts are written for it, but if you hit something they missed, run the script with Homebrew's bash (`/opt/homebrew/bin/bash scripts/install.sh`) and report it.

## Windows

The Windows path ([guide](windows-setup.md)) has been tested on Windows by colleagues. Start with the symptom.

**Plugin cache missing: `orca-skill-sync: no installed versions under ...`**
The mirror copies from Claude Code's plugin cache, which only fills when a plugin is installed. Install the plugins as in step 2 of the guide (`claude plugin marketplace add addyosmani/agent-skills`, then `claude plugin install mattpocock-skills@claude-plugins-official --scope user`, `claude plugin install agent-skills@addy-agent-skills --scope user`, and the same for `demolab` and `modern-web-guidance`). Stitch's skills are not a plugin: the mirror downloads them with `git`. Then check `Get-ChildItem $HOME\.claude\plugins\cache`: it should list a folder for the plugin's marketplace, with the plugin in it. If the folder is somewhere else on your machine, pass `-CacheRoot <that folder>` to the mirror and add it to the scheduled task's arguments.

**Plugin install fails with `Operation timed out` on port 22, or the plugins end up in the wrong folder**
- *Timeout on port 22:* Claude Code downloaded the plugin over SSH and your network blocks that port. Make Git use HTTPS for GitHub, then run the install command again: `git config --global url."https://github.com/".insteadOf "git@github.com:"`. To check, run `ssh -T git@github.com`: if that hangs too, it is the network.
- *Wrong folder:* in a terminal opened inside Orca, `CLAUDE_CONFIG_DIR` points at one of Orca's Claude profiles, so the plugins are installed there and `Get-ChildItem $HOME\.claude\plugins\cache` stays empty. Run `Remove-Item Env:CLAUDE_CONFIG_DIR` in that window, or use a normal PowerShell window, and install again.

**The scheduled task doesn't run**
Check what Task Scheduler recorded:
```powershell
Get-ScheduledTaskInfo -TaskName 'orca-skill-sync mattpocock-skills' | Format-List LastRunTime, LastTaskResult
```
- `LastTaskResult` is `0`: it ran. Look at `.plugin-version` in `%USERPROFILE%\orca-skills\<plugin>`.
- `1`: the script failed. Run the exact command from the task's Actions tab in PowerShell and read its error.
- `0x80070002` or `0x2`: Task Scheduler can't find the file. Use the full path (`C:\Users\<you>\bin\orca-skill-sync.ps1`) in the arguments.
- `LastRunTime` never changes: the task is disabled, or it only runs while you are logged on and you weren't. Enable it, and tick **Run task as soon as possible after a scheduled start is missed** on its Settings tab.

**Setup Script not found, or the worktree is slow**
Orca's Setup Script for the repo must be `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\worktree-setup.ps1`, run from the repo's root. If the repo has no `scripts\worktree-setup.ps1`, copy it from factory-repo-template. If it prints `worktree-setup: ... orca-worktree-setup.ps1 not found; skipping`, copy `orca-worktree-setup.ps1` from the factory's `scripts` folder to `%USERPROFILE%\bin` (or set `ORCA_FACTORY_BIN`).

**A script is blocked: "running scripts is disabled on this system" or "is not digitally signed"**
Windows' execution policy blocks `.ps1` files that you start by name. Start them with `-ExecutionPolicy Bypass`, as the guide's commands do: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <script>`. That applies to one command only and changes no setting. If a script you downloaded in a browser is blocked as "from the internet", run `Unblock-File <script>` once.

**`bash` not found, or `scripts/check.sh` won't run**
The agents run commands, including the project's `scripts/check.sh`, through Git Bash. Install [Git for Windows](https://git-scm.com/download/win) with Git Bash, then open a new PowerShell and check `& 'C:\Program Files\Git\bin\bash.exe' --version` (a bare `bash` may be WSL's, not Git Bash). If it still isn't found, add `C:\Program Files\Git\bin` to your `Path`, and restart Orca and Claude Code so they pick it up.

## Rendering prompts

**`render-souls: set GITHUB_DEFAULT_ACCOUNT` (or `GITHUB_REVIEWER_ACCOUNT`)**
`config.env` still has the example values.

**`GITHUB_ALT_ACCOUNT is set but GITHUB_ALT_OWNERS is empty`** (or the reverse)
Fill in both, or leave both empty.

**`render-souls: SHARED_SKILL_REPOS: '...' is not owner/repo|what it is for`**
Each line of `SHARED_SKILL_REPOS` in `config.env` is one repo, then `|`, then a few words on what it is for, such as `stratisd-labs/cloud-agent-skills|cloud rules`. Write the repo as `owner/repo`, not as a URL. Leave the setting empty for none. See [Adding a shared skill repo](skills.md#adding-a-shared-skill-repo).

**`no value for {{NAME}}`**
A `SOUL.md` uses a placeholder nothing fills. Add `NAME=...` to `config.env` or remove the placeholder.

**Warning: the Reviewer uses the same account as the Coder**
GitHub won't let that account approve the Coder's PRs. Give the Reviewer its own account.

## Skills

**A bot says it doesn't have a skill**
1. Is the skill source linked on that bot? See `bots/<bot>/bot.yaml`.
2. Has the sync run? `ls ~/orca-skills/*/.claude/skills` should list the skills. If not, run `~/bin/orca-skill-sync.sh` by hand and read its output.
3. Ask the bot in a new chat: `List the skills you can use.`

**A worker can't find a skill by its short name**
In normal Claude Code sessions plugin skills can carry a prefix: `/mattpocock-skills:to-spec`. Use the prefixed name in the prompt.

**A bot uses a skill it shouldn't**
Add it to that bot's never list in `bots/<bot>/SOUL.md`, render, paste. If it keeps happening, the stricter fix is a separate mirrored folder holding only that bot's skills.

**A bot behaves differently overnight**
A plugin updated. Check the recent commits of [mattpocock/skills](https://github.com/mattpocock/skills) and [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) before changing your prompts.

## Sync jobs

**Check the jobs are loaded**
```bash
launchctl list | grep orca-skill-sync
```

**Read a job's errors**
```bash
cat /tmp/com.$USER.orca-skill-sync.<plugin>.log
```

**Run a sync now**
```bash
PLUGIN=mattpocock-skills MARKETPLACE=claude-plugins-official ~/bin/orca-skill-sync.sh
```

**Stop them**
Unlink the skill projects from each bot and remove them from Orca first, then:
```bash
./scripts/install.sh --uninstall
```

## The pipeline

**Two bots keep handing work back and forth**
Press **Stop** in the room. Orca puts no limit on hand-offs; the one-fix-round rule in the prompts is the only brake. Check whether a prompt was changed and lost that rule.

**A UI spec went straight to the Coder, or a plain spec went to the Designer**
The Planner routes by the `frontend: true` label on the tickets. Check the labels on the spec's tickets, and that the Planner's prompt is the new one (re-render and paste it).

**The Planner hands off without asking**
Its prompt lost the "Always ask this, every time" line, or the request read like an order to build. Re-render and paste its prompt.

**The Designer stops with "Modern Web Guidance is missing"**
Its prompt makes the lookup a required step, so it stops when it can't do it. Check that `modern-web-guidance` is linked to the Designer, the Coder and the Reviewer (`~/orca-skills/modern-web-guidance/.claude/skills` has skills) and that Node.js 22 or newer is installed.

**The Designer built a Claude design, not Stitch screens (or the other way round)**
It takes the first backend of `DESIGN_BACKENDS` in `config.env` that is available. Its report says which one it used and why each earlier one was skipped. To change the order, edit `DESIGN_BACKENDS`, run `./scripts/render-souls.sh` and paste the Designer's new prompt (without it, the Designer keeps the old order).

**`render-souls: DESIGN_BACKENDS: ...`**
The setting has an unknown word, a repeated one, or `prototype` before another backend. Allowed: `stitch`, `claude-design`, `prototype`, with `prototype` last (it is added if missing).

**The Designer skips `claude-design`**
It can't reach Claude's design artifacts: its Claude Code session has no Artifact tools, they refuse, they don't offer the Design type, or it can't take screenshots of a design. Ask it: `Can you create a Claude design right now? Check your Artifact tools and say which design types they offer.` The skip is safe: it falls back to the next backend. It also builds from the design system your project's `CLAUDE.md` names, else your account's default, so a project with neither uses the default.

**The Designer builds an HTML prototype, not Stitch screens**
No Stitch key is configured, so it fell back, as designed. Set `STITCH_API_KEY` in `config.env`, create the Designer in Orca and run `./scripts/install.sh` again so the Stitch server is registered, then ask it to redo the screens.

**The Designer hands off before you approved**
Its prompt lost the "Hand off only after an explicit approval" rule. Re-render and paste its prompt.

**The Coder says the spec is already started**
Branch `spec-<N>` exists. Answer `resume` to continue it, or `leave` if another run owns it.

**The Coder stops and comments on the issue**
The spec is unclear or wrong. Answer on the issue, then post `@Coder implement spec #N (size S)` again.

**A spec or a PR is labelled `blocked`**
It failed review twice. The label is on the spec issue (the local review) or on the PR (independent mode). Read the findings there, decide, then either fix the spec or tell the Coder what to change.

**The Coder is slow**
Read the `Timing:` comment on the spec issue.
- Long gap between `forwarded` and `started`: worktree setup. See below.
- Long build on a small change: check the spec was sized S, so it used `implement`, not `implement-spec`.

**CI fails after the Reviewer approved**
The Reviewer's local checks miss something CI runs. Add the missing command to the project's `CLAUDE.md` and keep `ci.yml` in step with it.

**A bot mixes up two projects**
Each bot's `MEMORY.md` is shared across rooms. Start every request with `[project]`.

## The cloud plugin in a bot

**Is the Azure hook active, and do the plugin's servers answer?**
In the bot's chat, ask it to run `bash ~/bin/check-bot-cloud.sh steps` and follow what it prints (`install.sh` puts it in your bin folder; on Windows, copy it there as in the [Windows guide](windows-setup.md#3-put-the-scripts-in-your-bin-folder) and run it in Git Bash). It ends with `RESULT: PASS` or `RESULT: FAIL`, read from the session's own transcript. The command that the hook must deny names an `az` that doesn't exist, so it changes nothing even with no hook. A plugin loads when a session starts: after installing or updating it, start a new chat. It has been tried on macOS only.

## Worktrees

**A new worktree is slow to start**
The setup script clones `node_modules` only when the branch's lockfile matches the main checkout's. Update the main checkout's dependencies. If it still installs, check the project's Orca Setup Script points at `scripts/worktree-setup.sh`.

**The setup script says `ORCA_ROOT_PATH not set`**
It was run by hand. It's meant to run as an Orca Setup Script, which sets that variable.

**A worktree is missing `.env`**
The script copies `.env` and `.env.*` from the main checkout. Make sure they exist there.

## GitHub

**Issues ignore the repo's templates**
The Planner reads `.github/ISSUE_TEMPLATE/` before publishing. If it still skips fields, check the template's field names: `.yml` issue forms are only enforced in the web UI.

**Labels are missing**
GitHub templates copy files, not labels. Push once to run the template's `sync-labels` workflow.

**The wrong account commented**
Check `GITHUB_ALT_OWNERS` in `config.env` lists the repo's owner exactly, re-render, and paste the prompts. Make sure `gh` is signed in to every account (`gh auth status`).
