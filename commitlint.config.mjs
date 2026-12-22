// Every commit is a conventional commit: release-please works out the version and the changelog from them.
// A change to a bot's prompt uses the bot's name as the scope, for example `fix(coder): ...`.
export default { extends: ['@commitlint/config-conventional'] };
