# Proposal

## Why

devenv links `.claude/settings.json` to a file directly in the Nix store (`/nix/store/<hash>-...-.claude-settings.json`). Claude Code 2.1.332, for a settings file that is a symlink, resolves it, lists the directory its target is in, `lstat`s every entry, and then watches that directory. Here that directory is the whole store: 77,310 entries on the machine where #157 was measured, listed by each of ten sessions.

Read from the 2.1.332 binary, not run: the resolve, the listing and the depth-0 watch. Measured (#157): worker threads of two sessions in `__getdirentries64`, and slow `ls` and `stat` of `/nix/store` with eleven sessions open. Not proven: that this caused the session stall that prompted the issue, and that each change to the store triggers a new listing. Open handles on `/nix/store` aren't a standing sign either way: sessions with the link were later seen with none.

## What Changes

- The settings link targets `<store>/<hash>-claude-settings/settings.json`: a regular file, the only entry in a store directory of its own. Its bytes are the ones devenv's generator writes today. What Claude Code lists and watches is then a directory with one entry.
- The override lives in a new file, `modules/claude-settings-dir.nix`, which the developer profile imports by path, so the memory-only module of #154 can import the same file.
- Two checks, both run by the gate's existing shell and fixture builds, with no new `scripts/check.sh` step:
  - an entry in devenv's `assertions` option fails evaluation when the settings link, in symlink mode, targets anything but that file;
  - the derivation that builds the directory fails when its `settings.json` is a symlink or differs from the generator's output.
- README: the `devenv.nix` row of "What's here" says where the link points and why.

Out of scope: `.mcp.json`, also a link to a file directly in the store. Whether Claude Code watches its target's directory wasn't checked; it is a follow-up. A regular (non-link) settings file, #157's second option, is rejected (see design).

Rollout: once a project's pin includes this change, each checkout needs one `devenv shell` from a terminal (or a start through the `claude` wrapper), then a restart of its sessions. A session never rewrites the settings link, so a running session keeps the old target until then, and is told so by the existing stale-files notice.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `generated-files`: adds a requirement that the settings link resolves to a regular file in a store directory of its own, never to a file directly in the store.
- `gate`: adds a requirement that a settings target directly in the store, or a settings file in that directory that is a link, fails the gate's builds.

## Impact

- `modules/claude-settings-dir.nix` (new): the override, the derivation and the assertion.
- `devenv.nix` (developer profile module): one more element in its `imports` list. No other change; no change to `scripts/check.sh`, the packages, or the profiles.
- `README.md`: the `devenv.nix` row.
- Every project that imports the module: the settings link's target changes once, so the first terminal shell after the update reports `Updating .claude/settings.json`, and sessions started before it get the stale-files notice. The settings' content doesn't change. Projects' own `files."${config.claude.code.settingsPath}".json` keys keep merging as before.
