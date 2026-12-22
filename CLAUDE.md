# Orca Software Factory

Project facts for any agent working in this repo.

## Commits

Every commit is a conventional commit: `type(scope): subject`, for example `feat: move the bots to the 5.6 models`. Types: `feat` (minor version), `fix` (patch), `perf`, `docs`, `style`, `refactor`, `test`, `build`, `ci`, `chore`; the subject is lowercase with no full stop at the end, and body lines stay under 100 characters; `!` after the type, or a `BREAKING CHANGE:` footer, is a major version. A change to a bot's prompt uses the bot's name as its scope and is always `feat` or `fix`, because the other types are hidden from the changelog: `fix(coder): ...`. One commit changes one bot's prompt, so the scope names it.

commitlint checks every commit of a pull request (`commitlint.config.mjs`). Pull requests keep normal merge commits, and `CHANGELOG.md` is written by release-please from these commit titles: never edit it by hand.
