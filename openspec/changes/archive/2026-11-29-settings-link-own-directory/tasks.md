# Tasks

Run every command through `devenv shell --quiet -- <cmd>`, each in its own Bash call, unpiped, from the worktree's top. Change files only with the Edit and Write tools. Do not change `scripts/check.sh`, the packages or the profiles. If a build's result looks unchanged after an edit, add `--refresh-eval-cache` to the `devenv build` call.

Two commands recur below:

- **shell path**: `devenv shell --quiet -- devenv build shell` prints `{ "shell": "/nix/store/<hash>-devenv-shell" }`.
- **closure**: `devenv shell --quiet -- nix path-info -r <shell path>` lists every store path the shell needs, one per line (about 200).

## 1. Baseline, before any edit

- [x] 1.1 Get the shell path, then its closure. Verify: exactly one line ends in `-.claude-settings.json` (today's target, a file directly in the store) and no line ends in `-claude-settings`. Note that file's full path as OLD; task 3.3 compares against it.

## 2. The shared module and its import

- [x] 2.1 Create `modules/claude-settings-dir.nix` with exactly this content. Invariants it protects: the link's resolved target is never a file directly in the store (#157); the copy is byte-identical to devenv's generated settings; nothing that feeds the settings reads the new path.

  ```nix
  # Where the Claude Code settings link points: a regular file in a store
  # directory of its own, not a file directly in the store. For a settings
  # file that is a symlink, Claude Code resolves it, lists the directory the
  # target is in and watches that directory; devenv's own target is a file
  # directly in the store, so that directory was the whole store (#157).
  #
  # Imported by every module here that generates the settings (devenv.nix's
  # developer profile). It reads the entry's `format` and `data`, internal
  # options of devenv's src/modules/files.nix (read at rev e874a14), which
  # sets `file` from them at plain priority. Nothing that feeds the settings
  # (a hook command, claude.code.env) may read this entry's `file`: it would
  # recurse.
  {
    config,
    lib,
    pkgs,
    ...
  }:
  let
    path = config.claude.code.settingsPath;
    # Read only where claude.code is enabled: devenv's claude.nix defines the
    # entry under the same condition.
    entry = config.files.${path};
    # What devenv would link: the same call files.nix makes.
    generated = entry.format.generate path entry.data;
    # A copy, never a link: a link here (ln -s, linkFarm, symlinkJoin) would
    # resolve back to a file directly in the store.
    settingsDir = pkgs.runCommand "claude-settings" { } ''
      mkdir "$out"
      cp -L ${generated} "$out/settings.json"
      if [ -L "$out/settings.json" ] || [ ! -f "$out/settings.json" ]; then
        echo "coldlogic: $out/settings.json must be a regular file, not a link: a link resolves back to a file directly in the store (#157)" >&2
        exit 1
      fi
      cmp ${generated} "$out/settings.json"
    '';
    expected = "${settingsDir}/settings.json";
    target = toString entry.file;
    linked = (entry.copyMode or "symlink") == "symlink";
  in
  {
    # The condition is on `files`, not on `file`, so nothing is defined where
    # claude.code is off; and it is never a test of `config.files`' names,
    # which this definition is part of. mkForce: files.nix's own definition
    # of `file` has plain priority.
    files = lib.mkIf config.claude.code.enable {
      ${path}.file = lib.mkForce expected;
    };

    # Fails the shell's evaluation, so the gate's shell builds, when the
    # override above is lost or outranked. Of the evaluated target, not the
    # link on disk: a session's worktree may have no settings link.
    assertions = lib.optional config.claude.code.enable {
      assertion = !linked || target == expected;
      message = "coldlogic: the settings link ${path} targets ${target}, not ${expected}, the one file in a store directory of its own; every Claude Code session would list and watch the target's directory, which for a file directly in ${builtins.storeDir} is the whole store (#157)";
    };
  }
  ```

  Verify: `devenv shell --quiet -- nixfmt --check modules/claude-settings-dir.nix` exits 0; if it reports the file, change only layout with Edit until it passes.
- [x] 2.2 In `devenv.nix`, in `profiles.developer.module`, replace the comment and `imports` list that today read

  ```nix
        # The memory store's rules (memoryRules) and recall hook (memoryHooks).
        # A module of its own because the rules and hooks here are written as
        # attribute paths, which a generated set can't join.
        imports = [
          {
            claude.code.permissions.rules = memoryRules;
            claude.code.hooks = memoryHooks;
          }
        ];
  ```

  with

  ```nix
        # The memory store's rules (memoryRules) and recall hook (memoryHooks).
        # A module of its own because the rules and hooks here are written as
        # attribute paths, which a generated set can't join. And the settings
        # link's target, a file in a store directory of its own (#157), in a
        # file the other modules that generate the settings import too.
        imports = [
          {
            claude.code.permissions.rules = memoryRules;
            claude.code.hooks = memoryHooks;
          }
          ./modules/claude-settings-dir.nix
        ];
  ```

  Verify: `git diff devenv.nix` shows only this change.
- [x] 2.3 Run `devenv shell --quiet -- true`. Verify: it exits 0 with no `Failed assertions` and no infinite-recursion error. If evaluation says `modules/claude-settings-dir.nix` doesn't exist, run `devenv shell --quiet -- git add -N modules/claude-settings-dir.nix` and repeat. If it reports infinite recursion, stop and report: something that feeds the settings reads the entry's `file`.

## 3. The target, checked by build

- [x] 3.1 Get the shell path, then its closure. Verify: exactly one line ends in `-claude-settings` (note it as DIR) and no line ends in `-.claude-settings.json`. This also confirms that the gate's `devenv build shell` realises the new derivation, since the closure comes from that command's output.
- [x] 3.2 Run `devenv shell --quiet -- ls -la <DIR>`. Verify: besides `.` and `..` there is one entry, `settings.json`, whose mode starts with `-` (a regular file, not `l`).
- [x] 3.3 Run `devenv shell --quiet -- cmp <OLD> <DIR>/settings.json` (OLD from 1.1). Verify: exit 0 and no output, so the JSON bytes are the ones devenv's generator linked before the change. If OLD has been garbage-collected, skip this and rely on the build's own `cmp`, saying so in the report.
- [x] 3.4 A second definition site still merges, as a project's keys do. With Edit, add a third element to the `imports` list from 2.2, after `./modules/claude-settings-dir.nix`:

  ```nix
          { files."${config.claude.code.settingsPath}".json."probe-settings-link-own-directory" = true; }
  ```

  Get the shell path and closure again, find the line ending in `-claude-settings`, and Read `<that dir>/settings.json`. Verify: it holds `"probe-settings-link-own-directory": true` beside `extraKnownMarketplaces` and `hooks`. Then remove the element with Edit and verify `git diff devenv.nix` shows only the 2.2 change.
- [x] 3.5 Run `devenv shell --quiet -- devenv build shell --option claude.code.settingsPath:string <absolute worktree path>/.claude/custom-settings.json`. Verify: it prints a shell path, and that shell's closure has one line ending in `-claude-settings`.
- [x] 3.6 Run `devenv shell --quiet -- devenv build shell --option claude.code.enable:bool false`. Verify: it prints a shell path with no assertion failure. Its closure has no `-claude-settings` line and one `-.claude-settings.json` line: with Claude Code off the override is off too, as designed (design.md, Risks).

## 4. Prove each check can fail

- [x] 4.1 The assertion. Threat: the override is lost and the link goes back to a file directly in the store. With Edit, in `modules/claude-settings-dir.nix` change `lib.mkForce expected` to `lib.mkForce generated`. Run `devenv shell --quiet -- true`. Verify: it fails with `Failed assertions` and a line starting `coldlogic: the settings link` and containing `a file directly in /nix/store`. Restore the line with Edit, run `devenv shell --quiet -- true` again and verify it exits 0.
- [x] 4.2 The build's check. Threat: the copy becomes a link, which resolves back to the top of the store while the assertion still passes. With Edit, change `cp -L ${generated} "$out/settings.json"` to `ln -s ${generated} "$out/settings.json"`. Run `devenv shell --quiet -- devenv build shell`. Verify: it fails building `claude-settings`, and the output holds `must be a regular file, not a link`. Restore the line with Edit, run `devenv shell --quiet -- devenv build shell` and verify it prints a shell path.
- [x] 4.3 Run `git status --short`. Verify: the only changes are `devenv.nix` (the 2.2 change), the new `modules/claude-settings-dir.nix`, and this change's directory; nothing from 3.4, 4.1 or 4.2 is left.

## 5. README

- [x] 5.1 In `README.md`, in the `devenv.nix` row of the "What's here" table, directly after the clause ending `` which a session's sandbox can't write from another worktree, and evaluation fails if that is lost; `` insert `` the settings link points at `settings.json` in a store directory of its own (`modules/claude-settings-dir.nix`), not at a file directly in `/nix/store`, since Claude Code lists and watches the directory a linked settings file resolves into (#157), and evaluation fails if that is lost while `claude.code` is enabled; ``. Verify: `git diff README.md` changes only that row, and the inserted text sits before `worktrees share the hooks git resolves`.

## 6. Gate

- [x] 6.1 Run `devenv shell --quiet -- scripts/check.sh`. Verify: the summary marks every check pass (`nixfmt`, `openspec validate`, all four `build: shell` steps and every fixture build included) and the last line is `check: all passed`.

## Workflow follow-up

Not tasks of this change; none blocks archiving it on this branch.

- Before merge, since a merge dispatches the change to every project: manual check for the generated-files spec (Derek, from their own terminal, in this branch's worktree; a session can't do it, as it never writes the settings link). Run `devenv shell` once, then `readlink .claude/settings.json` shows `/nix/store/<hash>-claude-settings/settings.json`; start `claude` there and confirm the settings loaded, for example that the guard hook answers a tool call. Don't merge until this passes.
- After merge, per checkout of each project once its pin moves: one terminal `devenv shell`, then restart that checkout's sessions. Say so in the PR description, with what is unproven (the stall's cause, a rescan on each store change) and that `lsof` showing no handles on `/nix/store` proves nothing either way.
- File the `.mcp.json` follow-up: check whether Claude Code resolves and watches its target's directory.
- #154's memory-only module imports `modules/claude-settings-dir.nix` before anything adopts it.