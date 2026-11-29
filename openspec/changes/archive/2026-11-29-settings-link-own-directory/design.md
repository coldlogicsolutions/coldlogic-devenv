# Design

## Context

Checked while planning (2026-11-29, this worktree, devenv locked at `e874a14853d5bbf7ff43acd25960dbf9dc2f3e45`):

- devenv's `src/modules/files.nix` at that rev: each `files.<name>` entry has internal options `format`, `data` and `file`. The entry's own config sets `file` at plain priority to `config.format.generate name config.data` (wrapped in a `cp`/`chmod` derivation only when `executable`). `format` and `data` are computed from the entry's content options (`json`, `text`, ...) and never read `file`. `file` is `types.path`.
- The symlink script there runs `ln -s ${fileOption.file} "<name>"`, and the copy modes `cp -L ${fileOption.file}`, so every use takes `file` as a string.
- devenv's `src/modules/integrations/claude.nix` at that rev: `claude.code.settingsPath` is an internal `types.str`, default `"${config.devenv.root}/.claude/settings.json"`; the settings entry `files."${cfg.settingsPath}".json = settingsContent` is defined only under `lib.mkIf cfg.enable`.
- `devenv.nix:845` defines `files."${config.claude.code.settingsPath}".json` with no condition, and so do `profiles/rust-worker/devenv.nix:52`, `profiles/rust-lib/devenv.nix:105` and the README's example for projects (line 66). All of them merge into the entry's `json`, which becomes its `data`.
- The generator's output today is a regular file directly in the store: `/nix/store/<hash>--Users-...-.claude-settings.json`, mode `-r--r--r--`.
- `devenv build shell` realises the settings file. The shell output references `tasks.json`, which references the `devenv-files` task script, which references the settings file (`nix-store -q --references` at each step). So a derivation the link targets is built by every `build: shell` step and every fixture `developer` build of the gate.
- `devenv build shell --option claude.code.enable:bool false` evaluates and builds today, and its closure still holds a `...-.claude-settings.json`: with Claude Code off, the entry survives through `devenv.nix:845`'s unconditional keys.
- `devenv build shell --option claude.code.settingsPath:string <checkout>/.claude/custom-settings.json` evaluates and builds today.
- The users of a link's target in this repository go by a `/nix/store/` prefix or by the link's place, not by the target's name: `packages/session-relink.sh:82` (`/nix/store/*`), `packages/prune-worktrees.sh:733` (`/nix/store/*`), and `sessionRelink` in `devenv.nix:186`, which passes `"${file.file}"` through as a string. The new target keeps the prefix.
- devenv's `top-level.nix` (same rev) throws on any failed entry of `assertions` when the shell is evaluated; `devenv.nix:640` already uses it for `PREK_HOME`.
- `profiles.developer.module` already has an `imports` list (`devenv.nix:797`) and gets `pkgs` as a module argument (`profiles.ci.module` takes it).

Taken from the research, not re-read here: Claude Code 2.1.332's handling of a linked settings file (resolve, list the target's directory, `lstat` each entry, watch at depth 0); that `claude-wrapper`, `claude-plugins-install`, `claude-guard` and `adopt.sh` don't depend on the target's name (only the two `/nix/store/` matches above were re-read).

Not proven by anyone: that the listing caused the stall behind #157, and that each store change triggers another listing.

## Goals / Non-Goals

**Goals:** the directory Claude Code lists and watches for the settings link holds one entry; the settings' bytes, the way projects add keys, and every existing user of the link keep working; a regression fails the gate.

**Non-Goals:** `.mcp.json` (follow-up, unverified); any change to how or when the link is refreshed; proving the stall's cause; an `lsof`-based acceptance test (sessions with the old link were seen with no handles on the store, so it would pass either way).

## Decisions

