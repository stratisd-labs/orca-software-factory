# Windows setup

> **Tested on Windows**. The scripts are also tested on macOS under PowerShell 7, with a check that they use nothing Windows PowerShell 5.1 lacks. If something breaks for you, the [first-user checklist](#first-user-checklist) at the end helps you pin down where, and report it.

This takes you from nothing to five working bots (Planner, Designer, Coder, Reviewer, Architect) on Windows 10 or 11 without running any bash script yourself (the Architect runs its hook check in Git Bash). It follows the same steps as the macOS setup in the [README](../README.md#setup), with PowerShell scripts and Task Scheduler in place of `install.sh` and launchd.

Everything below uses the Windows PowerShell that comes with Windows (5.1). PowerShell 7 works too. On macOS `install.sh` does most of this for you (installs the plugins, mirrors the skills, adds the skill projects, sets the models, registers the MCP servers). On Windows nothing is automatic: every step below is yours, and the only thing that runs by itself afterwards is the hourly Task Scheduler sync. Where a command needs to be run, open **Windows PowerShell** from the Start menu. You never need to run as administrator.

## What you need first

| Tool | Check it | Get it |
| --- | --- | --- |
| [Orca](https://orca.dev) with Bots enabled | Open it | orca.dev |
| [Claude Code](https://code.claude.com), signed in | `claude --version` | code.claude.com |
| [GitHub CLI](https://cli.github.com), signed in to every account the bots act as | `gh auth status` | cli.github.com |
| [Git for Windows](https://git-scm.com/download/win), with **Git Bash** (it is part of the installer) | `git --version` and `& 'C:\Program Files\Git\bin\bash.exe' --version` (a bare `bash` can be WSL's) | git-scm.com |
| Windows PowerShell 5.1 | `$PSVersionTable.PSVersion` | Already part of Windows |
| [Node.js](https://nodejs.org) 22 or newer (Designer and Reviewer bots, and the Architect's Azure hook) | `node --version` | nodejs.org |
| [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), signed in (optional: for the Architect to read live Azure) | `az version` | learn.microsoft.com |
| [Google Chrome](https://www.google.com/chrome/) (Reviewer bot) | Open it | google.com/chrome |

Node.js runs the Designer's commands (Modern Web Guidance and the `DESIGN.md` lint), the MCP servers (Chrome DevTools for the Reviewer, Stitch for the Designer) and the Architect's Azure hook (without Node.js it blocks nothing), and Chrome is what the Reviewer's DevTools server opens. Nothing in steps 1 to 6 needs them, so you can add them later. `git` (from Git for Windows) also downloads Stitch's skills in step 4. Optional: a Google Stitch API key, and a Claude account that can make Claude designs (see [the Designer's design backends](../README.md#the-designers-design-backends)).

The agents need Git Bash because Claude Code on Windows runs its commands through bash, and the projects' `scripts/check.sh` is a bash script that the Coder and Reviewer run before every hand-off. Without it they can't run the checks.

## 1. Get the factory and fill in `config.env`

```powershell
git clone https://github.com/stratisd-labs/orca-software-factory.git $HOME\orca-software-factory
cd $HOME\orca-software-factory
Copy-Item config.example.env config.env
notepad config.env
```

Fill in the GitHub accounts, as the comments in the file say. Only the `GITHUB_*` lines matter on Windows, and `SKILL_PLUGINS`, `SKILL_MARKETPLACES` and `BOT_PLUGINS` for [one bot's own plugins](#one-bots-own-plugins), and `SHARED_SKILL_REPOS`, which you copy into the Architect's prompt in [step 6](#6-fill-in-the-prompts-by-hand). The rest of `config.env` is read by `install.sh`, which you don't run. Keep a copy of `config.env` somewhere safe: it is git-ignored, so deleting the folder deletes it.

## 2. Install the skill plugins

The factory mirrors skills from four Claude Code plugins (and a fifth source, Stitch's skills, in step 4), so the plugins have to be installed first. No project is needed for this. Install them yourself, at user scope.

Run these in a normal PowerShell window, **not in a terminal opened inside Orca**. An Orca terminal sets `CLAUDE_CONFIG_DIR` to one of Orca's own Claude profiles, so the plugins would be installed there instead of in your `.claude` folder, which is where the mirror looks. If you have to use that terminal, clear the variable first (it only affects that window):

```powershell
Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue
claude plugin install mattpocock-skills@claude-plugins-official --scope user
claude plugin marketplace add addyosmani/agent-skills
claude plugin install agent-skills@addy-agent-skills --scope user
claude plugin marketplace add google-gemini/demolab
claude plugin install demolab@demolab --scope user
claude plugin marketplace add GoogleChrome/modern-web-guidance
claude plugin install modern-web-guidance@googlechrome --scope user
```

The first plugin's marketplace is built in. The others need their marketplace added first, which is the `marketplace add` line before each. The last two plugins (Google's demolab and Modern Web Guidance) are the Designer's. If a command says a marketplace or plugin is already added or installed, that is fine: go on to the next one.

Stitch's design skills (also the Designer's) are not a Claude Code plugin. Step 4 downloads them with `git`, so there is nothing to install here for them.

At user scope the plugins stay enabled in all your own Claude Code sessions too, not just the bots'. The macOS `install.sh` does the same.

**Check it worked:**

```powershell
claude plugin list
Get-ChildItem $HOME\.claude\plugins\cache
```

`claude plugin list` shows all four plugins, and the cache folder has a folder per marketplace (`claude-plugins-official`, `addy-agent-skills`, `demolab` and `googlechrome`) with the plugin in it. If a command fails with a timeout on port 22, see [Troubleshooting](troubleshooting.md#windows): the download went over SSH.

## 3. Put the scripts in your bin folder

```powershell
New-Item -ItemType Directory -Force $HOME\bin | Out-Null
Copy-Item $HOME\orca-software-factory\scripts\orca-skill-sync.ps1 $HOME\bin\
Copy-Item $HOME\orca-software-factory\scripts\orca-worktree-setup.ps1 $HOME\bin\
Copy-Item $HOME\orca-software-factory\scripts\check-bot-cloud.sh $HOME\bin\
```

`check-bot-cloud.sh` is the one bash script here: the Architect runs it in Git Bash before it reads Azure. If it can't run, the Architect doesn't touch Azure.

Projects and Task Scheduler call the scripts from `%USERPROFILE%\bin` (`C:\Users\<you>\bin`), so they keep working if you later delete the clone.

## 4. Run the skill mirror once for each plugin, and once for Stitch's skills

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin mattpocock-skills -Marketplace claude-plugins-official
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin agent-skills -Marketplace addy-agent-skills
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin demolab -Marketplace demolab
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin modern-web-guidance -Marketplace googlechrome
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin stitch-skills -GitSource https://github.com/google-labs-code/stitch-skills
```

The last command is Stitch's design skills. They are published as a public git repository, not as a Claude Code plugin, so the script keeps a shallow `git` clone in `%USERPROFILE%\.cache\orca-skill-sync\stitch-skills`, updates it on every run, and mirrors the skills of its newest commit (the commit id is the version). If an update fails, it keeps the clone it has. It needs `git` only, and no Stitch account or key.

Each prints a line like `orca-skill-sync: 14 skills from mattpocock-skills 1.2.0 -> C:\Users\<you>\orca-skills\mattpocock-skills\.claude\skills`.

Orca bots don't load Claude Code plugins, so the script copies the newest installed version's skills, flattened, into `%USERPROFILE%\orca-skills\<plugin>\.claude\skills`. That folder is what you add to Orca as a project in step 7 and link to the bots in step 8.

If it says `no installed versions under ...`, the plugin isn't installed on this machine yet. Go back to step 2. If the Stitch command says `could not download ...`, check your network and that `git --version` works, then run it again.

## 5. Repeat the mirror every hour with Task Scheduler

The mirror runs once each time you start it. Task Scheduler starts it every hour. The four plugin tasks only copy the version of each plugin that is already installed; they never download a new one. The `stitch-skills` task is different: it is not a plugin, so each run fetches Stitch's newest commit from GitHub and mirrors it. New plugin versions arrive when you follow the [Updating](#updating) steps. Make **one task per mirror**, so five tasks: the four plugins and Stitch's skills.

First get your home folder, since Task Scheduler is simplest with full paths:

```powershell
$HOME
```

Below, `C:\Users\<you>` stands for that.

1. Press the Start key, type **Task Scheduler**, open it.
2. In the right-hand **Actions** pane, click **Create Task…** (not "Create Basic Task").
3. **General** tab:
   - **Name:** `orca-skill-sync mattpocock-skills`
   - Leave **Run only when user is logged on** selected.
4. **Triggers** tab → **New…**:
   - **Begin the task:** On a schedule, **Daily**, starting now.
   - Tick **Repeat task every:** and choose **1 hour** (type it in if it isn't listed), **for a duration of:** **Indefinitely**.
   - Tick **Enabled**, then **OK**.
5. **Actions** tab → **New…**:
   - **Action:** Start a program
   - **Program/script:** `powershell.exe`
   - **Add arguments:**
     ```text
     -NoProfile -ExecutionPolicy Bypass -File "C:\Users\<you>\bin\orca-skill-sync.ps1" -Plugin mattpocock-skills -Marketplace claude-plugins-official
     ```
   - **OK**.
6. **Settings** tab: tick **Run task as soon as possible after a scheduled start is missed**, then **OK** to save.
7. Do it again for each of the other four. Only the name and the arguments change:

   | Task name | Arguments after `-File "C:\Users\<you>\bin\orca-skill-sync.ps1"` |
   | --- | --- |
   | `orca-skill-sync agent-skills` | `-Plugin agent-skills -Marketplace addy-agent-skills` |
   | `orca-skill-sync demolab` | `-Plugin demolab -Marketplace demolab` |
   | `orca-skill-sync modern-web-guidance` | `-Plugin modern-web-guidance -Marketplace googlechrome` |
   | `orca-skill-sync stitch-skills` | `-Plugin stitch-skills -GitSource https://github.com/google-labs-code/stitch-skills` |

**Confirm it ran.** Right-click a task and choose **Run**, then check it:

```powershell
Get-ScheduledTaskInfo -TaskName 'orca-skill-sync mattpocock-skills' | Format-List LastRunTime, LastTaskResult
```

`LastTaskResult : 0` and a `LastRunTime` of just now means it worked. Check the other four the same way. The mirror's `.plugin-version` file in `%USERPROFILE%\orca-skills\<plugin>` also gets a new modified time on every run. Anything other than `0` is in [Troubleshooting](troubleshooting.md#windows).

## 6. Fill in the prompts by hand

On macOS, `render-souls.sh` fills the placeholders in each bot's prompt from `config.env`. On Windows you do it yourself, in a copy of each prompt:

1. In File Explorer, open `%USERPROFILE%\orca-software-factory\bots\<bot>\SOUL.md` for `planner`, `designer`, `coder`, `reviewer` and `architect`.
2. Open each in Notepad, press **Ctrl+H**, and replace the placeholder with the text from the table. The Planner's and the Reviewer's have one placeholder, the Coder's and the Designer's have two, and the Architect's has three (`{{GITHUB_IDENTITY}}` in the Planner's, Designer's, Coder's and Architect's, `{{GITHUB_REVIEWER_IDENTITY}}` in the Reviewer's and the Coder's, `{{DESIGN_BACKEND_ORDER}}` in the Designer's, and `{{SHARED_SKILL_REPO_LIST}}` and `{{BIN_DIR}}` in the Architect's).
3. Save each under a new name, not over the original, so a later `git pull` still works: for example `SOUL.rendered.md` in the same folder, or in a folder of your own.

`DEFAULT` is `GITHUB_DEFAULT_ACCOUNT`, `REVIEWER` is `GITHUB_REVIEWER_ACCOUNT`, `ALT` is `GITHUB_ALT_ACCOUNT` and `OWNER` is `GITHUB_ALT_OWNERS` (several owners are joined as in the last row).

| Your setup | `{{GITHUB_IDENTITY}}` (Planner, Designer, Coder, Architect) | `{{GITHUB_REVIEWER_IDENTITY}}` (Reviewer, Coder) |
| --- | --- | --- |
| One account, plus a reviewer account | `act as @DEFAULT.` | `act as @REVIEWER.` |
| Plus an optional second account for one owner | `act as @DEFAULT by default, and as @ALT in repos owned by OWNER.` | `act as @REVIEWER by default, and as @ALT in repos owned by OWNER.` |
| The second account for several owners | the same, with the owners written `a or b`, or `a, b or c` | the same |

Use two different accounts for the Coder and the Reviewer: GitHub won't let an account approve its own pull request.

The Designer's second placeholder, `{{DESIGN_BACKEND_ORDER}}`, is the order in which it tries its design backends. The three backends, what each needs and how to check that the Designer can reach Claude designs are described once, in the README's [design backends](../README.md#the-designers-design-backends). Replace the placeholder with the default text below, or reorder it (`prototype` always works and must come last):

```text
`stitch`, then `claude-design`, then `prototype`
```

The Architect's second placeholder, `{{SHARED_SKILL_REPO_LIST}}`, is the list of shared skill repos from `SHARED_SKILL_REPOS` in `config.env`: one line per repo, written as `- owner/repo: what it is for`. With no shared repo, write `- None is configured.` To add one of your own, see [Adding a shared skill repo](skills.md#adding-a-shared-skill-repo), which covers choosing a marketplace name that isn't already in use. For the example config it is:

```text
- stratisd-labs/cloud-agent-skills: cloud rules that hold for any project: Azure and environments
```

The Architect's third placeholder, `{{BIN_DIR}}`, is the bin folder from step 3. Write it with forward slashes, as Git Bash reads it: `C:/Users/<you>/bin`.

Leave no `{{...}}` behind. Search each file for `{{` before you save.

## 7. Add the skill folders to Orca as projects

Orca can only link a **project** to a bot as a skill source, so each mirrored skill folder has to be added to Orca as its own project first. Do this before you create the bots.

1. In Orca, add `C:\Users\<you>\orca-skills\mattpocock-skills` as a project, the same way you add any local folder.
2. Add the other four from the same folder, each as its own separate project: `agent-skills`, `demolab`, `modern-web-guidance` and `stitch-skills`.

Or from PowerShell (there is no `install.sh` on Windows to do it for you):

```powershell
foreach ($name in 'mattpocock-skills','agent-skills','demolab','modern-web-guidance','stitch-skills') {
  orca repo add --path "$HOME\orca-skills\$name" --kind folder
}
```

Check Orca's project list first if you aren't sure a folder is already a project.

- **Add each skill folder, not `orca-skills` itself.** The parent folder has no `.claude\skills` of its own, so linking it gives a bot nothing.
- **They need no Setup Script and no room.** They are not code projects.
- **Never edit them.** The hourly task overwrites their contents.

**Check it worked:** all five projects (`mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance`, `stitch-skills`) appear in Orca's project list, and each folder holds skills: `Get-ChildItem $HOME\orca-skills\*\.claude\skills | ForEach-Object { "$($_.FullName): $((Get-ChildItem $_.FullName).Count) skills" }` lists all five with a count above zero. If a folder is missing or empty, go back to step 4.

## 8. Create the bots and rooms in Orca

Follow [README step 5](../README.md#5-create-the-bots-in-orca) for the bots: the same four steps (create with the exact name, set agent and model, paste the prompt, link the skill projects), the same warning not to link `agent-skills` to the Planner, the Designer or the Architect, and the same skills check. Differences on Windows:

- **Prompt:** paste the filled-in copy from step 6, not `out\<bot>\SOUL.md`.
- **Model:** there is no `install.sh` on Windows, so set each bot's model by hand once the bot exists, with `orca bot set --bot <name> --model <model id>`. The ids are in `bots\<bot>\bot.yaml` as `model_id` (`Planner` `claude-opus-5-6`, `Coder` `claude-sonnet-5-6`, `Reviewer` `claude-opus-5-6`, `Designer` `claude-opus-5-6`, `Architect` `claude-opus-5-6`); the table is in [Models](models.md).
- **Skill projects to link** are the ones you added in step 7 (for the Designer, also `demolab`, `modern-web-guidance` and `stitch-skills`, added the same way; the Coder and the Reviewer link `modern-web-guidance` too from `%USERPROFILE%\orca-skills`):

  | Bot | Link |
  | --- | --- |
  | `Planner` | `mattpocock-skills` only. **Not `agent-skills`.** |
  | `Designer` | `demolab`, `modern-web-guidance` and `stitch-skills`. **Not `agent-skills` or `mattpocock-skills`.** |
  | `Coder` | `mattpocock-skills`, `agent-skills` and `modern-web-guidance` |
  | `Reviewer` | `mattpocock-skills`, `agent-skills` and `modern-web-guidance` |
  | `Architect` | `mattpocock-skills` only. **Not `agent-skills`.** Its plugins are [its own](#one-bots-own-plugins). |

- **Check:** in each bot's chat ask `List the skills you can use.` and compare with [the README's table](../README.md#5-create-the-bots-in-orca) (the Designer should report `gemini-frontend-design`, `modern-web-guidance` and Stitch's design skills (for example `extract-design-md`)). Skills that only start when you type their slash command (`to-spec`, `to-tickets`, `grill-with-docs`, `grill-me` for the Planner; `implement`, `implement-spec` for the Coder) show as linked but not startable. That is expected.

- **MCP servers.** There is no `install.sh` on Windows, so register each bot's servers by hand, in a terminal where Orca's `orca` command works, once the bot exists. Only that bot gets the server:

  ```powershell
  orca bot tools add "npx -y chrome-devtools-mcp@latest" --name chrome-devtools --bot Reviewer
  ```

  The Reviewer's server opens the changed screens in a real Chrome, so it needs Node.js and Google Chrome, and it can see everything in the browser it controls. If you have a Stitch API key, give the Designer Stitch the same way (the key stays in your shell and is not written in this guide):

  ```powershell
  $env:STITCH_API_KEY = Read-Host 'Stitch API key'
  orca bot tools add "npx -y mcp-remote https://stitch.googleapis.com/mcp --header X-Goog-Api-Key:$env:STITCH_API_KEY" --name stitch --bot Designer
  Remove-Item Env:STITCH_API_KEY
  ```

  Check a bot's servers by name with `(orca bot tools --bot Reviewer --json | ConvertFrom-Json).result.own.name`. Don't run `orca bot tools --bot Designer` on its own: it prints each server's full command, and the Designer's contains your Stitch key in plain text. To change one, remove it first with `orca bot tools rm chrome-devtools --bot Reviewer`, then add it again.

### One bot's own plugins

`BOT_PLUGINS` in `config.env` lists plugins that one bot gets and no other: the `Architect` gets the [cloud-agent-skills](https://github.com/stratisd-labs/cloud-agent-skills) `azure` and `environments` plugins (skills, the hook that blocks Azure changes, and the Microsoft Learn and Azure servers). Once the bot exists, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\orca-software-factory\scripts\orca-bot-plugins.ps1
```

It installs each plugin for that bot's folder only, updates it, and can be run again safely. A bot that does not exist yet is skipped and named. A version older than the line asks for is reported: if your Claude Code pins the marketplace to an old tag, change the tag under `extraKnownMarketplaces` in `%USERPROFILE%\.claude\settings.json` and run it again. Then start a new chat with the bot. **The Azure hook runs on Node.js: without it nothing is blocked.** If your `config.env` predates `BOT_PLUGINS`, copy that line from `config.example.env` and add `cloud-agent-skills=stratisd-labs/cloud-agent-skills` to `SKILL_MARKETPLACES`.

### The Architect's Azure sign-in

The Architect reads Azure with your own sign-in (`az login`), and only after its hook check passes. Read [your Azure sign-in](../README.md#your-azure-sign-in), [what the hook can and can't stop](../README.md#what-the-hook-can-and-cant-stop) and [how to move to a read-only identity](../README.md#move-to-a-read-only-identity). The hook watches only the Bash tool, not a PowerShell one.

On Windows, step 2 of the [read-only steps](../README.md#move-to-a-read-only-identity) is done in PowerShell. Sign out of everything first (skip the lines for tools you don't use; the last one needs the `Az` module):

```powershell
az account clear
azd auth logout
Clear-AzContext -Scope CurrentUser -Force
```

Then run `az login` for a user account. For a service principal, read the password at a hidden prompt, so that it stays out of your PowerShell history:

```powershell
$secure = Read-Host 'Password' -AsSecureString
$password = [System.Net.NetworkCredential]::new('', $secure).Password
az login --service-principal --username <appId> --password="$password" --tenant <tenant>
Remove-Variable password, secure
```

To keep your own sign-ins instead, skip the sign-out commands, run `$env:AZURE_CONFIG_DIR = "$HOME\.azure-architect"` before signing in, and `Remove-Item Env:AZURE_CONFIG_DIR` after.

Step 3 applies on either route. The bot's `settings.local.json` is under `%USERPROFILE%\.orca\bots\<folder>\.claude`; if you use the separate folder, write it there as `C:/Users/<you>/.azure-architect`. None of this has been tried on Windows.

### Add each project

Then add each project, as in [README step 6](../README.md#6-add-each-project). The Windows difference is the repo's **Setup Script**. In Orca, set it to:

```text
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\worktree-setup.ps1
```

That file comes from the repo's template (`scripts\worktree-setup.ps1`). It runs `%USERPROFILE%\bin\orca-worktree-setup.ps1` from step 3, which copies `node_modules`, `.env` files and the Angular cache from the main checkout into each new worktree. If `orca-worktree-setup.ps1` isn't in your bin folder it skips quietly, and each worktree does a normal install instead. If your repo was made before the template had the Windows files, copy `scripts\worktree-setup.ps1` from [factory-repo-template](https://github.com/stratisd-labs/factory-repo-template) into it.

Windows has no copy-on-write clone, so the copy takes disk space and a little time. It is still much faster than an install. When `node_modules` holds links into the main checkout (pnpm and workspace installs often do), the script installs instead of copying.

A project's default [PR mode](../README.md#pr-modes) is a line in its `CLAUDE.md`, the same on Windows and macOS: `Default PR mode: independent` or `Default PR mode: supervised` (supervised when there is none).

## Updating

```powershell
cd $HOME\orca-software-factory
git pull
Copy-Item scripts\orca-skill-sync.ps1 $HOME\bin\ -Force
Copy-Item scripts\orca-worktree-setup.ps1 $HOME\bin\ -Force
Copy-Item scripts\check-bot-cloud.sh $HOME\bin\ -Force
```

Re-set a bot's model with `orca bot set --bot <name> --model <model id>` (the ids are in `bots\<bot>\bot.yaml` as `model_id`; the table is in [Models](models.md)). Then redo step 6 for any prompt that changed, and paste it into that bot. (Windows has no `install.sh`, so nothing names changed prompts or remembers what you pasted: the release notes in `CHANGELOG.md` list prompt changes by the bot's name, as in `fix(coder): ...` (always a `feat` or a `fix`), and `git log -- bots/<bot>/SOUL.md` shows them too.) The scheduled tasks pick up the new script file by themselves.

**Update the plugins.** On macOS, `install.sh` does this on every run. On Windows you do the same by hand, in a normal PowerShell window (not one opened inside Orca; or clear `CLAUDE_CONFIG_DIR` first, as in step 2):

```powershell
Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue
claude plugin marketplace update
claude plugin update mattpocock-skills@claude-plugins-official --scope user
claude plugin update agent-skills@addy-agent-skills --scope user
claude plugin update demolab@demolab --scope user
claude plugin update modern-web-guidance@googlechrome --scope user
```

Then mirror the new versions right away, instead of waiting for the next hourly run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin mattpocock-skills -Marketplace claude-plugins-official
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin agent-skills -Marketplace addy-agent-skills
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin demolab -Marketplace demolab
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin modern-web-guidance -Marketplace googlechrome
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $HOME\bin\orca-skill-sync.ps1 -Plugin stitch-skills -GitSource https://github.com/google-labs-code/stitch-skills
```

Each prints the version it mirrored. The last one fetches Stitch's newest skills; it is not a plugin, so there is no `claude plugin update` for it. If you remove a plugin you no longer want, delete its scheduled task as in [Uninstalling](#uninstalling); its mirrored folder and the plugin itself stay until you remove them.

Then update the bots' own plugins with the script in [One bot's own plugins](#one-bots-own-plugins).

## Uninstalling

First, in Orca, unlink the skill projects from each bot and remove all five from Orca (`mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance` and `stitch-skills`), and remove the MCP servers you added (`orca bot tools rm chrome-devtools --bot Reviewer`, and `orca bot tools rm stitch --bot Designer` if you added Stitch), so Orca never points at a folder or server that is gone. Then:

```powershell
Unregister-ScheduledTask -TaskName 'orca-skill-sync mattpocock-skills' -Confirm:$false
Unregister-ScheduledTask -TaskName 'orca-skill-sync agent-skills' -Confirm:$false
Unregister-ScheduledTask -TaskName 'orca-skill-sync demolab' -Confirm:$false
Unregister-ScheduledTask -TaskName 'orca-skill-sync modern-web-guidance' -Confirm:$false
Unregister-ScheduledTask -TaskName 'orca-skill-sync stitch-skills' -Confirm:$false
Remove-Item $HOME\bin\orca-skill-sync.ps1, $HOME\bin\orca-worktree-setup.ps1, $HOME\bin\check-bot-cloud.sh
```

The plugins of `BOT_PLUGINS` stay installed for their bot. To remove one, in that bot's folder (`%USERPROFILE%\.orca\bots\<folder>`): `claude plugin uninstall azure@cloud-agent-skills --scope local`.

The mirrored skills in `%USERPROFILE%\orca-skills` and the download of Stitch's skills in `%USERPROFILE%\.cache\orca-skill-sync` stay until you delete them. Clear each repo's Setup Script in Orca if you remove the worktree script.

## First-user checklist

You are the first person to follow this on real Windows. Tick each one, and open an issue on the factory repo for any that fail.

- [ ] **Plugin cache found.** After step 2, `claude plugin list` shows all four plugins and `Get-ChildItem $HOME\.claude\plugins\cache` lists `claude-plugins-official`, `addy-agent-skills`, `demolab` and `googlechrome`, each with the plugin folder in it.
- [ ] **Mirror produced.** After step 4, `Get-ChildItem $HOME\orca-skills\mattpocock-skills\.claude\skills` lists skill folders, and `Get-Content $HOME\orca-skills\mattpocock-skills\.plugin-version` prints a version. Same for the other three plugins, and for `stitch-skills`, whose `.plugin-version` is a short commit id.
- [ ] **Scripts run on Windows PowerShell 5.1, not just 7.** Step 4 ran with `powershell.exe`, which is 5.1, without errors.
- [ ] **Scheduled task ran.** After step 5, `LastTaskResult` is `0` for all five tasks, and still `0` after the next full hour.
- [ ] **Skill folders added as projects.** After step 7, all five (`mattpocock-skills`, `agent-skills`, `demolab`, `modern-web-guidance`, `stitch-skills`) appear in Orca's project list, each with skills under `.claude\skills`.
- [ ] **Skill projects linked to each bot.** After step 8, each bot has the skill projects in the table in step 8 (the Planner `mattpocock-skills` only; the Designer `demolab`, `modern-web-guidance` and `stitch-skills`; the Coder and Reviewer `mattpocock-skills`, `agent-skills` and `modern-web-guidance`).
- [ ] **Bots list their skills.** Each bot answers the `List the skills you can use.` check in step 8 correctly.
- [ ] **A new worktree was set up.** Create a worktree in Orca for a repo with a lockfile. Its Setup Script output ends with `orca-worktree-setup: done in ...s`, and `node_modules` is there without a long install.
- [ ] **The Setup Script command worked in Orca as written.** The command in step 8 is the whole Setup Script. If it fails, note the error.