- **The link targets `<dir>/settings.json`, where `<dir>` is a store directory holding only that file.** Chosen by Derek (#157's option 1). Claude Code resolves the link and works on `dirname(realpath)`, which is then `<dir>`.
- **The file is copied into the directory, never linked.** `<dir>` is `pkgs.runCommand "claude-settings"` that runs `cp -L <generated> "$out/settings.json"`. A link there (`ln -s`, `pkgs.linkFarm`, `pkgs.symlinkJoin`) would make `realpath` land back on the generator's output, a file directly in the store, and bring the problem back with a target that looks right. The build fails if the result is a link or not a regular file.
- **The content is the entry's own generator run on the entry's own merged data**: `entry.format.generate path entry.data`, the expression `files.nix` uses for `file`. So the bytes are whatever devenv would have linked, every merged key included, and a later devenv change to the JSON format follows automatically. The build also runs `cmp` between the generator's output and the copy. Alternative rejected: `pkgs.writeText` of `builtins.toJSON entry.json`, which would differ in formatting from devenv's `jq`-formatted output and drift from it.
- **Override `file` with `lib.mkForce`.** The entry's own definition has plain priority, so a second plain definition would conflict; `mkForce` wins. This is the same reasoning as `env.PREK_HOME`.
- **The condition sits on `files`, not on `file`: `files = lib.mkIf config.claude.code.enable { ${path}.file = lib.mkForce ...; }`.** Written as `files.${path}.file = lib.mkIf ...`, the attribute `files.${path}` would exist even with the condition false, and an importer where nothing else gives that entry content would then fail with devenv's "No contents specified". With the condition on `files`, a false condition defines no entry.
- **The condition is `config.claude.code.enable`, never a test of `config.files`' names.** Whether `files ? ${path}` depends on every `files` definition, this one included, so it would recurse. `enable` is what `claude.nix` itself guards the entry with.
- **Nothing that feeds the settings may read the new path.** The override reads the entry's `format` and `data`; if a hook command or `claude.code.env` read `config.files.${path}.file`, evaluation would recurse. Nothing does today: `file.file` is read only by `sessionRelink`, in tasks the settings don't mention. The module's header comment says so.
- **A file of its own, `modules/claude-settings-dir.nix`, imported by path.** It is a plain module (`{ config, lib, pkgs, ... }`) holding the derivation, the override and the assertion, so #154's memory-only module gets all three with one import. `devenv.nix` adds it to the developer module's existing `imports` list. Alternative rejected: inline in `devenv.nix`, which #154 would have to copy.
- **The assertion checks the evaluated target, in the shared file.** For a symlink-mode entry, `toString entry.file` must equal the module's own `<dir>/settings.json` (tightened in review from a test of the target's parent, which a multi-file directory would pass). It catches the override being removed, outranked by a project, or pointed anywhere else. It reads `config.files`, which is safe in `assertions`: nothing in `files` depends on them. It can't be a check of the link on disk: a session never has or writes the settings link in a fresh worktree, and the gate runs there. Copy and seed modes are left out because they create a regular file in the checkout, which Claude Code doesn't resolve into the store.
- **No `scripts/check.sh` step.** Both checks run inside builds the gate already does (see Context). Alternative rejected: a gate step that reads the link on disk, for the reason above.
- **`settings.json` as the file's name in the directory, whatever `settingsPath` is.** The link's own name is what Claude Code looks up; the target's name is free. One fixed name keeps the derivation independent of the path.
- **Alternative rejected: a regular file (#157's option 2, devenv's `copy` mode).** The settings would be writable in the checkout, so the guard's and the sandbox's protection of `.claude/settings.json`, the stale-files comparison (which compares link targets) and the "a session never writes the settings link" rules would all need rework (#56, #68, #94). Derek chose option 1.
- **Alternative rejected: fixing `.mcp.json` the same way now.** Whether Claude Code resolves and watches its target wasn't checked, and a session relinks `.mcp.json` itself, so it has more users to review. Left as a follow-up.

## Risks / Trade-offs

- [Unproven cause: the stall may come from something else, and this change may not cure it] → the change is still correct for what was read and measured (one listing of 77,310 entries per session start), is small, and the proposal states what is unproven. Acceptance is the link's shape and one session start, not the stall's absence.
- [A later hop back to the top of the store: someone replaces the copy with a link] → the build's `-L` test fails the shell build; a deliberate-failure task proves it.
- [The override is lost or outranked (a devenv change to `files.nix`, a project's own `mkOverride`)] → the assertion fails evaluation in every gate build and in every project's shell; a deliberate-failure task proves it.
- [devenv renames or drops the internal `format`, `data` or `file` options] → evaluation fails loudly at the gate when the pin moves (a missing attribute), not silently. The module's comment names the rev it was read at.
- [The copy differs from what devenv generates] → the same generator call, plus `cmp` in the build, plus a task comparing the new file byte-for-byte with the pre-change target.
- [With `claude.code.enable` forced off, the residual settings entry (`devenv.nix:845`'s keys) still links directly into the store, unchecked] → the module sets `enable = true`, so this needs a project's `mkForce false`; no session reads the module's settings from such a project by design. The alternative (an unconditional override) breaks importers with no settings entry. Decided: the override and the assertion follow `enable`, and the residual file stays.
- [An entry marked `executable` would lose its `chmod`] → the settings file is never executable; nothing sets it.
- [One extra derivation per evaluation] → a `cp` of an 18 KB file, built locally in well under a second; it is rebuilt only when the settings change.
- [Running sessions keep the old target until restarted] → the existing stale-files notice reports the settings as out of date and says what to do; the proposal's rollout line and the PR description repeat it.
- [A new file that git doesn't track yet may be invisible to devenv's evaluation] → the first task after creating it evaluates the shell; if the file isn't found, `git add -N` it.

## Migration Plan

Before merge, Derek does the manual session start from their own terminal in the branch's worktree: `devenv shell` once, then start `claude` and confirm the settings loaded. It comes before the merge because a merge dispatches the change to every project, and it can't be a session's check because a session never writes the settings link.

After a project's pin includes the change: in each checkout, one `devenv shell` from a terminal (or starting `claude` through the wrapper) rewrites the link; then restart that checkout's sessions. Rollback is the revert: the next terminal shell links the old target again.

## Open Questions

- `.mcp.json`: does Claude Code resolve and watch its target's directory? Unchecked; a follow-up issue.
- Does this cure the stall? Only use will tell; nothing in the change waits on it.
